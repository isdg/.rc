//! Collecting this machine's facts, only the kinds asked for: git and
//! launchd are slow, and most questions don't need them.

use crate::tmux::{Origins, Server};
use crate::tree::{Facts, Object, KINDS};
use crate::{agent, job, machine, patch, run, tmux, worktree};
use anyhow::{anyhow, Result};
use serde_json::{json, Value};
use std::collections::BTreeSet;
use std::path::PathBuf;
use std::sync::OnceLock;
use std::time::{SystemTime, UNIX_EPOCH};

pub fn home() -> String {
    std::env::var("HOME").unwrap_or_default()
}

pub fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

/// `$HOME/x` as `~/x`, the way orchbus writes directories.
pub fn tilde(path: &str, home: &str) -> String {
    match path.strip_prefix(home) {
        Some(rest) if rest.is_empty() || rest.starts_with('/') => {
            format!("~{rest}")
        }
        _ => path.into(),
    }
}

pub fn untilde(path: &str, home: &str) -> String {
    match path.strip_prefix('~') {
        Some(rest) if rest.is_empty() || rest.starts_with('/') => {
            format!("{home}{rest}")
        }
        _ => path.into(),
    }
}

/// The tmux servers and the agents in their panes.
pub struct Panes {
    pub servers: Result<Vec<Server>>,
    pub agents: Result<Object>,
}

/// All servers at once, and orchbus beside tmux.
pub fn panes(with_agents: bool) -> Panes {
    let sockets = tmux::live();
    let origins: &OnceLock<Origins> = &OnceLock::new();
    std::thread::scope(|s| {
        let scan = |socket| s.spawn(move || agent::scan(socket));
        let scans: Vec<_> = if with_agents {
            sockets.iter().map(scan).collect()
        } else {
            Vec::new()
        };
        let read = |socket| {
            s.spawn(move || {
                tmux::read(socket, origins.get_or_init(tmux::origins))
            })
        };
        let reads: Vec<_> = sockets.iter().map(read).collect();
        let mut orchbus = None;
        let mut servers = Vec::new();
        let mut agents = Object::new();
        let mut scans = scans.into_iter();
        for (socket, read) in sockets.iter().zip(reads) {
            let read = read.join().expect("no panic");
            let rows = scans.next().map(|s| s.join().expect("no panic"));
            let failed = read.is_err() || matches!(rows, Some(Err(_)));
            // a server that closed meanwhile is gone, not a failure
            if failed && !socket.answers() {
                continue;
            }
            match &read {
                Err(e) if run::missing(e) => {
                    let e = format!("{e:#}");
                    return Panes {
                        servers: Err(anyhow!(e.clone())),
                        agents: Err(anyhow!(e)),
                    };
                }
                _ => {}
            }
            let server = read.unwrap_or_else(|e| Server::unread(socket, &e));
            match rows {
                None => {}
                // without tmux no telling which panes are alive
                Some(Ok(_)) if server.facts.contains_key("error") => {
                    let error = Value::Object(server.facts.clone());
                    agents.insert(server.name.clone(), error);
                }
                Some(Ok(rows)) => {
                    agents.append(&mut agent::in_panes(&server, rows));
                }
                Some(Err(e)) if run::missing(&e) => orchbus = Some(e),
                Some(Err(e)) => {
                    agents.insert(server.name.clone(), tmux::failed(&e));
                }
            }
            servers.push(server);
        }
        let agents = orchbus.map_or(Ok(agents), Err);
        let servers = Ok(servers);
        Panes { servers, agents }
    })
}

