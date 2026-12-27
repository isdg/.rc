//! The tree and its paths: `[machine/]kind[/name[/fact]]`.

use serde_json::{Map, Value};
use std::collections::BTreeMap;

pub type Object = Map<String, Value>;

/// What a machine tells about each kind, or why it can't.
pub type Facts = BTreeMap<String, std::result::Result<Value, String>>;

/// Every machine's facts, by hostname.
pub type Tree = BTreeMap<String, Facts>;

pub const KINDS: [&str; 9] = [
    "version",
    "machine",
    "server",
    "session",
    "agent",
    "worktree",
    "patch",
    "patch_listed",
    "job",
];

/// Kinds that are one object, not a directory of them.
const SINGLE: [&str; 2] = ["version", "machine"];

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Path {
    pub machine: Option<String>,
    pub kind: Option<String>,
    pub name: Option<String>,
    pub fact: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Error {
    /// Nothing is at the path.
    Missing(String),
    /// Its source could not be read.
    Failed(String),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        let (Error::Missing(text) | Error::Failed(text)) = self;
        f.write_str(text)
    }
}

impl std::error::Error for Error {}

type Result<T, E = Error> = std::result::Result<T, E>;

fn missing<T>(text: String) -> Result<T> {
    Err(Error::Missing(text))
}

/// What a path leads to.
#[derive(Debug, PartialEq)]
pub enum Node {
    /// Objects, each with its `path`.
    Many(Vec<Object>),
    One(Object),
    Fact(Value),
}

impl Path {
    /// A first part that is a kind means no machine was named.
    pub fn parse(text: &str) -> Result<Path> {
        let mut parts =
            text.split('/').filter(|p| !p.is_empty()).map(String::from);
        let Some(first) = parts.next() else {
            return Ok(Path::default());
        };
        let (machine, kind) = if KINDS.contains(&first.as_str()) {
            (None, Some(first))
        } else {
            (Some(first), parts.next())
        };
        let single = kind.as_deref().is_some_and(|k| SINGLE.contains(&k));
        let name = if single { None } else { parts.next() };
        let path = Path { machine, kind, name, fact: parts.next() };
        if parts.next().is_some() {
            return missing(format!("{text}: too deep, a fact holds nothing"));
        }
        Ok(path)
    }

    /// Does it name one thing, which without a machine means this one's?
    fn is_item(&self) -> bool {
        self.name.is_some() || self.fact.is_some()
    }

    /// The path of an item with its machine named, `own` where it wasn't.
    pub fn on(mut self, own: &str) -> Path {
        if self.is_item() {
            self.machine.get_or_insert_with(|| own.into());
        }
        self
    }

    /// Is `full`, the path of an item or a kind, at or below this one? One
    /// without a machine covers all of them.
    pub fn covers(&self, full: &str) -> bool {
        let parts = [&self.machine, &self.kind, &self.name];
        let full = full.splitn(3, '/').map(Some).chain([None; 3]);
        let same = |(part, full): (&Option<String>, Option<&str>)| {
            part.as_deref().is_none_or(|part| full == Some(part))
        };
        parts.into_iter().zip(full).all(same)
    }

    /// Is there anything it could lead to? An item may still come.
    pub fn check(&self, tree: &Tree) -> Result<()> {
        let Some(machine) = self.machine.as_deref() else { return Ok(()) };
        let facts = facts(tree, machine)?;
        match &self.kind {
            Some(kind) if !facts.contains_key(kind) => {
                missing(format!("{machine}/{kind}: no such kind"))
            }
            _ => Ok(()),
        }
    }
}

impl std::fmt::Display for Path {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        let parts = [&self.machine, &self.kind, &self.name, &self.fact];
        let parts: Vec<&str> =
            parts.into_iter().flatten().map(String::as_str).collect();
        f.write_str(&parts.join("/"))
    }
}

