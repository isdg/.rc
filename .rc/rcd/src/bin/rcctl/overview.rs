//! What there is to look at: the kinds of a machine in a line each, and the
//! names below a path, for the shell to complete.

use crate::print::plain;
use rcd::collect::now;
use rcd::status::age;
use rcd::tree::Object;
use serde_json::Value;

/// The most asked for first. A kind not listed, from a newer rcd, follows.
pub const KINDS: [(&str, &str); 9] = [
    ("agent", "coding agents: what each does, and who waits"),
    ("session", "tmux sessions"),
    ("server", "tmux servers"),
    ("worktree", "git checkouts: who works there, what could be lost"),
    ("patch", "open pull requests"),
    ("job", "background jobs"),
    ("machine", "the machine itself"),
    ("version", "of .rc and rcd"),
    ("patch_listed", "when `pr` last saved its list"),
];

/// Agent states, worst first.
const STATES: [&str; 6] =
    ["approve", "input", "running", "idle", "rating", "unknown"];

/// A machine's kinds, how many of each, and the point of them.
pub fn machine(host: &str, kinds: &Object) -> String {
    let text = |kind: &str, fact: &str| {
        plain(
            kinds
                .get(kind)
                .unwrap_or(&Value::Null)
                .get(fact)
                .unwrap_or(&Value::Null),
        )
    };
    let up = kinds.get("machine").and_then(|m| m["boot"].as_u64());
    let up = up.map_or("-".into(), |boot| age(now().saturating_sub(boot)));
    let mut lines =
        vec![format!("{host}   {}, up {up}", text("machine", "os"))];
    let place = |kind: &&String| KINDS.iter().position(|(k, _)| k == kind);
    let mut names: Vec<&String> = kinds.keys().collect();
    names.sort_by_key(|kind| place(kind).unwrap_or(KINDS.len()));
    let width = names.iter().map(|k| k.len()).max().unwrap_or(0);
    for kind in names {
        let (count, about) = kind_line(kind, &kinds[kind]);
        let line = format!("  {kind:width$}  {count:>4}  {about}");
        lines.push(line.trim_end().into());
    }
    lines.join("\n") + "\n"
}

fn kind_line(kind: &str, value: &Value) -> (String, String) {
    let one = |about: String| (String::new(), about);
    let Some(items) = value.as_object() else {
        let ago = |at| format!("{} ago", age(now().saturating_sub(at)));
        return one(value.as_u64().map_or_else(|| plain(value), ago));
    };
    if let Some(error) = value["error"].as_str() {
        return ("-".into(), error.into());
    }
    let text = |fact: &str| plain(&value[fact]);
    match kind {
        "machine" => return one(format!("{}, {}", text("user"), text("os"))),
        "version" => {
            return one(format!(".rc {}, rcd {}", text("rc"), text("rcd")))
        }
        _ => {}
    }
    let known: Vec<&Value> =
        items.values().filter(|i| i["error"].is_null()).collect();
    let count = |of: &dyn Fn(&Value) -> bool| {
        known.iter().filter(|item| of(item)).count()
    };
    // by the order given, then any state it doesn't know
    let states = |order: &[&str]| {
        let mut names = order.to_vec();
        for state in known.iter().filter_map(|item| item["state"].as_str()) {
            if !names.contains(&state) {
                names.push(state);
            }
        }
        let part = |state: &&str| {
            let n = count(&|item| item["state"] == **state);
            (n > 0).then(|| format!("{n} {state}"))
        };
        names.iter().filter_map(part).collect::<Vec<_>>()
    };
    let listed = |fact: &'static str| {
        move |item: &Value| item[fact].as_array().is_some_and(|l| !l.is_empty())
    };
    let some = |fact: &'static str| {
        move |item: &Value| item[fact].as_u64().is_some_and(|n| n > 0)
    };
    let mut about = match kind {
        "agent" => states(&STATES),
        "patch" => states(&rcd::patch::STATES.map(|(_, state)| state)),
        "session" => vec![format!("{} attached", count(&listed("client")))],
        "server" => items.keys().cloned().collect(),
        "worktree" => {
            let checked = known.iter().filter_map(|w| w["checked"].as_u64());
            let oldest = checked.clone().min().map_or(String::new(), |at| {
                format!(" up to {} ago", age(now().saturating_sub(at)))
            });
            vec![
                format!("{} with agents", count(&listed("agent"))),
                format!("{} dirty", count(&some("dirty"))),
                format!("{} unpushed", count(&some("unpushed"))),
                format!("{} checked{oldest}", checked.count()),
            ]
        }
        "job" => {
            let runs = |job: &Value| {
                let state = job["state"].as_str().unwrap_or("");
                state == "running" || state == "active (running)"
            };
            let failed = |job: &Value| {
                let state = job["state"].as_str().unwrap_or("");
                state.starts_with("failed")
                    || job["last_exit"].as_i64().is_some_and(|c| c != 0)
            };
            vec![
                format!("{} running", count(&runs)),
                format!("{} failed", count(&failed)),
            ]
        }
        _ => Vec::new(),
    };
    let errors = items.iter().filter_map(|(name, item)| {
        Some(format!("{name}: {}", item["error"].as_str()?))
    });
    about.extend(errors);
    (known.len().to_string(), about.join(", "))
}

