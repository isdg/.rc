//! The machine itself, and which .rc it runs.

use crate::run;
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::process::Command;

/// This machine's name in the tree: its hostname, `$RCD_HOST` in tests.
pub fn host() -> String {
    let set = std::env::var("RCD_HOST").ok().filter(|h| !h.is_empty());
    set.unwrap_or_else(|| {
        let name = rustix::system::uname();
        let name = name.nodename().to_string_lossy();
        name.split('.').next().unwrap_or("localhost").into()
    })
}

pub fn read() -> Value {
    let uname = rustix::system::uname();
    let os = [uname.sysname(), uname.release()].map(|s| s.to_string_lossy());
    json!({
        "os": os.join(" "),
        "user": std::env::var("USER").ok(),
        "boot": boot(),
        "online": true,
        "seen": null,
    })
}

fn boot() -> Option<u64> {
    if let Ok(stat) = std::fs::read_to_string("/proc/stat") {
        let boot = stat.lines().find_map(|l| l.strip_prefix("btime "));
        return boot?.trim().parse().ok();
    }
    let mut sysctl = Command::new("sysctl");
    parse_boottime(&run::output(sysctl.args(["-n", "kern.boottime"])).ok()?)
}

/// `{ sec = 1797840000, usec = 0 } Mon Dec 21 09:10:00 2026`
fn parse_boottime(text: &str) -> Option<u64> {
    text.split("sec = ").nth(1)?.split(',').next()?.trim().parse().ok()
}

/// The checkout's version, and origin/main's as of the last fetch, as
/// `rcversion` reads them.
pub fn version(home: &str) -> Value {
    let set = std::env::var_os("ISGRC").filter(|d| !d.is_empty());
    let rc = set.map_or_else(|| Path::new(home).join(".rc"), PathBuf::from);
    let here = std::fs::read_to_string(rc.join("VERSION")).ok();
    let mut git = Command::new("git");
    git.arg("-C").arg(&rc).args(["show", "origin/main:VERSION"]);
    let there = run::output(&mut git).ok();
    let line = |text: Option<String>| text.map(|t| t.trim().to_string());
    json!({ "rc": line(here), "origin": line(there), "rcd": null })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn boottime_is_its_seconds() {
        let text = "{ sec = 1797840600, usec = 12 } Mon Dec 21 09:10:00 2026";
        assert_eq!(parse_boottime(text), Some(1_797_840_600));
        assert_eq!(parse_boottime("odd"), None);
    }
}
