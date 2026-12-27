//! Git worktrees of the repos your panes are in: where the work is, whose it
//! is, and what would be lost.

use crate::run;
use crate::tree::Object;
use anyhow::Result;
use serde_json::{json, Value};
use std::collections::{BTreeSet, HashMap};
use std::path::{Path, PathBuf};
use std::process::Command;

/// Checks at a time: more only makes git wait for the disk.
const PARALLEL: usize = 8;

/// The notes vault: private, so never treated as a repo.
pub fn vault(home: &str) -> PathBuf {
    let set = std::env::var_os("PALACE_DIR").filter(|d| !d.is_empty());
    let asked = || {
        let path = run::output(Command::new("plc").arg("config")).ok()?;
        let path = path.trim();
        (!path.is_empty()).then(|| PathBuf::from(path))
    };
    let vault = set.map(PathBuf::from).or_else(asked);
    vault.unwrap_or_else(|| Path::new(home).join("palace"))
}

/// The worktrees of every repo that holds one of `dirs`.
pub fn read(dirs: &BTreeSet<PathBuf>, vault: &Path) -> Result<Object> {
    let real = std::fs::canonicalize(vault);
    let within = |path: &Path| {
        path.starts_with(vault)
            || real.as_ref().is_ok_and(|real| path.starts_with(real))
    };
    let private = |path: &Path| {
        within(path) || std::fs::canonicalize(path).is_ok_and(|p| within(&p))
    };
    // tmux knows no directory for some panes; "" would mean our own
    let known = dirs.iter().filter(|d| d.is_absolute());
    let public = known.filter(|d| !private(d));
    let repos: BTreeSet<PathBuf> =
        public.filter_map(|d| git_dir(d)).filter(|r| !private(r)).collect();
    let lists: Vec<Result<Vec<Object>>> = std::thread::scope(|s| {
        let list = |repo: &'_ PathBuf| {
            let repo = repo.clone();
            s.spawn(move || list(&repo))
        };
        let threads: Vec<_> = repos.iter().map(list).collect();
        threads.into_iter().map(|t| t.join().expect("no panic")).collect()
    });
    let mut all = Vec::new();
    for list in lists {
        match list {
            Err(e) if run::missing(&e) => return Err(e),
            // a repo git can't read must not hide the others
            list => all.extend(list.unwrap_or_default()),
        }
    }
    all.retain(|w| !private(Path::new(w["dir"].as_str().unwrap_or(""))));
    Ok(named(all))
}

/// The common git directory of the repo `dir` is in, without running git.
fn git_dir(dir: &Path) -> Option<PathBuf> {
    let dot = dir.ancestors().map(|d| d.join(".git")).find(|g| g.exists())?;
    if dot.is_dir() {
        return Some(dot);
    }
    // a linked worktree: `gitdir: <repo>/.git/worktrees/<name>`
    let text = std::fs::read_to_string(&dot).ok()?;
    let target = Path::new(text.strip_prefix("gitdir:")?.trim());
    let own = dot.parent()?.join(target);
    let common = std::fs::read_to_string(own.join("commondir")).ok()?;
    std::fs::canonicalize(own.join(common.trim())).ok()
}

fn list(git_dir: &Path) -> Result<Vec<Object>> {
    let mut git = Command::new("git");
    git.arg("--git-dir").arg(git_dir).args(["worktree", "list", "--porcelain"]);
    Ok(parse(&run::output(&mut git)?))
}

fn parse(text: &str) -> Vec<Object> {
    let mut found = Vec::new();
    let mut repo = None;
    for block in text.split("\n\n") {
        let field = |key: &str| {
            let of = |l: &str| Some(l.strip_prefix(key)?.trim().to_string());
            block.lines().find_map(of)
        };
        let Some(path) = field("worktree ") else { continue };
        // the main worktree comes first, and names the repo
        let repo = repo.get_or_insert_with(|| base(&path).to_string());
        if field("prunable").is_some() || field("bare").is_some() {
            continue;
        }
        let branch = field("branch ")
            .map(|b| b.trim_start_matches("refs/heads/").to_string());
        let mut w = Object::new();
        w.insert("repo".into(), repo.clone().into());
        w.insert("dir".into(), path.into());
        w.insert("branch".into(), json!(branch));
        w.insert("head".into(), json!(field("HEAD ")));
        w.insert("agent".into(), json!([]));
        w.insert("dirty".into(), Value::Null);
        w.insert("unpushed".into(), Value::Null);
        w.insert("checked".into(), Value::Null);
        found.push(w);
    }
    found
}

fn base(path: &str) -> &str {
    path.rsplit('/').next().unwrap_or(path)
}

