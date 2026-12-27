//! rcctl against throwaway tmux servers, repos and stub programs, in a home
//! of its own: never the user's.

mod common;

use common::Home;
use serde_json::Value;

fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).into_owned()
}

#[test]
fn servers_and_sessions_are_the_live_ones() {
    let home = Home::local("live");
    home.tmux("a", &["new-session", "-d", "-s", "rc/main"]);
    home.tmux("b", &["new-session", "-d", "-s", "работа"]);
    home.tmux("b", &["new-session", "-d", "-s", "two"]);
    let servers = home.json(&["ls", "server"]);
    let paths: Vec<_> =
        servers.as_array().unwrap().iter().map(|s| &s["path"]).collect();
    assert_eq!(paths, ["box/server/a", "box/server/b"]);
    assert_eq!(servers[1]["session_count"], 2);
    let sessions = home.json(&["ls", "session"]);
    let names: Vec<_> =
        sessions.as_array().unwrap().iter().map(|s| &s["name"]).collect();
    assert_eq!(names, ["rc/main", "two", "работа"], "UTF-8 without a locale");
    assert_eq!(
        text(&home.rcctl(&["cat", "session/a-0/name"]).stdout),
        "rc/main\n"
    );

    home.tmux("a", &["kill-server"]);
    assert_eq!(home.json(&["ls", "server"]).as_array().unwrap().len(), 1);
    let status = home.rcctl(&["status"]);
    assert_eq!(text(&status.stdout), "tm\tb:2\n");
}

#[test]
fn each_level_shows_the_way_to_the_next() {
    let home = Home::local("levels");
    home.tmux("a", &["new-session", "-d", "-s", "rc/main"]);
    let shown = |args: &[&str]| text(&home.rcctl(args).stdout);
    let top = shown(&["ls"]);
    assert!(top.starts_with("box   "), "{top}");
    for kind in rcd::tree::KINDS {
        assert!(top.contains(&format!("\n  {kind} ")), "{kind}: {top}");
    }
    assert!(top.contains("server           1  a\n"), "{top}");
    assert_eq!(shown(&["ls", "box"]), top);
    assert!(shown(&["ls", "machine"]).starts_with("MACHINE"));

    let names = |path: &str| -> Vec<String> {
        let lines = shown(&["paths", path]);
        let name = |l: &str| l.split('\t').next().unwrap().to_string();
        lines.lines().map(name).collect()
    };
    assert!(names("").contains(&"box/".to_string()));
    assert!(names("box/").contains(&"session/".to_string()));
    assert_eq!(names("session/"), ["a-0/"]);
    assert!(names("session/a-0/").contains(&"client".to_string()));
    assert_eq!(names("version/"), ["rc", "origin", "rcd"]);
    assert!(names("session/a-0/name/").is_empty());
    assert!(names("patch_listed/").is_empty());

    // a name is no failure
    let odd = home.repo("error").display().to_string();
    home.tmux("a", &["new-window", "-d", "-c", &odd]);
    let top = home.rcctl(&["ls"]);
    assert!(top.status.success(), "{}", text(&top.stdout));
}

#[test]
fn nothing_running_is_empty_not_an_error() {
    let home = Home::local("none");
    for kind in ["server", "session", "agent", "worktree", "patch", "job"] {
        assert_eq!(home.json(&["ls", kind]), Value::Array(vec![]), "{kind}");
    }
    let status = home.rcctl(&["status", "long"]);
    assert!(status.status.success());
    assert_eq!(text(&status.stdout), "");
}

#[test]
fn a_failed_scan_is_an_error_not_an_empty_list() {
    let home = Home::local("fail");
    home.tmux("a", &["new-session", "-d"]);
    home.stub("orchbus", "echo 'tmux list-panes failed' >&2; exit 1");
    let out = home.rcctl(&["ls", "agent"]);
    assert!(!out.status.success());
    let shown = text(&out.stdout);
    assert!(
        shown.ends_with("a      orchbus: tmux list-panes failed\n"),
        "{shown}"
    );
    let status = text(&home.rcctl(&["status"]).stdout);
    assert_eq!(status, "tm\ta:1\nag\ta: orchbus: tmux list-panes failed\n");
    let all = home.json(&["cat", "box"]);
    assert!(all["agent"]["a"]["error"].is_string());
    assert_eq!(all["server"]["a"]["session_count"], 1, "the rest is told");
}

#[test]
fn whatever_fails_leaves_a_trace_and_the_rest() {
    let home = Home::local("trace");
    let repo = home.repo("repo").display().to_string();
    home.tmux("a", &["new-session", "-d", "-c", &repo]);
    let worktree = |home: &Home| {
        let out = home.rcctl(&["ls", "worktree", "-o", "json"]);
        let all: Value = serde_json::from_slice(&out.stdout).unwrap();
        (out.status.success(), all[0].clone())
    };
    assert_eq!(worktree(&home).1["agent"], Value::Array(vec![]));

    home.stub("orchbus", "echo boom >&2; exit 1");
    let (_, w) = worktree(&home);
    assert_eq!(w["agent"], Value::Array(vec![]), "a's agents are an error");
    home.stub("claude", "echo no login >&2; exit 1");
    let agents = home.rcctl(&["ls", "agent"]);
    let shown = text(&agents.stdout);
    assert!(shown.contains("background  claude: no login"), "{shown}");
    assert!(!agents.status.success());

    home.stub("git", "echo licence >&2; exit 69");
    let (whole, w) = worktree(&home);
    assert_eq!((whole, &w["error"]), (false, &"git: licence".into()));
    assert_eq!(w["path"], "box/worktree/repo");

    home.stub("tmux", "echo 'server exited unexpectedly' >&2; exit 1");
    for kind in ["server", "session", "worktree"] {
        let out = home.rcctl(&["ls", kind]);
        let shown = text(&out.stdout);
        assert!(shown.contains("tmux: server exited"), "{kind}: {shown}");
        assert!(!out.status.success(), "{kind}");
    }
    let status = text(&home.rcctl(&["status"]).stdout);
    assert!(status.starts_with("tm\ta: tmux: server exited"), "{status}");
}

