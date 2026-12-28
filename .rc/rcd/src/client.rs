//! Asking a running rcd.

use crate::keeper::LATE;
use crate::server::socket_path;
use crate::status::age;
use anyhow::{bail, Context, Result};
use http_body_util::{BodyExt, Empty};
use hyper::body::{Bytes, Incoming};
use hyper::{header, Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use serde_json::Value;
use std::collections::VecDeque;
use tokio::net::UnixStream;

/// Does this machine do without a daemon? `local` in ~/.config/isg/rcd.
pub fn is_local() -> bool {
    let config = std::env::var_os("XDG_CONFIG_HOME").filter(|d| !d.is_empty());
    let config = config.map_or_else(
        || std::path::Path::new(&crate::collect::home()).join(".config"),
        From::from,
    );
    let mode = std::fs::read_to_string(config.join("isg/rcd"));
    mode.is_ok_and(|mode| mode.trim() == "local")
}

/// No rcd answers.
#[derive(Debug)]
pub struct Down;

impl std::fmt::Display for Down {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        let path = socket_path();
        write!(
            f,
            "rcd does not answer on {}: start it, or do without \
             (echo local > ~/.config/isg/rcd)",
            path.display()
        )
    }
}

impl std::error::Error for Down {}

pub struct Answer {
    pub value: Value,
    /// Which rcd answered, `rcd/0.1.0`.
    pub server: String,
    /// How many seconds ago its oldest part was read.
    pub age: u64,
}

impl Answer {
    /// Says so when rcd has fallen behind: old facts look like new ones.
    pub fn late(&self) -> Option<String> {
        let ago = age(self.age);
        (self.age > LATE).then(|| format!("from {ago} ago, rcd is behind"))
    }
}

/// What is at `path`, as JSON.
pub async fn get(path: &str, fresh: bool) -> Result<Answer> {
    let answer = ask(&format!("/v1/{}", encoded(path)), fresh).await?;
    let field = |name| {
        let value = answer.headers().get(name);
        value.and_then(|v| v.to_str().ok()).unwrap_or("").to_string()
    };
    let server = field(header::SERVER);
    let age = field(header::AGE).parse().unwrap_or(0);
    let bytes = answer.into_body().collect().await?.to_bytes();
    let value =
        serde_json::from_slice(&bytes).context("rcd: unexpected answer")?;
    Ok(Answer { value, server, age })
}

/// The changes under a path, as they come.
pub struct Events {
    body: Incoming,
    partial: Vec<u8>,
    lines: VecDeque<String>,
}

/// With `scans`, also when each scan ended.
pub async fn events(under: &str, scans: bool) -> Result<Events> {
    let under = encoded(under);
    let target = format!("/v1/event?under={under}&scans={scans}");
    let answer = ask(&target, false).await?;
    let body = answer.into_body();
    Ok(Events { body, partial: Vec::new(), lines: VecDeque::new() })
}

impl Events {
    /// The next change; `None` when rcd has stopped. May be given up at any
    /// time without losing one.
    pub async fn next(&mut self) -> Result<Option<Value>> {
        loop {
            if let Some(line) = self.lines.pop_front() {
                let change = serde_json::from_str(&line);
                return Ok(Some(change.context("rcd: unexpected answer")?));
            }
            let Some(Ok(frame)) = self.body.frame().await else {
                return Ok(None);
            };
            let Ok(data) = frame.into_data() else { continue };
            self.partial.extend_from_slice(&data);
            while let Some(end) = self.partial.iter().position(|b| *b == b'\n')
            {
                let line: Vec<u8> = self.partial.drain(..=end).collect();
                let line = String::from_utf8_lossy(&line[..end]);
                self.lines.push_back(line.into_owned());
            }
        }
    }
}

async fn ask(target: &str, fresh: bool) -> Result<Response<Incoming>> {
    let stream = UnixStream::connect(socket_path()).await;
    let io = TokioIo::new(stream.map_err(|_| Down)?);
    let (mut sender, connection) =
        hyper::client::conn::http1::handshake(io).await?;
    tokio::spawn(connection);
    let mut request = Request::get(target)
        .header(header::HOST, "rcd")
        .header(header::ACCEPT, "application/json");
    if fresh {
        request = request.header(header::CACHE_CONTROL, "no-cache");
    }
    let request = request.body(Empty::<Bytes>::new())?;
    let answer = sender.send_request(request).await?;
    if answer.status() == StatusCode::OK {
        return Ok(answer);
    }
    let text = answer.into_body().collect().await?.to_bytes();
    bail!("{}", String::from_utf8_lossy(&text).trim());
}

/// Names hold spaces and more; a slash stays, as it parts them.
fn encoded(path: &str) -> String {
    let plain = |b: u8| b.is_ascii_alphanumeric() || b"-._~/".contains(&b);
    let byte = |b: u8| match plain(b) {
        true => char::from(b).to_string(),
        false => format!("%{b:02X}"),
    };
    path.bytes().map(byte).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_name_survives_the_url() {
        assert_eq!(
            encoded("m/worktree/a b?#%я"),
            "m/worktree/a%20b%3F%23%25%D1%8F"
        );
        assert_eq!(encoded("m/agent/lab-1"), "m/agent/lab-1");
    }
}
