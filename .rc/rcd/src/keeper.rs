//! Keeping the tree current: tmux and the agents every few seconds, slower
//! sources on clocks of their own, so that they never hold up the scan.

use crate::collect::{self, home, now, told, Told};
use crate::tree::{Object, Tree, KINDS};
use crate::{agent, job, machine, notify, run, tmux, worktree};
use anyhow::Result;
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;
use tokio::sync::watch;

/// How long between two scans; `$RCD_SCAN_MS` in tests.
pub fn scan_pause() -> Duration {
    let set = std::env::var("RCD_SCAN_MS").ok().and_then(|ms| ms.parse().ok());
    set.map_or(Duration::from_secs(5), Duration::from_millis)
}

/// Claude Code's names and git's list of worktrees.
const NAMES: Duration = Duration::from_secs(30);
/// The jobs, and work to lose where an agent was busy.
const SLOW: Duration = Duration::from_secs(60);
/// Work to lose where agents sit idle: you may work there too.
const IDLE: u64 = 600;
/// In seconds: no kind is this old, unless rcd hangs or the machine slept.
pub const LATE: u64 = 2 * SLOW.as_secs();

/// The tree, and when each kind of this machine was last read.
#[derive(Clone, Default)]
pub struct Snapshot {
    pub tree: Tree,
    pub at: BTreeMap<String, u64>,
    /// How many scans the clock has made: one asked for in between is no
    /// sign that time went by.
    pub scans: u64,
}

impl Snapshot {
    /// Has every kind been read once?
    pub fn ready(&self) -> bool {
        KINDS.iter().all(|kind| self.at.contains_key(*kind))
    }
}

pub struct Keeper {
    pub host: String,
    vault: PathBuf,
    current: watch::Sender<Arc<Snapshot>>,
    /// Held for a whole scan: a second one would only repeat it.
    scanning: Mutex<Slow>,
}

/// What the slower clocks found, for the scans in between.
#[derive(Default)]
struct Slow {
    /// The last answer, and why there is no newer one.
    claude: Vec<Object>,
    claude_failed: Option<anyhow::Error>,
    /// The worktrees of the repos in these directories.
    listed: Option<(BTreeSet<PathBuf>, Object)>,
    /// List them again.
    relist: bool,
    /// A worktree's `dirty`, `unpushed` and `checked`, by directory.
    checks: HashMap<String, [Value; 3]>,
    /// Directories an agent was busy in since the last check.
    busy: HashSet<String>,
}

const CHECKED: [&str; 3] = ["dirty", "unpushed", "checked"];

impl Keeper {
    pub fn new() -> Arc<Keeper> {
        Arc::new(Keeper {
            host: machine::host(),
            vault: worktree::vault(&home()),
            current: watch::Sender::new(Arc::default()),
            scanning: Mutex::default(),
        })
    }

    pub fn subscribe(&self) -> watch::Receiver<Arc<Snapshot>> {
        self.current.subscribe()
    }

    /// Read everything once, then keep at it, each clock on its own thread.
    pub fn start(self: &Arc<Self>) {
        std::thread::scope(|s| {
            s.spawn(|| self.ask_claude());
            s.spawn(|| self.read_slow());
        });
        let every =
            |pause: Duration, mut work: Box<dyn FnMut(&Keeper) + Send>| {
                let keeper = Arc::clone(self);
                std::thread::spawn(move || loop {
                    work(&keeper);
                    std::thread::sleep(pause);
                });
            };
        let mut waiting = notify::Waiting::default();
        every(
            scan_pause(),
            Box::new(move |k| {
                waiting.update(&k.scan());
                k.current.send_modify(|s| Arc::make_mut(s).scans += 1);
            }),
        );
        every(SLOW, Box::new(|k| k.check(false)));
        let after = |pause: Duration, work: fn(&Keeper)| {
            let keeper = Arc::clone(self);
            std::thread::spawn(move || loop {
                std::thread::sleep(pause);
                work(&keeper);
            });
        };
        after(NAMES, |k| {
            k.ask_claude();
            k.slow().relist = true;
        });
        after(SLOW, Keeper::read_slow);
    }

