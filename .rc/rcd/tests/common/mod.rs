//! A throwaway home with stub programs and tmux servers of its own.

// each test file uses its part
#![allow(dead_code)]

use serde_json::Value;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};

pub struct Home {
    pub dir: PathBuf,
}

impl Home {
    /// A home where rcctl does without a daemon.
    pub fn local(name: &str) -> Home {
        let home = Home::new(name);
        std::fs::create_dir_all(home.dir.join(".config/isg")).unwrap();
        std::fs::write(home.dir.join(".config/isg/rcd"), "local\n").unwrap();
        home
    }

    /// Under /tmp: a socket's path may not be longer than about 100 bytes.
    pub fn new(name: &str) -> Home {
        let dir = format!("/tmp/rcd-{name}-{}", std::process::id());
        let home = Home { dir: PathBuf::from(dir) };
        std::fs::create_dir_all(home.dir.join("bin")).unwrap();
        home.stub("orchbus", "echo '[]'");
        home.stub("claude", "echo '[]'");
        home.stub("plc", "echo \"$HOME/notes\"");
        // the notifiers of both systems: never the user's screen
        for name in ["osascript", "notify-send"] {
            home.stub(name, "echo \"$@\" >> \"$HOME/told\"");
        }
        home
    }

    pub fn stub(&self, name: &str, script: &str) {
        let path = self.dir.join("bin").join(name);
        std::fs::write(&path, format!("#!/bin/sh\n{script}\n")).unwrap();
        let mode = std::fs::Permissions::from_mode(0o755);
        std::fs::set_permissions(&path, mode).unwrap();
    }

    pub fn command(&self, program: &str) -> Command {
        let path = std::env::var("PATH").unwrap();
        let mut c = Command::new(program);
        c.env("HOME", &self.dir)
            .env("PATH", format!("{}/bin:{path}", self.dir.display()))
            .env("TMUX_TMPDIR", &self.dir)
            .env("RCD_HOST", "box")
            .env("RCD_SCAN_MS", "500")
            .env("GIT_CONFIG_GLOBAL", "/dev/null")
            .current_dir(&self.dir);
        for unset in [
            "TMUX",
            "TMUX_PANE",
            "XDG_CACHE_HOME",
            "XDG_CONFIG_HOME",
            "PALACE_DIR",
            "ISGRC",
        ] {
            c.env_remove(unset);
        }
        c
    }

    pub fn rcctl(&self, args: &[&str]) -> Output {
        self.command(env!("CARGO_BIN_EXE_rcctl")).args(args).output().unwrap()
    }

    pub fn json(&self, args: &[&str]) -> Value {
        let out = self.rcctl(&[args, &["-o", "json"]].concat());
        let err = String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "{args:?}: {err}");
        serde_json::from_slice(&out.stdout).unwrap()
    }

    pub fn tmux(&self, server: &str, args: &[&str]) {
        let mut c = self.command("tmux");
        c.args(["-L", server, "-f", "/dev/null"]).args(args);
        assert!(c.status().unwrap().success(), "tmux {args:?}");
    }

    pub fn git(&self, dir: &Path, args: &[&str]) {
        let mut c = self.command("git");
        c.current_dir(dir).args(["-c", "user.name=t", "-c", "user.email=t@t"]);
        let out = c.args(args).output().unwrap();
        let err = String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "git {args:?}: {err}");
    }

    pub fn repo(&self, name: &str) -> PathBuf {
        let dir = self.dir.join(name);
        std::fs::create_dir_all(&dir).unwrap();
        self.git(&dir, &["init", "-q", "-b", "main"]);
        self.git(&dir, &["commit", "-q", "--allow-empty", "-m", "one"]);
        dir
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        // a test's stub would leave the real servers running
        let _ = std::fs::remove_file(self.dir.join("bin/tmux"));
        for server in ["a", "b"] {
            let mut c = self.command("tmux");
            let _ = c.args(["-L", server, "kill-server"]).output();
        }
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}