/// Look `path` up; `own` is the machine an item without one is on.
pub fn get(tree: &Tree, path: &Path, own: &str) -> Result<Node> {
    let machine = match &path.machine {
        None if path.is_item() => Some(own),
        named => named.as_deref(),
    };
    let Some(kind) = path.kind.as_deref() else {
        return match machine {
            None => Ok(Node::One(to_json(tree))),
            Some(m) => Ok(Node::One(facts_json(facts(tree, m)?))),
        };
    };
    let Some(machine) = machine else {
        let mut all = Vec::new();
        for (m, facts) in tree {
            match facts.get(kind) {
                Some(Ok(value)) => all.extend(objects(m, kind, value)),
                Some(Err(e)) if tree.len() == 1 => {
                    return Err(Error::Failed(format!("{m}/{kind}: {e}")))
                }
                Some(Err(e)) => all.push(failed(m, kind, e)),
                None => {}
            }
        }
        return Ok(Node::Many(all));
    };
    let value = match facts(tree, machine)?.get(kind) {
        Some(Ok(value)) => value,
        Some(Err(e)) => {
            return Err(Error::Failed(format!("{machine}/{kind}: {e}")))
        }
        None => return missing(format!("{machine}/{kind}: no such kind")),
    };
    let object = match (&path.name, value) {
        (None, Value::Object(o)) if SINGLE.contains(&kind) => o,
        (None, Value::Object(_)) => {
            return Ok(Node::Many(objects(machine, kind, value)))
        }
        (None, fact) => return Ok(Node::Fact(fact.clone())),
        (Some(name), _) => match value.get(name) {
            Some(Value::Object(o)) => o,
            _ => {
                let path = format!("{machine}/{kind}/{name}");
                return missing(format!("{path}: no such {kind}"));
            }
        },
    };
    match &path.fact {
        None => Ok(Node::One(object.clone())),
        Some(fact) => match object.get(fact) {
            Some(value) => Ok(Node::Fact(value.clone())),
            None => missing(format!("{fact}: no such fact in {kind}")),
        },
    }
}

fn facts<'a>(tree: &'a Tree, machine: &str) -> Result<&'a Facts> {
    match tree.get(machine) {
        Some(facts) => Ok(facts),
        None => missing(format!("{machine}: no such machine or kind")),
    }
}

/// The objects of a kind, `path` first in each.
pub fn objects(machine: &str, kind: &str, value: &Value) -> Vec<Object> {
    let with_path = |path: String, facts: &Object| {
        let mut o = Object::new();
        o.insert("path".into(), path.into());
        o.extend(facts.clone().into_iter().filter(|(k, _)| k != "path"));
        o
    };
    match value {
        Value::Object(o) if SINGLE.contains(&kind) => {
            vec![with_path(format!("{machine}/{kind}"), o)]
        }
        Value::Object(items) => items
            .iter()
            .filter_map(|(name, item)| {
                let path = format!("{machine}/{kind}/{name}");
                Some(with_path(path, item.as_object()?))
            })
            .collect(),
        fact => {
            let mut o = Object::new();
            o.insert("value".into(), fact.clone());
            vec![with_path(format!("{machine}/{kind}"), &o)]
        }
    }
}

fn failed(machine: &str, kind: &str, error: &str) -> Object {
    let mut o = Object::new();
    o.insert("path".into(), format!("{machine}/{kind}").into());
    o.insert("error".into(), error.into());
    o
}

/// A kind that failed is `{"error": why}`; the rest is served.
fn facts_json(facts: &Facts) -> Object {
    let value = |v: &Result<Value, String>| match v {
        Ok(v) => v.clone(),
        Err(e) => serde_json::json!({ "error": e }),
    };
    facts.iter().map(|(k, v)| (k.clone(), value(v))).collect()
}

