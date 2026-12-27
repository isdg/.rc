//! What changed between two looks at the tree, for `/v1/event`.

use crate::tree::{Object, Tree};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// One reader's picture of the part of the tree it asked for.
#[derive(Default)]
pub struct View {
    under: String,
    items: BTreeMap<String, Value>,
    errors: BTreeMap<String, String>,
}

impl View {
    /// `under` is a path; empty for everything.
    pub fn new(under: &str) -> View {
        View { under: under.trim_matches('/').into(), ..View::default() }
    }

    fn covers(&self, path: &str) -> bool {
        let rest = path.strip_prefix(&self.under);
        self.under.is_empty()
            || rest.is_some_and(|r| r.is_empty() || r.starts_with('/'))
    }

    /// Move on to `tree`, telling the difference. A kind that fails keeps its
    /// items: unreadable is not gone.
    pub fn update(&mut self, tree: &Tree) -> Vec<Value> {
        let mut changes = Vec::new();
        let mut items = BTreeMap::new();
        let mut errors = BTreeMap::new();
        for (machine, facts) in tree {
            for (kind, value) in facts {
                let prefix = format!("{machine}/{kind}");
                match value {
                    Ok(value) => {
                        for mut o in crate::tree::objects(machine, kind, value)
                        {
                            let path = o.shift_remove("path");
                            let path = path.unwrap_or_default();
                            let path = path.as_str().unwrap_or_default();
                            if self.covers(path) {
                                items.insert(path.into(), Value::Object(o));
                            }
                        }
                    }
                    Err(e) => {
                        let slash = format!("{prefix}/");
                        let mine = self.items.iter().filter(|(path, _)| {
                            **path == prefix || path.starts_with(&slash)
                        });
                        let mine = mine.map(|(p, v)| (p.clone(), v.clone()));
                        items.extend(mine);
                        if self.covers(&prefix)
                            || self.under.starts_with(&slash)
                        {
                            errors.insert(prefix, e.clone());
                        }
                    }
                }
            }
        }
        for (path, error) in &errors {
            if self.errors.get(path) != Some(error) {
                changes.push(json!({
                    "change": "failed", "path": path, "error": error,
                }));
            }
        }
        for path in self.items.keys().filter(|p| !items.contains_key(*p)) {
            changes.push(json!({"change": "removed", "path": path}));
        }
        for (path, value) in &items {
            let change = match self.items.get(path) {
                None => "added",
                Some(old) if same(old, value) => continue,
                Some(_) => "changed",
            };
            changes.push(json!({
                "change": change, "path": path, "value": value,
            }));
        }
        self.items = items;
        self.errors = errors;
        changes
    }
}

/// `checked` moves at every look at a worktree; alone it is no change.
fn same(old: &Value, new: &Value) -> bool {
    let facts = |v: &Value| -> Object {
        let mut o = v.as_object().cloned().unwrap_or_default();
        if !v["checked"].is_null() {
            o.insert("checked".into(), true.into());
        }
        o
    };
    old == new || facts(old) == facts(new)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tree::Facts;

    fn tree(agents: Result<Value, String>) -> Tree {
        let version = Ok(json!({"rc": "1"}));
        let facts = Facts::from([
            ("agent".into(), agents),
            ("version".into(), version),
            ("patch_listed".into(), Ok(json!(7))),
        ]);
        Tree::from([("m".into(), facts)])
    }

    fn told(changes: &[Value]) -> Vec<String> {
        let text = |c: &Value| {
            let word = |k: &str| c[k].as_str().unwrap_or("").to_string();
            format!("{} {}", word("change"), word("path"))
        };
        changes.iter().map(text).collect()
    }

    #[test]
    fn a_reader_hears_only_what_changed() {
        let mut view = View::new("");
        let one = tree(Ok(json!({"a-1": {"state": "idle"}})));
        assert_eq!(
            told(&view.update(&one)),
            ["added m/agent/a-1", "added m/patch_listed", "added m/version"]
        );
        assert!(view.update(&one).is_empty());
        let two = tree(Ok(json!({
            "a-1": {"state": "running"}, "a-2": {"state": "idle"},
        })));
        let changes = view.update(&two);
        assert_eq!(
            told(&changes),
            ["changed m/agent/a-1", "added m/agent/a-2"]
        );
        assert_eq!(changes[0]["value"]["state"], "running");
        assert_eq!(
            told(&view.update(&tree(Ok(json!({}))))),
            ["removed m/agent/a-1", "removed m/agent/a-2"]
        );
    }

    #[test]
    fn a_reader_hears_only_what_it_asked_for() {
        let agents = tree(Ok(json!({"a-1": {}, "a-12": {}})));
        for (under, count) in
            [("m/agent/a-1", 1), ("/m/agent/", 2), ("m", 4), ("n", 0)]
        {
            assert_eq!(
                View::new(under).update(&agents).len(),
                count,
                "{under}"
            );
        }
    }

    #[test]
    fn a_failure_is_told_once_and_removes_nothing() {
        let good = tree(Ok(json!({"a-1": {}})));
        for under in ["m/agent", "m/agent/a-1"] {
            let mut view = View::new(under);
            view.update(&good);
            let bad = tree(Err("no tmux".into()));
            let changes = view.update(&bad);
            assert_eq!(told(&changes), ["failed m/agent"], "{under}");
            assert!(view.update(&bad).is_empty());
            assert!(view.update(&good).is_empty());
        }
    }

    #[test]
    fn looking_again_is_no_change() {
        let at = |checked: Value, dirty: u64| {
            let w = json!({"w": {"dirty": dirty, "checked": checked}});
            Tree::from([(
                "m".into(),
                Facts::from([("worktree".into(), Ok(w))]),
            )])
        };
        let mut view = View::new("");
        view.update(&at(Value::Null, 0));
        assert_eq!(view.update(&at(json!(5), 0)).len(), 1, "first look");
        assert!(view.update(&at(json!(65), 0)).is_empty());
        assert_eq!(view.update(&at(json!(65), 1)).len(), 1);
    }
}
