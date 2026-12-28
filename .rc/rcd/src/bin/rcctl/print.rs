//! Tables and values for a terminal.

use anyhow::Result;
use rcd::collect::now;
use rcd::status::age;
use rcd::tree::{Node, Object};
use serde_json::Value;
use std::io::{ErrorKind, IsTerminal, Write};

/// The columns `ls` shows of each kind, the most telling last: it gets the
/// room that is left. A kind not listed shows every fact.
const COLUMNS: [(&str, &[&str]); 7] = [
    ("machine", &["online", "os", "user", "boot"]),
    ("server", &["pid", "started", "version", "session_count"]),
    ("session", &["name", "window_count", "created", "client"]),
    ("agent", &["state", "since", "runtime", "dir", "topic", "question"]),
    ("worktree", &["repo", "dirty", "unpushed", "checked", "agent", "branch"]),
    ("patch", &["state", "branch", "title"]),
    ("job", &["state", "last_exit", "last_start", "last_end"]),
];

/// Facts that are times: shown as an age in a table.
pub const TIMES: [&str; 8] = [
    "boot",
    "started",
    "created",
    "since",
    "checked",
    "seen",
    "last_start",
    "last_end",
];

/// Print, and stop quietly when the reader has gone, as under `| head`.
pub fn text(text: &str) -> Result<()> {
    match std::io::stdout().write_all(text.as_bytes()) {
        Err(e) if e.kind() == ErrorKind::BrokenPipe => std::process::exit(0),
        done => Ok(done?),
    }
}

pub fn json(node: &Node) -> Result<()> {
    let printed = match node {
        Node::Many(objects) => serde_json::to_string_pretty(objects),
        Node::One(object) => serde_json::to_string_pretty(object),
        Node::Fact(value) => serde_json::to_string_pretty(value),
    };
    text(&(printed? + "\n"))
}

/// A value on one line: text as it is, lists joined, unknown as `-`.
pub fn plain(value: &Value) -> String {
    match value {
        Value::Null => "-".into(),
        Value::String(s) if s.is_empty() => "-".into(),
        Value::String(s) => s.replace(['\n', '\t'], " "),
        Value::Array(items) => match items.is_empty() {
            true => "-".into(),
            false => items.iter().map(item).collect::<Vec<_>>().join(","),
        },
        other => other.to_string(),
    }
}

/// A list's item: a tmux client by its terminal, anything else as it is.
fn item(value: &Value) -> String {
    plain(value.get("tty").unwrap_or(value))
}

pub fn facts(object: &Object) -> Result<()> {
    let width = object.keys().map(String::len).max().unwrap_or(0);
    let line = |(key, value)| format!("{key:width$}  {}\n", plain(value));
    text(&object.iter().map(line).collect::<String>())
}

pub fn table(objects: &[Object]) -> Result<()> {
    let room = std::io::stdout().is_terminal().then(|| {
        let size = rustix::termios::tcgetwinsize(std::io::stdout());
        size.map_or(80, |size| usize::from(size.ws_col))
    });
    text(&render(objects, room, now()))
}

fn render(objects: &[Object], room: Option<usize>, now: u64) -> String {
    let Some(first) = objects.first() else {
        return String::new();
    };
    let path = |o: &Object| o["path"].as_str().unwrap_or("").to_string();
    let part = |o: &Object, n| path(o).split('/').nth(n).map(String::from);
    let kind = part(first, 1).unwrap_or_default();
    let known = COLUMNS.iter().find(|(k, _)| *k == kind);
    let columns: Vec<&str> = match known {
        Some((_, columns)) => columns.to_vec(),
        None => first.keys().map(String::as_str).skip(1).collect(),
    };
    // one machine needs no column for its name
    let machines = objects.iter().any(|o| part(o, 0) != part(first, 0));
    let single = part(first, 2).is_none();
    let head = columns.iter().map(|c| c.to_uppercase());
    let lead = |machine: String, name: String| {
        let machine = (machines || single).then_some(machine);
        machine.into_iter().chain((!single).then_some(name))
    };
    let mut rows: Vec<Vec<String>> =
        vec![lead("MACHINE".into(), kind.to_uppercase()).chain(head).collect()];
    for o in objects {
        let name = part(o, 2).unwrap_or_default();
        let lead = lead(part(o, 0).unwrap_or_default(), name);
        if let Some(error) = o.get("error") {
            rows.push(lead.chain([plain(error)]).collect());
            continue;
        }
        let cell = |c: &&str| match o.get(*c) {
            Some(Value::Number(at)) if TIMES.contains(c) => {
                age(now.saturating_sub(at.as_u64().unwrap_or(now)))
            }
            value => plain(value.unwrap_or(&Value::Null)),
        };
        rows.push(lead.chain(columns.iter().map(cell)).collect());
    }
    aligned(&rows, room)
}

fn aligned(rows: &[Vec<String>], room: Option<usize>) -> String {
    let wide = |n: usize| {
        // an error is a row of its own shape
        let whole = rows.iter().filter(|r| r.len() == rows[0].len());
        let named = rows.iter().filter(|_| n == 0);
        let cells = whole.chain(named).filter_map(|r| r.get(n));
        cells.map(|c| c.chars().count()).max().unwrap_or(0)
    };
    let widths: Vec<usize> = (0..rows[0].len()).map(wide).collect();
    let mut text = String::new();
    for row in rows {
        let mut line = String::new();
        for (cell, width) in row.iter().zip(&widths) {
            line.push_str(&format!("{cell:width$}  "));
        }
        let line = line.trim_end();
        match room {
            Some(room) if line.chars().count() > room => {
                text.extend(line.chars().take(room.saturating_sub(1)));
                text.push('…');
            }
            _ => text.push_str(line),
        }
        text.push('\n');
    }
    text
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn objects(value: Value) -> Vec<Object> {
        serde_json::from_value(value).unwrap()
    }

    #[test]
    fn a_table_shows_ages_and_drops_the_only_machine() {
        let agents = objects(json!([
            {"path": "m/agent/lab-1", "state": "idle", "since": 40,
             "runtime": "claude", "dir": "~/x", "topic": "Я", "question": ""},
            {"path": "m/agent/lab-12", "state": "approve", "since": null,
             "runtime": "fx", "dir": "~", "topic": "b", "question": "ok?"},
        ]));
        let want = "\
AGENT   STATE    SINCE  RUNTIME  DIR  TOPIC  QUESTION
lab-1   idle     1m     claude   ~/x  Я      -
lab-12  approve  -      fx       ~    b      ok?
";
        assert_eq!(render(&agents, None, 100), want);
        let narrow = render(&agents, Some(20), 100);
        assert!(narrow.lines().all(|l| l.chars().count() <= 20), "{narrow}");
        assert_eq!(render(&[], None, 0), "");
    }

    #[test]
    fn machines_get_a_column_once_there_are_two() {
        let some = objects(json!([
            {"path": "m/patch/a-1", "state": "ready", "branch": "x",
             "title": "t"},
            {"path": "n/patch", "error": "offline"},
        ]));
        let text = render(&some, None, 0);
        assert!(text.starts_with("MACHINE  PATCH"), "{text}");
        assert!(text.contains("offline"), "{text}");
    }

    #[test]
    fn a_list_reads_as_its_items() {
        let client = json!([{"tty": "ttys1", "from": null}, {"tty": "ttys2"}]);
        assert_eq!(plain(&client), "ttys1,ttys2");
        assert_eq!(plain(&json!(["lab-1"])), "lab-1");
        assert_eq!(plain(&json!([])), "-");
        assert_eq!(plain(&Value::Null), "-");
    }
}
