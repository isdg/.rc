//! rcctl against throwaway tmux servers, repos and stub programs, in a home
//! of its own: never the user's.

use serde_json::Value;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};

struct Home {
    dir: PathBuf,
}

impl Home {
    /// Under /tmp: a socket's path may not be longer than about 100 bytes.
    fn new(name: &str) -> Home {
        let dir = format!("/tmp/rcd-{name}-{}", std::process::id());
        let home = Home { dir: PathBuf::from(dir) };
        std::fs::create_dir_all(home.dir.join("bin")).unwrap();
        home.stub("orchbus", "echo '[]'");
        home.stub("claude", "echo '[]'");
        home.stub("plc", "echo \"$HOME/notes\"");
        home
    }

    fn stub(&self, name: &str, script: &str) {
        let path = self.dir.join("bin").join(name);
        std::fs::write(&path, format!("#!/bin/sh\n{script}\n")).unwrap();
        let mode = std::fs::Permissions::from_mode(0o755);
        std::fs::set_permissions(&path, mode).unwrap();
    }

    fn command(&self, program: &str) -> Command {
        let path = std::env::var("PATH").unwrap();
        let mut c = Command::new(program);
        c.env("HOME", &self.dir)
            .env("PATH", format!("{}/bin:{path}", self.dir.display()))
            .env("TMUX_TMPDIR", &self.dir)
            .env("RCD_HOST", "box")
            .env("GIT_CONFIG_GLOBAL", "/dev/null")
            .current_dir(&self.dir);
        for unset in
            ["TMUX", "TMUX_PANE", "XDG_CACHE_HOME", "PALACE_DIR", "ISGRC"]
        {
            c.env_remove(unset);
        }
        c
    }

    fn rcctl(&self, args: &[&str]) -> Output {
        self.command(env!("CARGO_BIN_EXE_rcctl")).args(args).output().unwrap()
    }

    fn json(&self, args: &[&str]) -> Value {
        let out = self.rcctl(&[args, &["-o", "json"]].concat());
        let err = String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "{args:?}: {err}");
        serde_json::from_slice(&out.stdout).unwrap()
    }

    fn tmux(&self, server: &str, args: &[&str]) {
        let mut c = self.command("tmux");
        c.args(["-L", server, "-f", "/dev/null"]).args(args);
        assert!(c.status().unwrap().success(), "tmux {args:?}");
    }

    fn git(&self, dir: &Path, args: &[&str]) {
        let mut c = self.command("git");
        c.current_dir(dir).args(["-c", "user.name=t", "-c", "user.email=t@t"]);
        let out = c.args(args).output().unwrap();
        let err = String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "git {args:?}: {err}");
    }

    fn repo(&self, name: &str) -> PathBuf {
        let dir = self.dir.join(name);
        std::fs::create_dir_all(&dir).unwrap();
        self.git(&dir, &["init", "-q", "-b", "main"]);
        self.git(&dir, &["commit", "-q", "--allow-empty", "-m", "one"]);
        dir
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        for server in ["a", "b"] {
            let mut c = self.command("tmux");
            let _ = c.args(["-L", server, "kill-server"]).output();
        }
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).into_owned()
}

#[test]
fn servers_and_sessions_are_the_live_ones() {
    let home = Home::new("live");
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
fn nothing_running_is_empty_not_an_error() {
    let home = Home::new("none");
    for kind in ["server", "session", "agent", "worktree", "patch", "job"] {
        assert_eq!(home.json(&["ls", kind]), Value::Array(vec![]), "{kind}");
    }
    let status = home.rcctl(&["status", "long"]);
    assert!(status.status.success());
    assert_eq!(text(&status.stdout), "");
}

#[test]
fn a_failed_scan_is_an_error_not_an_empty_list() {
    let home = Home::new("fail");
    home.tmux("a", &["new-session", "-d"]);
    home.stub("orchbus", "echo 'tmux list-panes failed' >&2; exit 1");
    let out = home.rcctl(&["ls", "agent"]);
    assert!(!out.status.success());
    assert_eq!(
        text(&out.stderr),
        "rcctl: box/agent: orchbus: tmux list-panes failed\n"
    );
    let status = text(&home.rcctl(&["status"]).stdout);
    assert_eq!(status, "tm\ta:1\nag\torchbus: tmux list-panes failed\n");
    let all = home.json(&["cat", "box"]);
    assert!(all["agent"]["error"].is_string());
    assert_eq!(all["server"]["a"]["session_count"], 1, "the rest is told");
}

#[test]
fn worktrees_tell_what_would_be_lost() {
    let home = Home::new("work");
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

/// tmux reports no directory for a dead pane, nor for `top` on macOS.
#[test]
fn a_pane_without_a_directory_leads_nowhere() {
    let home = Home::new("nodir");
    let vault = home.repo("notes");
    let draft = home.dir.join("draft").display().to_string();
    home.git(&vault, &["worktree", "add", "-q", "-b", "secret", &draft]);
    let calls = home.dir.join("git-calls");
    home.stub(
        "tmux",
        "case \"$*\" in *list-panes*) printf 'server\\t1\\t1\\t3\\npane\\t%%1\\t\\t\\n';; esac",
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