    /// Read `kind` again now, all kinds without one, and look for work to
    /// lose in every worktree.
    pub fn refresh(&self, kind: Option<&str>) {
        let wants = |kinds: &[&str]| kind.is_none_or(|k| kinds.contains(&k));
        if wants(&["agent"]) {
            self.ask_claude();
        }
        if wants(&["version", "machine", "job"]) {
            self.read_slow();
        }
        self.slow().relist = true;
        self.scan();
        if wants(&["worktree"]) {
            self.check(true);
            self.scan();
        }
    }

    /// Read the version again: a merge shows at the next request.
    pub fn read_version(&self) {
        let mut version = machine::version(&home());
        version["rcd"] = env!("RC_VERSION").into();
        self.publish([("version".into(), Ok(version))]);
    }

    fn read_slow(&self) {
        self.read_version();
        self.publish([
            ("machine".into(), Ok(machine::read())),
            ("job".into(), told(job::read(&home()))),
        ]);
    }

    fn slow(&self) -> MutexGuard<'_, Slow> {
        self.scanning.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn ask_claude(&self) {
        let sessions = agent::claude_sessions();
        let mut slow = self.slow();
        slow.claude_failed = None;
        match sessions {
            Ok(sessions) => slow.claude = sessions,
            Err(e) if run::missing(&e) => slow.claude.clear(),
            Err(e) => slow.claude_failed = Some(e),
        }
    }

    fn scan(&self) -> notify::Scan {
        let mut slow = self.slow();
        let before = self.current.borrow().clone();
        let before = |kind: &str| {
            let own = before.tree.get(&self.host);
            match own.and_then(|facts| facts.get(kind)) {
                Some(Ok(Value::Object(items))) => items.clone(),
                _ => Object::new(),
            }
        };
        let panes = collect::panes(true);
        let mut agents = panes.agents;
        if let (Ok(agents), Ok(servers)) = (&mut agents, &panes.servers) {
            agent::add_pids(agents, servers);
            agent::add_claude(agents, &slow.claude, &home());
            if let Some(e) = &slow.claude_failed {
                agents.insert(agent::BACKGROUND.into(), tmux::failed(e));
            }
        }
        if let Ok(agents) = &mut agents {
            keep_unread(agents, &before("agent"));
        }
        let mut dirs = collect::dirs(&panes.servers, &agents);
        let unread = |s: &tmux::Server| s.facts.contains_key("error");
        if panes.servers.iter().flatten().any(unread) {
            dirs.extend(slow.listed.iter().flat_map(|(of, _)| of.clone()));
        }
        let stale = std::mem::take(&mut slow.relist);
        let known = slow.listed.take();
        let known = known.filter(|(of, _)| !stale && *of == dirs);
        let listed = match known {
            Some((_, listed)) => Ok(listed),
            None => worktree::read(&dirs, &self.vault, &home()),
        };
        slow.listed = listed.as_ref().ok().map(|l| (dirs, l.clone()));
        let mut found = collect::worktrees(listed, &panes.servers, &agents);
        let busy = busy(&found, &agents);
        slow.busy.extend(busy);
        for w in found.iter_mut().flat_map(|found| found.values_mut()) {
            let checks = w["dir"].as_str().and_then(|d| slow.checks.get(d));
            for (fact, value) in
                CHECKED.iter().zip(checks.into_iter().flatten())
            {
                w[*fact] = value.clone();
            }
        }
        let focused = panes.servers.iter().flatten();
        let scan = notify::Scan::new(&agents, focused);
        let mut servers = collect::servers(&panes.servers);
        if let (_, Ok(Value::Object(sessions))) = &mut servers[1] {
            keep_unread(sessions, &before("session"));
        }
        self.publish(servers);
        self.publish(collect::patches(&home()));
        self.publish([
            ("agent".into(), told(agents)),
            ("worktree".into(), told(found)),
        ]);
        scan
    }

