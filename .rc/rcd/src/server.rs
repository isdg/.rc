//! The tree over HTTP on a Unix socket, for this user only.

use crate::event::View;
use crate::keeper::{Keeper, Snapshot};
use crate::tree::{self, Node, Path};
use anyhow::{bail, Context, Result};
use axum::body::Body;
use axum::extract::{self, Query, State};
use axum::http::{header, HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::Router;
use futures_util::stream;
use serde_json::Value;
use std::fs::{DirBuilder, File, Permissions};
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::PathBuf;
use std::sync::Arc;
use tokio::net::{UnixListener, UnixStream};
use tokio::signal::unix::{signal, SignalKind};
use tokio::sync::watch;

/// What `sun_path` holds on macOS, the shorter of the two.
const LONGEST: usize = 103;

/// One path on every system, so that it can be forwarded without asking.
pub fn socket_path() -> PathBuf {
    PathBuf::from(crate::collect::home()).join(".local/state/rcd/rcd.sock")
}

pub async fn run() -> Result<()> {
    let path = socket_path();
    let shown = path.display();
    if path.as_os_str().len() > LONGEST {
        bail!("{shown}: longer than a socket's path may be");
    }
    let dir = path.parent().context("no directory")?;
    DirBuilder::new().recursive(true).mode(0o700).create(dir)?;
    std::fs::set_permissions(dir, Permissions::from_mode(0o700))?;
    let lock = File::create(dir.join("rcd.lock"))?;
    if lock.try_lock().is_err() {
        bail!("another rcd holds {shown}");
    }
    // ours by the lock, so whoever left it is gone
    let _ = std::fs::remove_file(&path);
    let listener =
        UnixListener::bind(&path).with_context(|| shown.to_string())?;
    std::fs::set_permissions(&path, Permissions::from_mode(0o600))?;

    let keeper = Keeper::new();
    let first = Arc::clone(&keeper);
    std::thread::spawn(move || first.start());
    let app = Router::new()
        .route("/v1", get(all))
        .route("/v1/", get(all))
        .route("/v1/event", get(events))
        .route("/v1/{*path}", get(one))
        .fallback(|| async { problem(StatusCode::NOT_FOUND, "see /v1/") })
        .with_state(keeper);
    let mut stop = signal(SignalKind::terminate())?;
    tokio::select! {
        served = axum::serve(Own(listener), app) => served?,
        _ = stop.recv() => {}
        _ = tokio::signal::ctrl_c() => {}
    }
    std::fs::remove_file(&path)?;
    Ok(())
}

/// Lets in only this user, whatever the file's mode became.
struct Own(UnixListener);

impl axum::serve::Listener for Own {
    type Io = UnixStream;
    type Addr = ();

    async fn accept(&mut self) -> (UnixStream, ()) {
        let me = rustix::process::getuid().as_raw();
        loop {
            match self.0.accept().await {
                Ok((io, _)) => match io.peer_cred() {
                    Ok(peer) if peer.uid() == me => return (io, ()),
                    _ => eprintln!("rcd: refused another user"),
                },
                // out of file handles, most likely: give it a moment
                Err(e) => {
                    eprintln!("rcd: accept: {e}");
                    tokio::time::sleep(std::time::Duration::from_secs(1)).await;
                }
            }
        }
    }

    fn local_addr(&self) -> std::io::Result<()> {
        Ok(())
    }
}

fn problem(status: StatusCode, text: &str) -> Response {
    (status, [(header::SERVER, NAME)], format!("{text}\n")).into_response()
}

const NAME: &str = concat!("rcd/", env!("CARGO_PKG_VERSION"));

async fn all(keeper: State<Arc<Keeper>>, headers: HeaderMap) -> Response {
    one(keeper, extract::Path(String::new()), headers).await
}

async fn one(
    State(keeper): State<Arc<Keeper>>,
    extract::Path(text): extract::Path<String>,
    headers: HeaderMap,
) -> Response {
    let path = match Path::parse(&text) {
        Ok(path) => path,
        Err(e) => return problem(StatusCode::NOT_FOUND, &e.to_string()),
    };
    let has = |name, what: &str| {
        let value = headers.get(name).and_then(|v| v.to_str().ok());
        value.is_some_and(|v| v.contains(what))
    };
    let fresh = has(header::CACHE_CONTROL, "no-cache");
    let mut current = keeper.subscribe();
    let ready = current.wait_for(|s| s.ready()).await.is_ok();
    let kind = path.kind.clone();
    if ready && (fresh || kind.as_deref().is_none_or(|k| k == "version")) {
        let keeper = Arc::clone(&keeper);
        let read = move || match fresh {
            true => keeper.refresh(kind.as_deref()),
            false => keeper.read_version(),
        };
        let _ = tokio::task::spawn_blocking(read).await;
    }
    let snapshot = current.borrow().clone();
    match tree::get(&snapshot.tree, &path, &keeper.host) {
        Ok(node) => {
            let age = age(&snapshot, &path).to_string();
            let json = has(header::ACCEPT, "application/json");
            let (kind, body) = body(node, json);
            let headers = [
                (header::SERVER, NAME),
                (header::CONTENT_TYPE, kind),
                (header::AGE, &age),
            ];
            (headers, body).into_response()
        }
        Err(tree::Error::Missing(e)) => problem(StatusCode::NOT_FOUND, &e),
        Err(tree::Error::Failed(e)) => {
            problem(StatusCode::SERVICE_UNAVAILABLE, &e)
        }
    }
}

/// How old the oldest part of an answer is.
fn age(snapshot: &Snapshot, path: &Path) -> u64 {
    let of = |(kind, at): (&String, &u64)| {
        path.kind.as_ref().is_none_or(|k| k == kind).then_some(*at)
    };
    let oldest = snapshot.at.iter().filter_map(of).min();
    oldest.map_or(0, |at| crate::collect::now().saturating_sub(at))
}

const JSON: &str = "application/json";

/// A fact is plain text, unless the reader wants to know a number from a word.
fn body(node: Node, json: bool) -> (&'static str, String) {
    let value = match node {
        Node::Many(all) => all.into_iter().map(Value::Object).collect(),
        Node::One(object) => Value::Object(object),
        Node::Fact(Value::String(text)) if !json => {
            return ("text/plain; charset=utf-8", text + "\n");
        }
        Node::Fact(value) => value,
    };
    (JSON, format!("{value}\n"))
}

#[derive(serde::Deserialize)]
struct Under {
    #[serde(default)]
    under: String,
    /// Also say when a scan ended, changes or none.
    #[serde(default)]
    scans: bool,
}

/// The present state as `added`, then `ready`, then every change, a JSON
/// object a line.
async fn events(
    State(keeper): State<Arc<Keeper>>,
    Query(Under { under, scans }): Query<Under>,
) -> Response {
    let under = match Path::parse(&under) {
        Ok(path) => path.on(&keeper.host),
        Err(e) => return problem(StatusCode::NOT_FOUND, &e.to_string()),
    };
    let mut current = keeper.subscribe();
    if current.wait_for(|s| s.ready()).await.is_err() {
        return problem(StatusCode::SERVICE_UNAVAILABLE, "stopping");
    }
    if let Err(e) = under.check(&current.borrow().tree) {
        return problem(StatusCode::NOT_FOUND, &e.to_string());
    }
    let (host, name) = (under.machine.clone(), under.name.clone());
    // a scan that could not read the item says nothing about it
    let told = move |snapshot: &Snapshot| {
        let (Some(host), Some(name)) = (&host, &name) else { return true };
        let agents = snapshot.tree.get(host).and_then(|f| f.get("agent"));
        match agents {
            Some(Ok(agents)) => crate::agent::readable(agents, name),
            _ => false,
        }
    };
    let told = Arc::new(told);
    let start = (current, View::new(under), None);
    type Reader = (watch::Receiver<Arc<Snapshot>>, View, Option<u64>);
    let next = move |(mut current, mut view, mut last): Reader| {
        let told = Arc::clone(&told);
        async move {
            loop {
                if last.is_some() {
                    current.changed().await.ok()?;
                }
                let snapshot = current.borrow_and_update().clone();
                let changes = view.update(&snapshot.tree);
                let mut text: String =
                    changes.iter().map(|c| format!("{c}\n")).collect();
                if last.is_none() {
                    text.push_str("{\"change\":\"ready\"}\n");
                } else if last != Some(snapshot.scans) {
                    last = Some(snapshot.scans);
                    if scans && told(&snapshot) {
                        text.push_str("{\"change\":\"scan\"}\n");
                    }
                }
                if !text.is_empty() {
                    let text = Ok::<_, std::convert::Infallible>(text);
                    return Some((text, (current, view, Some(snapshot.scans))));
                }
            }
        }
    };
    let lines = stream::unfold(start, next);
    let headers =
        [(header::SERVER, NAME), (header::CONTENT_TYPE, "application/jsonl")];
    (headers, Body::from_stream(lines)).into_response()
}