/// By directory name, with the parent's in front when two are equal.
fn named(worktrees: Vec<Object>) -> Object {
    let path = |w: &Object| w["dir"].as_str().unwrap_or("").to_string();
    let mut count: HashMap<String, usize> = HashMap::new();
    for w in &worktrees {
        *count.entry(base(&path(w)).into()).or_default() += 1;
    }
    let mut all = Object::new();
    for w in worktrees {
        let path = path(&w);
        let mut name = base(&path).to_string();
        if count[&name] > 1 {
            name = path.rsplit('/').take(2).collect::<Vec<_>>()[1..]
                .iter()
                .map(|parent| format!("{parent}-{name}"))
                .collect();
        }
        while name.is_empty() || all.contains_key(&name) {
            name.push('_');
        }
        all.insert(name, w.into());
    }
    all
}

/// Note under each worktree the agents working in it: the deepest one that
/// holds an agent's directory.
pub fn add_agents(worktrees: &mut Object, agents: &Object, home: &str) {
    for (name, agent) in agents {
        let dir = agent["dir"].as_str().unwrap_or("");
        let dir = PathBuf::from(crate::collect::untilde(dir, home));
        let holds = |w: &&mut Value| {
            dir.starts_with(w["dir"].as_str().unwrap_or("/none"))
        };
        let depth = |w: &&mut Value| w["dir"].as_str().map_or(0, str::len);
        let deepest = worktrees.values_mut().filter(holds).max_by_key(depth);
        if let Some(Value::Array(here)) = deepest.map(|w| &mut w["agent"]) {
            here.push(name.clone().into());
        }
    }
}

/// Look for uncommitted and unpushed work where `wanted`: git reads the whole
/// checkout for it, up to a second in a large one.
pub fn check(worktrees: &mut Object, wanted: impl Fn(&Value) -> bool) {
    let mut todo: Vec<&mut Value> =
        worktrees.values_mut().filter(|w| wanted(w)).collect();
    let size = todo.len().div_ceil(PARALLEL).max(1);
    std::thread::scope(|s| {
        for some in todo.chunks_mut(size) {
            s.spawn(|| some.iter_mut().for_each(|w| check_one(w)));
        }
    });
}

fn check_one(worktree: &mut Value) {
    let path = worktree["dir"].as_str().unwrap_or("").to_string();
    // never take a lock the user's own git may be waiting for
    let git = |args: &[&str]| {
        let mut git = Command::new("git");
        git.args(["--no-optional-locks", "-C", &path]).args(args);
        run::output(&mut git).ok()
    };
    let lines = |text: &String| text.lines().count();
    let dirty = git(&["status", "--porcelain"]);
    let remote = git(&["remote"]).is_some_and(|r| !r.trim().is_empty());
    let count = ["rev-list", "--count", "HEAD", "--not", "--remotes"];
    let unpushed = git(&count).filter(|_| remote);
    worktree["dirty"] = json!(dirty.as_ref().map(lines));
    worktree["unpushed"] =
        json!(unpushed.and_then(|n| n.trim().parse::<u64>().ok()));
    worktree["checked"] = json!(crate::collect::now());
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIST: &str =
        "worktree /h/.rc-main\nHEAD aa\nbranch refs/heads/main\n\
        \nworktree /h/.rc-fars-3822\nHEAD bb\nbranch refs/heads/feat/x/y\n\
        \nworktree /h/gone\nHEAD cc\ndetached\nprunable gitdir file\n\
        \nworktree /h/old\nHEAD dd\ndetached\n";

    #[test]
    fn a_listing_names_the_repo_after_its_main_worktree() {
        let all = named(parse(LIST));
        let names: Vec<_> = all.keys().collect();
        assert_eq!(names, [".rc-main", ".rc-fars-3822", "old"]);
        assert_eq!(all[".rc-fars-3822"]["repo"], ".rc-main");
        assert_eq!(all[".rc-fars-3822"]["branch"], "feat/x/y");
        assert_eq!(all["old"]["branch"], Value::Null);
    }

    #[test]
    fn equal_names_take_their_parents() {
        let w = |path: &str| crate::tmux::object(json!({"dir": path}));
        let all = named(vec![w("/a/x"), w("/b/x"), w("/b/y")]);
        assert_eq!(all.keys().collect::<Vec<_>>(), ["a-x", "b-x", "y"]);
    }

    #[test]
    fn an_agent_is_under_the_deepest_worktree() {
        let mut all = named(vec![
            crate::tmux::object(json!({"dir": "/h/r", "agent": []})),
            crate::tmux::object(json!({"dir": "/h/r/wt/a", "agent": []})),
            crate::tmux::object(json!({"dir": "/h/r2", "agent": []})),
        ]);
        let agents = json!({
            "lab-1": {"dir": "~/r/src"}, "lab-2": {"dir": "~/r/wt/a"},
            "lab-3": {"dir": "/tmp"}, "77": {"dir": null},
        });
        add_agents(&mut all, agents.as_object().unwrap(), "/h");
        assert_eq!(all["r"]["agent"], json!(["lab-1"]));
        assert_eq!(all["a"]["agent"], json!(["lab-2"]));
        assert_eq!(all["r2"]["agent"], json!([]));
    }
}
