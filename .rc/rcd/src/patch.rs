//! Open pull requests, from the list the `pr` picker saves. Never fetched
//! here: it is as fresh as your last look, and `patch_listed` says when.

use crate::tree::Object;
use serde_json::json;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

/// `pr`'s marks, worst first, and the states they stand for.
pub const STATES: [(&str, &str); 7] = [
    ("[!]", "conflict"),
    ("[x]", "failing"),
    ("[c]", "changes"),
    ("[d]", "draft"),
    ("[~]", "checking"),
    ("[?]", "unknown"),
    ("[✓]", "ready"),
];

pub fn list_path(home: &str) -> PathBuf {
    let cache = std::env::var_os("XDG_CACHE_HOME").filter(|d| !d.is_empty());
    let cache =
        cache.map_or_else(|| Path::new(home).join(".cache"), From::from);
    cache.join("zsh/pr")
}

/// When the list was saved, or `None` if it never was.
pub fn listed(list: &Path) -> Option<u64> {
    let saved = std::fs::metadata(list).ok()?.modified().ok()?;
    Some(saved.duration_since(UNIX_EPOCH).ok()?.as_secs())
}

/// Patches by `<owner>-<repo>-<number>`, in the list's order.
pub fn read(list: &Path) -> Result<Object, String> {
    let text = match std::fs::read_to_string(list) {
        Err(e) if e.kind() != ErrorKind::NotFound => {
            return Err(format!("{}: {e}", list.display()))
        }
        read => read.unwrap_or_default(),
    };
    parse(&text).ok_or_else(|| {
        "the saved list is from an older `pr`: run it once".into()
    })
}

/// `repo<TAB>number<TAB>title<TAB>branch<TAB>mark`; an older list had only
/// the repo and the mark.
fn parse(text: &str) -> Option<Object> {
    let mut patches = Object::new();
    for line in text.lines().filter(|l| !l.is_empty()) {
        let f: Vec<&str> = line.split('\t').collect();
        let &[repo, number, title, branch, mark] = f.as_slice() else {
            return None;
        };
        let state = STATES.iter().find(|(m, _)| *m == mark);
        let patch = json!({
            "repo": repo,
            "number": number.parse::<u64>().ok(),
            "title": title,
            "branch": branch,
            "state": state.map(|(_, state)| state),
        });
        let mut key = name(repo, number);
        // `.rc` and `rc` read the same
        while patches.contains_key(&key) {
            key.push('_');
        }
        patches.insert(key, patch);
    }
    Some(patches)
}

fn name(repo: &str, number: &str) -> String {
    let words = repo.split(|c: char| !c.is_ascii_alphanumeric());
    let words: Vec<&str> = words.filter(|w| !w.is_empty()).collect();
    format!("{}-{number}", words.join("-").to_lowercase())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn patches_are_named_by_repo_and_number() {
        let text = "isdg/.rc\t3\tA title\tfeat/x\t[!]\n\
            isdg/rc\t3\tB\tfix/y\t[✓]\n";
        let got = parse(text).unwrap();
        assert_eq!(got["isdg-rc-3"]["state"], "conflict");
        assert_eq!(got["isdg-rc-3"]["branch"], "feat/x");
        assert_eq!(got["isdg-rc-3_"]["repo"], "isdg/rc");
        assert_eq!(parse("").unwrap().len(), 0);
    }

    #[test]
    fn an_older_list_is_refused_not_misread() {
        assert!(parse("isdg/.rc\t[!]\n").is_none());
    }
}
