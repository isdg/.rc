//! tmux servers, their sessions and who is looking at them.

use crate::run;
use crate::tree::Object;
use anyhow::{Context, Result};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::Command;

/// A tmux server that answers, named after its socket.
#[derive(Clone, Debug, PartialEq)]
pub struct Socket {
    pub name: String,
    pub path: PathBuf,
}

impl Socket {
    pub fn answers(&self) -> bool {
        UnixStream::connect(&self.path).is_ok()
    }
}

/// What one server holds; only an `error` in its facts when tmux failed.
#[derive(Debug, Default)]
pub struct Server {
    pub name: String,
    pub facts: Object,
    /// By `<server>-<id>`, in tmux's order.
    pub sessions: Object,
    /// Live panes' ids to their terminals, `ttys012`.
    pub ttys: HashMap<String, String>,
    /// Working directories of its panes.
    pub dirs: Vec<String>,
    /// Panes someone is looking at: active in a client whose terminal has
    /// the focus.
    pub focused: Vec<String>,
}

/// Where logins came from: terminal to host, remote ones only.
pub type Origins = HashMap<String, String>;

/// The live servers. Dead sockets pile up by the hundred, and asking tmux
/// costs a process each, so connect to them instead.
pub fn live() -> Vec<Socket> {
    let base = std::env::var_os("TMUX_TMPDIR").filter(|d| !d.is_empty());
    let mut dir = PathBuf::from(base.unwrap_or_else(|| "/tmp".into()));
    dir.push(format!("tmux-{}", rustix::process::getuid().as_raw()));
    let Ok(entries) = std::fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut live: Vec<Socket> = entries
        .flatten()
        .map(|e| Socket {
            name: e.file_name().to_string_lossy().into_owned(),
            path: e.path(),
        })
        .filter(Socket::answers)
        .collect();
    live.sort_by(|a, b| a.name.cmp(&b.name));
    live
}

/// The server a shell inside tmux belongs to, from its `$TMUX`.
pub fn own(servers: &Object) -> Option<String> {
    let tmux = std::env::var("TMUX").ok()?;
    let here = std::fs::canonicalize(tmux.split(',').next()?).ok()?;
    let same = |facts: &Value| {
        let socket = facts["socket"].as_str().map(std::fs::canonicalize);
        matches!(socket, Some(Ok(path)) if path == here)
    };
    Some(servers.iter().find(|(_, facts)| same(facts))?.0.clone())
}

const SESSION: &str = "session\t#{pid}\t#{start_time}\t#{version}\t\
    #{session_id}\t#{session_windows}\t#{session_created}\t#{session_name}";
const CLIENT: &str = "client\t#{session_id}\t#{client_tty}\t\
    #{client_flags}\t#{pane_id}\t#{window_index}:#{window_name}";
const PANE: &str = "pane\t#{pane_id}\t#{pane_dead}\t#{pane_tty}\t\
    #{pane_current_path}";

/// Everything about one server from a single tmux process. `-u`, or tmux
/// prints `_` for non-ASCII names when no locale is set, as under launchd.
pub fn read(socket: &Socket, origins: &Origins) -> Result<Server> {
    let mut cmd = Command::new("tmux");
    cmd.arg("-u").arg("-S").arg(&socket.path).args([
        "list-sessions",
        "-F",
        SESSION,
        ";",
        "list-clients",
        "-F",
        CLIENT,
        ";",
        "list-panes",
        "-a",
        "-F",
        PANE,
    ]);
    let text = run::output(&mut cmd)?;
    parse(socket, &text, origins).context("tmux: unexpected output")
}

fn parse(socket: &Socket, text: &str, origins: &Origins) -> Option<Server> {
    let mut server = Server {
        name: socket.name.clone(),
        facts: object(json!({
            "socket": socket.path.to_string_lossy(),
            "pid": null,
            "started": null,
            "version": null,
            "session_count": 0,
            "client": [],
        })),
        ..Server::default()
    };
    let number = |s: &str| s.parse::<u64>().ok();
    let key =
        |id: &str| format!("{}-{}", socket.name, id.trim_start_matches('$'));
    for line in text.lines() {
        // a directory may hold a line break: what follows it is no record
        let Some((what, rest)) = line.split_once('\t') else { continue };
        match what {
            "session" => {
                let mut f = rest.splitn(7, '\t');
                server.facts["pid"] = json!(number(f.next()?));
                server.facts["started"] = json!(number(f.next()?));
                server.facts["version"] = f.next()?.into();
                let (id, windows) = (f.next()?, f.next()?);
                let created = f.next()?;
                let session = json!({
                    "server": socket.name,
                    "name": f.next()?,
                    "window_count": number(windows),
                    "created": number(created),
                    "client": [],
                });
                server.sessions.insert(key(id), session);
            }
            "client" => {
                let mut f = rest.splitn(5, '\t');
                let (id, tty) = (f.next()?, bare(f.next()?));
                let (flags, pane) = (f.next()?, f.next()?);
                if flags.split(',').any(|flag| flag == "focused") {
                    server.focused.push(pane.into());
                }
                let client = json!({
                    "tty": tty,
                    "window": f.next()?,
                    "from": origins.get(tty),
                });
                // absent: the session closed between the two lists
                if let Some(s) = server.sessions.get_mut(&key(id)) {
                    s["client"].as_array_mut()?.push(client);
                    server.facts["client"].as_array_mut()?.push(tty.into());
                }
            }
            "pane" => {
                let mut f = rest.splitn(4, '\t');
                let (id, dead) = (f.next()?, f.next()?);
                let tty = bare(f.next()?);
                if dead == "1" {
                    continue;
                }
                server.ttys.insert(id.into(), tty.into());
                server.dirs.push(f.next()?.into());
            }
            _ => {}
        }
    }
    server.facts.insert("session_count".into(), server.sessions.len().into());
    Some(server)
}