    /// Look for work to lose, in `all` worktrees or where agents work; the
    /// next scan shows it. git reads the whole checkout for it, so one where
    /// nothing went on can wait.
    fn check(&self, all: bool) {
        let snapshot = self.current.borrow().clone();
        let own = snapshot.tree.get(&self.host);
        let known = own.and_then(|facts| facts.get("worktree"));
        let Some(Ok(Value::Object(known))) = known else {
            return;
        };
        let busy = std::mem::take(&mut self.slow().busy);
        let due = |w: &Value| {
            let dir = w["dir"].as_str().unwrap_or("");
            let age = now().saturating_sub(w["checked"].as_u64().unwrap_or(0));
            all || worktree::has_agent(w) && (busy.contains(dir) || age >= IDLE)
        };
        let mut checked = known.clone();
        worktree::check(&mut checked, due);
        let mut slow = self.slow();
        for (name, _) in known.iter().filter(|(_, w)| due(w)) {
            let w = &checked[name];
            let dir = w["dir"].as_str().unwrap_or("").to_string();
            slow.checks.insert(dir, CHECKED.map(|fact| w[fact].clone()));
        }
        slow.checks.retain(|dir, _| known.values().any(|w| w["dir"] == *dir));
    }

    fn publish(&self, facts: impl IntoIterator<Item = (String, Told)>) {
        self.current.send_modify(|snapshot| {
            let snapshot = Arc::make_mut(snapshot);
            let own = snapshot.tree.entry(self.host.clone()).or_default();
            for (kind, value) in facts {
                snapshot.at.insert(kind.clone(), now());
                own.insert(kind, value);
            }
        });
    }
}

/// Unreadable is not gone: beside the error of a server stay the items it had
/// `before`.
fn keep_unread(items: &mut Object, before: &Object) {
    let failed = |(name, item): (&String, &Value)| {
        (!item["error"].is_null()).then(|| name.clone())
    };
    let failed: Vec<String> = items.iter().filter_map(failed).collect();
    let of = |item: &Value, name: &String| item["server"] == name.as_str();
    for (name, item) in before {
        if item["error"].is_null() && failed.iter().any(|f| of(item, f)) {
            items.entry(name).or_insert_with(|| item.clone());
        }
    }
}

/// The worktrees an agent is doing something in.
fn busy(worktrees: &Result<Object>, agents: &Result<Object>) -> Vec<String> {
    let (Ok(worktrees), Ok(agents)) = (worktrees, agents) else {
        return Vec::new();
    };
    let runs = |name: &Value| {
        let agent = name.as_str().and_then(|name| agents.get(name));
        agent.is_some_and(|a| a["state"] == "running")
    };
    let here = |w: &&Value| {
        w["agent"].as_array().is_some_and(|names| names.iter().any(runs))
    };
    let busy = worktrees.values().filter(here);
    busy.filter_map(|w| Some(w["dir"].as_str()?.to_string())).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_server_unread_once_keeps_its_items() {
        let object = |v: Value| v.as_object().unwrap().clone();
        let before = object(json!({
            "a-1": {"server": "a", "state": "idle", "kind": null},
            "b-1": {"server": "b", "state": "idle", "kind": null},
            "77": {"server": null, "kind": "background"},
            "old": {"error": "no"},
        }));
        let mut now = object(json!({"a": {"error": "orchbus: no"}}));
        keep_unread(&mut now, &before);
        assert_eq!(now.keys().collect::<Vec<_>>(), ["a", "a-1"], "b-1 is gone");
    }

    #[test]
    fn a_worktree_is_busy_while_an_agent_there_is() {
        let object = |v: Value| Ok(v.as_object().unwrap().clone());
        let worktrees = object(json!({
            "x": {"dir": "~/x", "agent": ["a-1", "a-2"]},
            "y": {"dir": "~/y", "agent": ["a-2"]},
            "z": {"dir": "~/z", "agent": []},
            "lab": {"error": "no"},
        }));
        let agents = object(json!({
            "a-1": {"state": "running"}, "a-2": {"state": "idle"},
        }));
        assert_eq!(busy(&worktrees, &agents), ["~/x"]);
    }
}
