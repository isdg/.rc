//! Collecting this machine's facts, only the kinds asked for: git and
//! launchd are slow, and most questions don't need them.

use crate::tmux::{Origins, Server, Socket};
use crate::tree::{Facts, Object, KINDS};
use crate::{agent, job, machine, patch, tmux, worktree};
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
    pub sockets: Vec<Socket>,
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
        let mut servers = Ok(Vec::new());
        let mut agents = Ok(Object::new());
        let mut scans = scans.into_iter();
        for (socket, read) in sockets.iter().zip(reads) {
            let read = read.join().expect("no panic");
            let rows = scans.next().map(|s| s.join().expect("no panic"));
            // a server that closed meanwhile is gone, not a failure
            let failed = read.is_err() || matches!(rows, Some(Err(_)));
            if failed && !socket.answers() {
                continue;
            }
            match (read, rows) {
                (Err(e), _) => {
                    agents = Err(anyhow!("{e:#}"));
                    servers = Err(e);
                    break;
                }
                (Ok(server), rows) => {
                    match (&mut agents, rows) {
                        (Ok(all), Some(Ok(rows))) => {
                            all.append(&mut agent::in_panes(&server, rows))
                        }
                        (Ok(_), Some(Err(e))) => agents = Err(e),
                        _ => {}
                    }
                    servers.as_mut().expect("no error yet").push(server);
                }
            }
        }
        Panes { sockets: sockets.clone(), servers, agents }
    })
}

/// The facts of `kinds`, all of them when empty. `fresh` also checks every
/// worktree for work not committed or pushed, not only those with an agent.
pub fn collect(kinds: &[&str], fresh: bool) -> Facts {
    let wants = |some: &[&str]| {
        kinds.is_empty() || some.iter().any(|k| kinds.contains(k))
    };
    let home = &home();
    let list = &patch::list_path(home);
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
            if let (Ok(agents), Some(Ok(named))) = (&mut agents, named) {
                agent::add_claude(agents, &named, home);
            }
            if let Some(vault) = vault {
                let vault = vault.join().expect("no panic");
                let found = worktrees(&panes.servers, &agents, &vault, fresh);
                facts.insert("worktree".into(), told(found));
            }
            let each = |of: fn(&Server) -> Object| {
                let servers = panes.servers.as_ref();
                let servers = servers.map_err(|e| format!("{e:#}"))?;
                Ok(Value::Object(servers.iter().flat_map(of).collect()))
            };
            facts.insert("session".into(), each(|s| s.sessions.clone()));
            facts.insert(
                "server".into(),
                each(|s| {
                    let facts = Value::Object(s.facts.clone());
                    Object::from_iter([(s.name.clone(), facts)])
                }),
            );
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
    facts.insert("patch".into(), patch::read(list).map(Value::Object));
    facts.insert("patch_listed".into(), Ok(json!(patch::listed(list))));
    facts.retain(|kind, _| wants(&[kind]));
    debug_assert!(facts.keys().all(|k| KINDS.contains(&k.as_str())));
    facts
}

fn told(found: Result<Object>) -> Result<Value, String> {
    found.map(Value::Object).map_err(|e| format!("{e:#}"))
}

fn worktrees(
    servers: &Result<Vec<Server>>,
    agents: &Result<Object>,
    vault: &std::path::Path,
    fresh: bool,
) -> Result<Object> {
    let home = &home();
    let none = Object::new();
    let agents = agents.as_ref().unwrap_or(&none);
    let panes = servers.iter().flatten().flat_map(|s| s.dirs.iter().cloned());
    let theirs = agents.values().filter_map(|a| a["dir"].as_str());
    let theirs = theirs.map(|dir| untilde(dir, home));
    let dirs: BTreeSet<PathBuf> =
        panes.chain(theirs).map(PathBuf::from).collect();
    let mut found = worktree::read(&dirs, vault)?;
    worktree::add_agents(&mut found, agents, home);
    worktree::check(&mut found, |w| {
        fresh || w["agent"].as_array().is_some_and(|a| !a.is_empty())
    });
    for w in found.values_mut() {
        w["dir"] = tilde(w["dir"].as_str().unwrap_or(""), home).into();
    }
    Ok(found)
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
