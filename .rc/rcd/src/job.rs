//! Background jobs: your launchd agents, or your systemd user units.

use crate::run;
use crate::tree::Object;
use anyhow::Result;
use chrono::DateTime;
use serde_json::{json, Value};
use std::path::Path;
use std::process::Command;

/// Names of the files in `dir` ending in one of `ends`, sorted.
fn files(dir: &Path, ends: &[&str]) -> Vec<String> {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return Vec::new();
    };
    let names = entries.flatten().map(|e| e.file_name());
    let mut names: Vec<String> = names
        .map(|n| n.to_string_lossy().into_owned())
        .filter(|n| ends.iter().any(|end| n.ends_with(end)))
        .collect();
    names.sort();
    names
}

pub fn read(home: &str) -> Result<Object> {
    let home = Path::new(home);
    if cfg!(target_os = "macos") {
        launchd(home)
    } else {
        systemd(home)
    }
}

fn launchd(home: &Path) -> Result<Object> {
    let uid = rustix::process::getuid().as_raw();
    let mut jobs = Object::new();
    for file in files(&home.join("Library/LaunchAgents"), &[".plist"]) {
        let label = file.trim_end_matches(".plist");
        let mut cmd = Command::new("launchctl");
        cmd.arg("print").arg(format!("gui/{uid}/{label}"));
        let text = match run::output(&mut cmd) {
            Ok(text) => text,
            Err(e) if run::missing(&e) => return Err(e),
            Err(e) if unknown(&e) => String::new(),
            Err(e) => {
                jobs.insert(label.into(), crate::tmux::failed(&e));
                continue;
            }
        };
        let name = label.trim_start_matches("com.local.");
        let log = home.join(format!("Library/Logs/rc/{name}.log"));
        let log = std::fs::read(log).unwrap_or_default();
        let log = String::from_utf8_lossy(&log);
        jobs.insert(label.into(), parse_launchd(&text, &log));
    }
    Ok(jobs)
}

/// launchd doesn't know the job: it isn't loaded.
fn unknown(error: &anyhow::Error) -> bool {
    let failure = error.downcast_ref::<run::Failure>();
    failure.is_some_and(|f| f.code == Some(113))
}

/// `launchctl print` promises no format, so what doesn't parse is null. It
/// has no times: those are in the log darwin/launchd/run.sh keeps.
fn parse_launchd(text: &str, log: &str) -> Value {
    let field = |key: &str| {
        text.lines().find_map(|l| {
            l.strip_prefix('\t')?.strip_prefix(key)?.strip_prefix(" = ")
        })
    };
    let number = |key: &str| {
        let digits = |c: char| !c.is_ascii_digit() && c != '-';
        field(key)?.split(digits).next()?.parse::<i64>().ok()
    };
    let last = |word: &str| {
        let of = |l: &str| {
            let (time, rest) = l.strip_prefix("== ")?.split_once(' ')?;
            let time = DateTime::parse_from_str(time, "%Y-%m-%dT%H:%M:%S%z");
            rest.starts_with(word).then_some(time.ok()?.timestamp())
        };
        log.lines().rev().find_map(of)
    };
    let state =
        if text.is_empty() { Some("not loaded") } else { field("state") };
    json!({
        "state": state,
        "pid": number("pid"),
        "runs": number("runs"),
        "last_exit": number("last exit code"),
        "interval": number("run interval"),
        "last_start": last("start:"),
        "last_end": last("exit "),
    })
}

const SHOWN: &str = "--property=Id,ActiveState,SubState,MainPID,NRestarts,\
    ExecMainStatus,ExecMainStartTimestamp,ExecMainExitTimestamp";

fn systemd(home: &Path) -> Result<Object> {
    let dir = home.join(".config/systemd/user");
    let units = files(&dir, &[".service", ".timer"]);
    if units.is_empty() {
        return Ok(Object::new());
    }
    let mut cmd = Command::new("systemctl");
    cmd.args(["--user", "show", "--timestamp=unix", SHOWN]).args(units);
    Ok(parse_systemd(&run::output(&mut cmd)?))
}