#[test]
fn worktrees_tell_what_would_be_lost() {
    let home = Home::local("work");
    let origin = home.repo("origin");
    let clone = |name: &str| {
        let from = origin.display().to_string();
        home.git(&home.dir, &["clone", "-q", &from, name]);
        home.dir.join(name)
    };
    let (dirty, ahead) = (clone("dirty"), clone("ahead"));
    std::fs::write(dirty.join("new"), "x").unwrap();
    home.git(&ahead, &["commit", "-q", "--allow-empty", "-m", "two"]);
    let linked = home.dir.join("linked").display().to_string();
    home.git(&ahead, &["worktree", "add", "-q", "-b", "feat/x", &linked]);
    let alone = home.repo("alone");
    let vault = home.repo("notes");
    home.tmux("a", &["new-session", "-d"]);
    for dir in [&dirty, &ahead, &alone, &vault] {
        let dir = dir.display().to_string();
        home.tmux("a", &["new-window", "-d", "-c", &dir]);
    }

    let found = home.json(&["ls", "worktree", "--fresh"]);
    let found = found.as_array().unwrap();
    let get = |name: &str, fact: &str| {
        let path = format!("box/worktree/{name}");
        let w = found.iter().find(|w| w["path"] == path.as_str());
        w.unwrap_or_else(|| panic!("no {name}"))[fact].clone()
    };
    assert_eq!(
        (get("dirty", "dirty"), get("dirty", "unpushed")),
        (1.into(), 0.into())
    );
    assert_eq!(
        (get("ahead", "dirty"), get("ahead", "unpushed")),
        (0.into(), 1.into())
    );
    assert_eq!(get("linked", "repo"), "ahead");
    assert_eq!(get("linked", "branch"), "feat/x");
    assert_eq!(get("alone", "unpushed"), Value::Null, "no remote");
    assert!(
        !found.iter().any(|w| w["path"] == "box/worktree/notes"),
        "the vault is private"
    );

    let unasked = home.json(&["cat", "worktree/dirty"]);
    assert_eq!(unasked["checked"], Value::Null, "no agent there");
}

#[test]
fn the_vault_is_private_however_it_is_reached() {
    let home = Home::local("vault");
    let vault = home.repo("notes");
    let link = home.dir.join("link");
    std::os::unix::fs::symlink(&vault, &link).unwrap();
    home.tmux("a", &["new-session", "-d"]);
    home.stub(
        "orchbus",
        "echo '[{\"pane\":\"%0\",\"state\":\"idle\",\"agent\":\"CC\",\"dir\":\"~/link\"}]'",
    );
    for (set, plc) in [
        (None, "echo \"$HOME/notes\""),
        (Some("~/notes"), "exit 1"),
        (Some("notes"), "echo '~/notes'"),
        (Some(""), "echo \"$HOME/link\""),
    ] {
        home.stub("plc", plc);
        let mut rcctl = home.command(env!("CARGO_BIN_EXE_rcctl"));
        rcctl.args(["ls", "worktree", "--fresh"]);
        if let Some(dir) = set {
            rcctl.env("PALACE_DIR", dir);
        }
        assert_eq!(text(&rcctl.output().unwrap().stdout), "", "{set:?}");
    }
}

/// tmux reports no directory for a dead pane, nor for `top` on macOS.
#[test]
fn a_pane_without_a_directory_leads_nowhere() {
    let home = Home::local("nodir");
    let vault = home.repo("notes");
    let draft = home.dir.join("draft").display().to_string();
    home.git(&vault, &["worktree", "add", "-q", "-b", "secret", &draft]);
    let calls = home.dir.join("git-calls");
    home.stub(
        "tmux",
        "case \"$*\" in *list-panes*) printf 'pane\\t%%1\\t0\\t\\t\\n';; esac",
    );
    let real = String::from_utf8(
        home.command("sh")
            .args(["-c", "command -v git"])
            .output()
            .unwrap()
            .stdout,
    );
    let real = real.unwrap();
    let log =
        format!("echo x >> {}\nexec {} \"$@\"", calls.display(), real.trim());
    home.stub("git", &log);
    let dir =
        home.dir.join(format!("tmux-{}", rustix::process::getuid().as_raw()));
    std::fs::create_dir_all(&dir).unwrap();
    let _socket =
        std::os::unix::net::UnixListener::bind(dir.join("a")).unwrap();
    let mut rcctl = home.command(env!("CARGO_BIN_EXE_rcctl"));
    let out = rcctl.current_dir(&vault).args(["ls", "worktree"]).output();
    let out = out.unwrap();
    assert_eq!((text(&out.stdout), text(&out.stderr)), ("".into(), "".into()));
    assert!(!calls.exists(), "git ran");
}