/// tmux can't tell where a client is; the login records can.
pub fn origins() -> Origins {
    let who = run::output(&mut Command::new("who")).unwrap_or_default();
    parse_who(&who)
}

fn parse_who(text: &str) -> Origins {
    let remote = |line: &str| {
        let line = line.trim_end();
        let host = line.strip_suffix(')')?.rsplit_once('(')?.1;
        let tty = line.split_whitespace().nth(1)?;
        Some((tty.to_string(), host.to_string()))
    };
    text.lines().filter_map(remote).collect()
}

/// The foreground process of each of these terminals. Only these: naming the
/// terminal of every process takes ps 100 ms on macOS.
pub fn foreground(ttys: &[&str]) -> HashMap<String, u32> {
    if ttys.is_empty() {
        return HashMap::new();
    }
    let mut ps = Command::new("ps");
    ps.args(["-o", "pid=,tpgid=,tty=", "-t", &ttys.join(",")]);
    parse_ps(&run::output(&mut ps).unwrap_or_default())
}

fn parse_ps(text: &str) -> HashMap<String, u32> {
    let leader = |line: &str| {
        let mut f = line.split_whitespace();
        let (pid, group) = (f.next()?, f.next()?);
        (pid == group).then_some((f.next()?.into(), pid.parse().ok()?))
    };
    text.lines().filter_map(leader).collect()
}

/// Stands in for what could not be read: silence would say there is nothing.
pub fn failed(error: &anyhow::Error) -> Value {
    json!({ "error": format!("{error:#}") })
}

impl Server {
    pub fn unread(socket: &Socket, error: &anyhow::Error) -> Server {
        Server {
            name: socket.name.clone(),
            facts: object(failed(error)),
            sessions: Object::from_iter([(socket.name.clone(), failed(error))]),
            ..Server::default()
        }
    }
}

fn bare(tty: &str) -> &str {
    tty.strip_prefix("/dev/").unwrap_or(tty)
}

pub(crate) fn object(value: Value) -> Object {
    match value {
        Value::Object(o) => o,
        _ => Object::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_server_is_read_in_one_go() {
        let socket = Socket { name: "lab".into(), path: "/t/lab".into() };
        let origins = parse_who("isg ttys9 Dec 26 19:00 (box)\nisg ttys1 x\n");
        let text = "session\t7\t100\t3.8a\t$3\t2\t50\trc/main\n\
            session\t7\t100\t3.8a\t$1\t1\t60\ta b\tc\n\
            client\t$3\t/dev/ttys9\tattached,focused,UTF-8\t%12\t2:vim\n\
            client\t$3\t/dev/ttys1\tattached\t%13\t2:vim\n\
            client\t$8\t/dev/ttys2\t\t%14\t1:gone\n\
            pane\t%12\t0\t/dev/ttys012\t/home/me/x y\nbroken\tline\n\
            pane\t%13\t1\t/dev/ttys013\t/home/me\n";
        let s = parse(&socket, text, &origins).unwrap();
        assert_eq!(s.facts["session_count"], 2);
        assert_eq!(s.facts["pid"], 7);
        assert_eq!(s.facts["client"], json!(["ttys9", "ttys1"]));
        let order: Vec<_> = s.sessions.keys().collect();
        assert_eq!(order, ["lab-3", "lab-1"], "tmux's order");
        assert_eq!(s.sessions["lab-1"]["name"], "a b\tc");
        assert_eq!(
            s.sessions["lab-3"]["client"],
            json!([
                {"tty": "ttys9", "window": "2:vim", "from": "box"},
                {"tty": "ttys1", "window": "2:vim", "from": null},
            ])
        );
        assert_eq!(s.ttys["%12"], "ttys012");
        assert_eq!(s.ttys.len(), 1, "a dead pane is no one's");
        assert_eq!(s.dirs, ["/home/me/x y"]);
        assert_eq!(s.focused, ["%12"]);
    }

    #[test]
    fn the_foreground_process_leads_its_group() {
        let text = "  10  30 ttys012\n  30  30 ttys012\n  31  30 ttys012\n\
            \x20 40   0 ??\n  50  50 pts/3\n";
        let got = parse_ps(text);
        assert_eq!(got.get("ttys012"), Some(&30));
        assert_eq!(got.get("pts/3"), Some(&50));
        assert_eq!(got.len(), 2);
    }
}