/// A few words on an item, to tell it from its neighbours.
pub fn about(kind: &str, item: &Object) -> String {
    let facts: &[&str] = match kind {
        "agent" => &["state", "dir", "topic"],
        "session" => &["name"],
        "server" => &["session_count", "socket"],
        "worktree" => &["branch", "agent"],
        "patch" => &["state", "title"],
        "job" => &["state"],
        _ => &["error"],
    };
    let text = |fact: &&str| plain(item.get(*fact).unwrap_or(&Value::Null));
    let texts = facts.iter().chain(&["error"]).map(text);
    let texts: Vec<String> = texts.filter(|t| t != "-").collect();
    texts.join("  ")
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_machine_shows_every_kind_and_its_point() {
        let kinds = json!({
            "agent": {
                "a-1": {"state": "idle"}, "a-2": {"state": "approve"},
                "a-3": {"state": "idle"}, "b": {"error": "orchbus: boom"},
                "a-4": {"state": "musing"},
            },
            "job": {
                "x": {"state": "running", "last_exit": null},
                "y": {"state": "not running", "last_exit": 1},
                "t": {"state": "active (waiting)", "last_exit": null},
                "u": {"state": "failed (failed)", "last_exit": null},
            },
            "later": {"z": {}},
            "machine": {"os": "Darwin 25", "user": "me", "boot": null},
            "patch": {"error": "run `pr` once"},
            "patch_listed": null,
            "session": {"a-0": {"client": [{}]}, "a-1": {"client": []}},
            "server": {"a": {}, "b": {}},
            "version": {"rc": "0.1", "origin": "0.1", "rcd": null},
            "worktree": {
                "r": {"agent": ["a-1"], "dirty": 2, "unpushed": 0,
                    "checked": now() - 130},
                "s": {"agent": [], "dirty": null, "unpushed": null,
                    "checked": null},
            },
        });
        let want = "\
m   Darwin 25, up -
  agent            4  1 approve, 2 idle, 1 musing, b: orchbus: boom
  session          2  1 attached
  server           2  a, b
  worktree         2  1 with agents, 1 dirty, 0 unpushed, 1 checked up to 2m ago
  patch            -  run `pr` once
  job              4  1 running, 2 failed
  machine             me, Darwin 25
  version             .rc 0.1, rcd -
  patch_listed        -
  later            1
";
        assert_eq!(machine("m", kinds.as_object().unwrap()), want);
    }

    #[test]
    fn every_kind_is_explained() {
        let mut ours: Vec<&str> = KINDS.iter().map(|(kind, _)| *kind).collect();
        let mut all = rcd::tree::KINDS.to_vec();
        ours.sort();
        all.sort();
        assert_eq!(ours, all);
    }

    #[test]
    fn an_item_is_told_from_its_neighbours() {
        let agent = json!({"state": "idle", "dir": "~", "topic": "Plan"});
        let text = about("agent", agent.as_object().unwrap());
        assert_eq!(text, "idle  ~  Plan");
        let failed = json!({"error": "tmux: no"});
        assert_eq!(about("agent", failed.as_object().unwrap()), "tmux: no");
    }
}