fn to_json(tree: &Tree) -> Object {
    tree.iter().map(|(m, f)| (m.clone(), facts_json(f).into())).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn path(text: &str) -> Path {
        Path::parse(text).unwrap()
    }

    fn tree() -> Tree {
        let facts = |state: &str| {
            Facts::from([
                ("version".into(), Ok(json!({"rc": "0.1", "rcd": null}))),
                ("agent".into(), Ok(json!({"lab-1": {"state": state}}))),
                ("patch".into(), Err("run pr once".into())),
                ("patch_listed".into(), Ok(json!(7))),
            ])
        };
        Tree::from([
            ("omega".into(), facts("running")),
            ("sigma".into(), facts("idle")),
        ])
    }

    fn look(text: &str) -> Result<Node> {
        get(&tree(), &path(text), "sigma")
    }

    #[test]
    fn a_path_prints_as_it_parses() {
        for text in [
            "",
            "sigma",
            "agent",
            "sigma/agent/lab-1/state",
            "version/rc",
            "sigma/version/rc",
            "worktree/.rc-main",
        ] {
            assert_eq!(path(text).to_string(), text);
        }
        assert_eq!(path("/agent/"), path("agent"));
        assert_eq!(path("version/rc").name, None, "one object, no names");
        assert!(Path::parse("agent/lab-1/state/x").is_err());
    }

    #[test]
    fn a_list_covers_all_machines() {
        let Node::Many(all) = look("agent").unwrap() else { panic!() };
        let paths: Vec<_> = all.iter().map(|o| o["path"].clone()).collect();
        assert_eq!(paths, ["omega/agent/lab-1", "sigma/agent/lab-1"]);
        let Node::Many(one) = look("omega/agent").unwrap() else { panic!() };
        assert_eq!(one.len(), 1);
    }

    #[test]
    fn an_item_without_a_machine_is_on_this_one() {
        let state = |p| look(p).unwrap();
        assert_eq!(state("agent/lab-1/state"), Node::Fact(json!("idle")));
        let there = state("omega/agent/lab-1/state");
        assert_eq!(there, Node::Fact(json!("running")));
        assert_eq!(state("version/rc"), Node::Fact(json!("0.1")));
        assert_eq!(state("sigma/patch_listed"), Node::Fact(json!(7)));
    }

    #[test]
    fn a_path_covers_what_is_below_it() {
        let all = ["m/agent/a-1", "m/agent/a-12", "n/agent/a-1", "m/version"];
        for (text, covered) in [
            ("", vec![0, 1, 2, 3]),
            ("agent", vec![0, 1, 2]),
            ("m", vec![0, 1, 3]),
            ("m/agent", vec![0, 1]),
            ("agent/a-1", vec![0]),
            ("agent/a-1/state", vec![0]),
            ("version/rc", vec![3]),
        ] {
            let path = path(text).on("m");
            let got: Vec<usize> =
                (0..4).filter(|i| path.covers(all[*i])).collect();
            assert_eq!(got, covered, "{text}");
        }
        assert!(path("pi").check(&tree()).is_err());
        assert!(path("omega/agnet").check(&tree()).is_err());
        assert!(path("omega/agent/new-9").check(&tree()).is_ok());
    }

    #[test]
    fn what_is_not_there_is_an_error() {
        for p in ["omega/agent/lab-2", "agent/lab-1/x", "pi/agent", "pi"] {
            assert!(look(p).is_err(), "{p}");
        }
    }

    #[test]
    fn a_failed_kind_is_never_an_empty_list() {
        let err = look("sigma/patch").unwrap_err().to_string();
        assert_eq!(err, "sigma/patch: run pr once");
        let Node::Many(all) = look("patch").unwrap() else { panic!() };
        assert_eq!(all[0]["error"], "run pr once");
        let Node::One(all) = look("sigma").unwrap() else { panic!() };
        assert_eq!(all["patch"], json!({"error": "run pr once"}));
        assert_eq!(all["patch_listed"], 7);
    }
}