fn parse_systemd(text: &str) -> Object {
    let mut jobs = Object::new();
    for block in text.split("\n\n") {
        let text = |key: &str| {
            let fields = block.lines().filter_map(|l| l.split_once('='));
            let found = fields.into_iter().find(|(k, _)| *k == key);
            found.map(|(_, v)| v).filter(|v| !v.is_empty())
        };
        let number =
            |key: &str| text(key)?.trim_start_matches('@').parse::<i64>().ok();
        let Some(id) = text("Id") else { continue };
        let started = number("ExecMainStartTimestamp").filter(|t| *t > 0);
        let state = match (text("ActiveState"), text("SubState")) {
            (Some(active), Some(sub)) => Some(format!("{active} ({sub})")),
            _ => None,
        };
        let job = json!({
            "state": state,
            "pid": number("MainPID").filter(|pid| *pid > 0),
            "runs": null,
            "last_exit": started.and_then(|_| number("ExecMainStatus")),
            "interval": null,
            "last_start": started,
            "last_end": number("ExecMainExitTimestamp").filter(|t| *t > 0),
        });
        jobs.insert(id.into(), job);
    }
    jobs
}

#[cfg(test)]
mod tests {
    use super::*;

    const PRINT: &str =
        "gui/501/com.local.hr-sync = {\n\tstate = not running\n\
        \tprogram = /bin/sh\n\truns = 12\n\tlast exit code = 78: EX_CONFIG\n\
        \trun interval = 43200 seconds\n\tspawn = {\n\t\tstate = 9\n\t}\n}\n";

    #[test]
    fn a_launchd_job_takes_its_times_from_the_log() {
        let log = "== 2026-12-26T21:18:21+0100 start: hr sync\nnoise\n\
            == 2026-12-26T21:18:59+0100 exit 0 after 38s\n";
        let job = parse_launchd(PRINT, log);
        assert_eq!(job["state"], "not running");
        assert_eq!(job["pid"], Value::Null);
        assert_eq!(job["runs"], 12);
        assert_eq!(job["last_exit"], 78);
        assert_eq!(job["interval"], 43200);
        assert_eq!(job["last_start"], 1_798_316_301);
        assert_eq!(job["last_end"], 1_798_316_339);
    }

    #[test]
    fn what_launchd_words_differently_is_unknown() {
        let text = "\tstate = running\n\tpid = 812\n\
            \tlast exit code = (never exited)\n\truns: many\n";
        let job = parse_launchd(text, "== yesterday start: x\n");
        assert_eq!(job["pid"], 812);
        for unknown in ["last_exit", "runs", "last_start", "last_end"] {
            assert_eq!(job[unknown], Value::Null, "{unknown}");
        }
        assert_eq!(parse_launchd("", "")["state"], "not loaded");
    }

    #[test]
    fn a_systemd_unit_that_never_ran_has_no_exit() {
        let text = "Id=rcd.service\nActiveState=active\nSubState=running\n\
            MainPID=9\nExecMainStatus=0\nExecMainStartTimestamp=@1798316301\n\
            ExecMainExitTimestamp=\n\nId=x.timer\nActiveState=inactive\n\
            SubState=dead\nMainPID=0\nExecMainStatus=0\n";
        let jobs = parse_systemd(text);
        assert_eq!(jobs["rcd.service"]["state"], "active (running)");
        assert_eq!(jobs["rcd.service"]["pid"], 9);
        assert_eq!(jobs["rcd.service"]["last_start"], 1_798_316_301);
        assert_eq!(jobs["rcd.service"]["last_end"], Value::Null);
        assert_eq!(jobs["x.timer"]["last_exit"], Value::Null);
        assert_eq!(jobs["x.timer"]["pid"], Value::Null);
    }
}