/// The facts of `kinds`, all of them when empty. `fresh` also checks every
/// worktree for work not committed or pushed, not only those with an agent.
pub fn collect(kinds: &[&str], fresh: bool) -> Facts {
    let wants = |some: &[&str]| {
        kinds.is_empty() || some.iter().any(|k| kinds.contains(k))
    };
    let home = &home();
    let mut facts = Facts::new();
    std::thread::scope(|s| {
        let version =
            wants(&["version"]).then(|| s.spawn(|| machine::version(home)));
        let host = wants(&["machine"]).then(|| s.spawn(machine::read));
        let jobs = wants(&["job"]).then(|| s.spawn(|| job::read(home)));
        let vault =
            wants(&["worktree"]).then(|| s.spawn(|| worktree::vault(home)));
        let with_agents = wants(&["agent", "worktree"]);
        let claude = with_agents.then(|| s.spawn(agent::claude_sessions));

        if wants(&["server", "session", "agent", "worktree"]) {
            let panes = panes(with_agents);
            let mut agents = panes.agents;
            if let (Ok(agents), Ok(servers)) = (&mut agents, &panes.servers) {
                agent::add_pids(agents, servers);
            }
            let named = claude.map(|c| c.join().expect("no panic"));
            match (&mut agents, named) {
                (Ok(agents), Some(Ok(named))) => {
                    agent::add_claude(agents, &named, home);
                }
                (Ok(agents), Some(Err(e))) if !run::missing(&e) => {
                    let error = tmux::failed(&e);
                    agents.insert(agent::BACKGROUND.into(), error);
                }
                _ => {}
            }
            if let Some(vault) = vault {
                let vault = vault.join().expect("no panic");
                let dirs = dirs(&panes.servers, &agents);
                let listed = worktree::read(&dirs, &vault, home);
                let found = worktrees(listed, &panes.servers, &agents);
                let found = found.map(|mut found| {
                    worktree::check(&mut found, |w| {
                        fresh || worktree::has_agent(w)
                    });
                    found
                });
                facts.insert("worktree".into(), told(found));
            }
            facts.extend(servers(&panes.servers));
            facts.insert("agent".into(), told(agents));
        }
        if let Some(version) = version {
            let version = version.join().expect("no panic");
            facts.insert("version".into(), Ok(version));
        }
        if let Some(host) = host {
            facts.insert("machine".into(), Ok(host.join().expect("no panic")));
        }
        if let Some(jobs) = jobs {
            facts.insert("job".into(), told(jobs.join().expect("no panic")));
        }
    });
    facts.extend(patches(home));
    facts.retain(|kind, _| wants(&[kind]));
    debug_assert!(facts.keys().all(|k| KINDS.contains(&k.as_str())));
    facts
}

/// A kind's facts, or why there are none.
pub type Told = std::result::Result<Value, String>;

pub fn told(found: Result<Object>) -> Told {
    found.map(Value::Object).map_err(|e| format!("{e:#}"))
}

/// Where the panes and the agents are.
pub fn dirs(
    servers: &Result<Vec<Server>>,
    agents: &Result<Object>,
) -> BTreeSet<PathBuf> {
    let home = &home();
    let panes = servers.iter().flatten().flat_map(|s| s.dirs.iter().cloned());
    let theirs = agents.iter().flat_map(|a| a.values());
    let theirs = theirs.filter_map(|a| a["dir"].as_str());
    let theirs = theirs.map(|dir| untilde(dir, home));
    panes.chain(theirs).map(PathBuf::from).collect()
}

/// Add to the worktrees listed who works in each, and the servers that could
/// not be read: they may hold more.
pub fn worktrees(
    listed: Result<Object>,
    servers: &Result<Vec<Server>>,
    agents: &Result<Object>,
) -> Result<Object> {
    let mut found = listed?;
    let servers = servers.as_ref().map_err(|e| anyhow!("{e:#}"))?;
    for server in servers.iter().filter(|s| s.facts.contains_key("error")) {
        let error = Value::Object(server.facts.clone());
        found.insert(server.name.clone(), error);
    }
    worktree::add_agents(&mut found, agents.as_ref().ok());
    Ok(found)
}

/// The `server` and `session` kinds.
pub fn servers(found: &Result<Vec<Server>>) -> [(String, Told); 2] {
    let each = |of: fn(&Server) -> Object| {
        let servers = found.as_ref().map_err(|e| format!("{e:#}"))?;
        Ok(Value::Object(servers.iter().flat_map(of).collect()))
    };
    let server = |s: &Server| {
        let facts = Value::Object(s.facts.clone());
        Object::from_iter([(s.name.clone(), facts)])
    };
    [
        ("server".into(), each(server)),
        ("session".into(), each(|s| s.sessions.clone())),
    ]
}

/// The `patch` and `patch_listed` kinds.
pub fn patches(home: &str) -> [(String, Told); 2] {
    let list = &patch::list_path(home);
    [
        ("patch".into(), patch::read(list).map(Value::Object)),
        ("patch_listed".into(), Ok(json!(patch::listed(list)))),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn home_is_a_tilde_only_at_a_boundary() {
        assert_eq!(tilde("/h/me/x", "/h/me"), "~/x");
        assert_eq!(tilde("/h/me", "/h/me"), "~");
        assert_eq!(tilde("/h/meta", "/h/me"), "/h/meta");
        for path in ["/h/me/x", "/h/me", "/tmp", "/h/meta"] {
            assert_eq!(untilde(&tilde(path, "/h/me"), "/h/me"), path);
        }
    }
}
