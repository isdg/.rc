//! The banner's log lines, `tag<TAB>text`: who runs where, in one glance.
//! zsh/banner.zsh in .rc aligns and draws them.

use crate::patch::STATES;
use crate::tree::Object;
use serde_json::Value;
use std::collections::BTreeMap;

/// orchbus's marks, worst first.
const MARKS: [&str; 6] = ["[!]", "[?]", "[*]", "[=]", "[o]", "[.]"];

/// The agents that get a line, in order.
const TAGS: [(&str, &str); 3] =
    [("cc", "claude"), ("cx", "codex"), ("fx", "fx")];

fn text<'a>(value: &'a Value, key: &str) -> &'a str {
    value[key].as_str().unwrap_or("")
}

/// `mark n  mark n` over the rows' marks, zero counts left out.
fn tally<'a>(order: &[&str], marks: impl Iterator<Item = &'a str>) -> String {
    let marks: Vec<&str> = marks.collect();
    let count = |mark: &&str| marks.iter().filter(|m| m == &mark).count();
    let shown = order.iter().filter(|m| count(m) > 0);
    let shown: Vec<_> = shown.map(|m| format!("{m} {}", count(m))).collect();
    shown.join("  ")
}

fn unique<'a>(items: impl Iterator<Item = &'a str>) -> Vec<&'a str> {
    let mut seen = Vec::new();
    for item in items {
        if !seen.contains(&item) {
            seen.push(item);
        }
    }
    seen
}

/// The servers with their session counts, `*` on the one you are in. Short
/// adds the attached sessions, a `*` per client there and a `#` per one over
/// ssh, then a line per ssh host; long has a line per client instead.
pub fn tmux(
    servers: &Object,
    sessions: &Object,
    own: Option<&str>,
    long: bool,
) -> Vec<String> {
    let mut counts = Vec::new();
    let mut attached = Vec::new();
    let mut clients = Vec::new();
    let mut hosts: BTreeMap<&str, Vec<String>> = BTreeMap::new();
    let mut errors = Vec::new();
    for (server, facts) in servers {
        if let Some(error) = facts["error"].as_str() {
            errors.push(format!("tm\t{server}: {error}"));
            continue;
        }
        if facts["session_count"] == 0 {
            continue;
        }
        let star = if own == Some(server) { "*" } else { "" };
        let count = facts["session_count"].as_u64().unwrap_or(0);
        let first = clients.len();
        counts.push(format!("{server}:{count}{star}"));
        for session in sessions.values() {
            if text(session, "server") != server {
                continue;
            }
            let name = format!("{server}:{}", text(session, "name"));
            let (mut here, mut far) = (0, 0);
            for client in session["client"].as_array().into_iter().flatten() {
                let (tty, window) =
                    (text(client, "tty"), text(client, "window"));
                let from = client["from"].as_str();
                let host = from.map_or(String::new(), |h| format!(" from {h}"));
                let line = format!("tm\t{tty} {name} {window}{host}");
                clients.push((place(facts, tty), line));
                let Some(host) = from else {
                    here += 1;
                    continue;
                };
                far += 1;
                let on = hosts.entry(host).or_default();
                if !on.contains(&name) {
                    on.push(name.clone());
                }
            }
            if here + far > 0 {
                let marks = "*".repeat(here) + &"#".repeat(far);
                attached.push(name + &marks);
            }
        }
        // in tmux's order, not by session
        clients[first..].sort_by_key(|(place, _)| *place);
    }
    if counts.is_empty() {
        return errors;
    }
    let counts = counts.join(" ");
    if long {
        let mut lines = vec![format!("tm\t{counts}")];
        lines.extend(clients.into_iter().map(|(_, line)| line));
        lines.append(&mut errors);
        return lines;
    }
    let shown = match attached.is_empty() {
        true => String::new(),
        false => format!(" ({})", attached.join(", ")),
    };
    let mut lines = vec![format!("tm\t{counts}{shown}")];
    for (host, on) in hosts {
        lines.push(format!("tm\t{} from {host}", on.join(", ")));
    }
    lines.append(&mut errors);
    lines
}

/// Where a terminal comes in the server's list of clients.
fn place(server: &Value, tty: &str) -> Option<usize> {
    server["client"].as_array()?.iter().position(|c| c == tty)
}

/// A line per agent and server, by state; long adds one per session.
pub fn agents(servers: &Object, agents: &Object, long: bool) -> Vec<String> {
    let mut lines = Vec::new();
    for (tag, runtime) in TAGS {
        for server in servers.keys() {
            let here: Vec<&Value> = agents
                .values()
                .filter(|a| text(a, "server") == server)
                .filter(|a| text(a, "runtime") == runtime)
                .collect();
            if here.is_empty() {
                continue;
            }
            let marks = tally(&MARKS, here.iter().map(|a| text(a, "glyph")));
            lines.push(format!("{tag}\t{marks} ({server}:{})", here.len()));
            if !long {
                continue;
            }
            let session = |a: &&Value| {
                let window = text(a, "window");
                window.rsplit_once(':').map_or(window, |(s, _)| s).to_string()
            };
            let names: Vec<String> = here.iter().map(session).collect();
            for name in unique(names.iter().map(String::as_str)) {
                let on = here.iter().zip(&names).filter(|(_, n)| *n == name);
                let on: Vec<&str> = on.map(|(a, _)| text(a, "glyph")).collect();
                let marks = tally(&MARKS, on.iter().copied());
                lines.push(format!("{tag}\t{marks} {{{name}:{}}}", on.len()));
            }
        }
    }
    for server in servers.keys() {
        if let Some(error) =
            agents.get(server).and_then(|a| a["error"].as_str())
        {
            lines.push(format!("ag\t{server}: {error}"));
        }
    }
    lines
}

/// Open PRs by state, and the list's age; long has a line per repo. Reads
/// the saved list itself, so that one from an older `pr` still counts.
pub fn patches(list: &str, listed: u64, now: u64, long: bool) -> Vec<String> {
    let row = |l| {
        let (repo, rest) = str::split_once(l, '\t')?;
        Some((repo, rest.rsplit('\t').next()?))
    };
    let rows: Vec<(&str, &str)> = list.lines().filter_map(row).collect();
    let order = STATES.map(|(mark, _)| mark);
    let total = tally(&order, rows.iter().map(|(_, mark)| *mark));
    if total.is_empty() {
        return Vec::new();
    }
    let age = age(now.saturating_sub(listed));
    if !long {
        return vec![format!("pr\t{total} ({age})")];
    }
    let of = |repo: &str| {
        let marks = rows.iter().filter(|(r, _)| *r == repo).map(|(_, m)| *m);
        tally(&order, marks)
    };
    let repos = unique(rows.iter().map(|(repo, _)| *repo));
    let tallies: Vec<String> = repos.iter().map(|r| of(r)).collect();
    let width = tallies.iter().map(|t| t.chars().count()).max().unwrap_or(0);
    let mut lines: Vec<String> = repos
        .iter()
        .zip(&tallies)
        .map(|(repo, tally)| {
            let name = repo.rsplit('/').next().unwrap_or(repo);
            format!("pr\t{tally:width$}  {name}")
        })
        .collect();
    lines[0].push_str(&format!(" ({age})"));
    lines
}

/// `7m`, `3h` or `2d`.
pub fn age(seconds: u64) -> String {
    match seconds {
        0..=3599 => format!("{}m", seconds / 60),
        3600..=86399 => format!("{}h", seconds / 3600),
        _ => format!("{}d", seconds / 86400),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn object(value: Value) -> Object {
        value.as_object().unwrap().clone()
    }

    fn servers() -> Object {
        object(json!({"a": {"session_count": 1}, "b": {"session_count": 2}}))
    }

    fn sessions(from: Value) -> Object {
        let client = json!({"tty": "ttys9", "window": "2:vim", "from": from});
        object(json!({
            "a-0": {"server": "a", "name": "rc", "client": [client, client]},
            "b-0": {"server": "b", "name": "rc", "client": [client]},
            "b-1": {"server": "b", "name": "idle", "client": []},
        }))
    }

    #[test]
    fn tmux_shows_who_is_attached_and_where_you_are() {
        let s = sessions(Value::Null);
        assert_eq!(
            tmux(&servers(), &s, Some("b"), false),
            ["tm\ta:1 b:2* (a:rc**, b:rc*)"]
        );
        let none = Object::new();
        assert_eq!(tmux(&servers(), &none, None, false), ["tm\ta:1 b:2"]);
        assert!(tmux(&none, &none, None, false).is_empty());
    }

    #[test]
    fn tmux_over_ssh_is_marked_and_listed_by_host() {
        let s = sessions(json!("box"));
        assert_eq!(
            tmux(&servers(), &s, None, false),
            ["tm\ta:1 b:2 (a:rc##, b:rc#)", "tm\ta:rc, b:rc from box"]
        );
        assert_eq!(
            tmux(&servers(), &s, None, true)[..2],
            ["tm\ta:1 b:2", "tm\tttys9 a:rc 2:vim from box"]
        );
    }

    #[test]
    fn clients_keep_the_order_tmux_lists_them_in() {
        let client = |tty| json!([{"tty": tty, "window": "0:sh"}]);
        let servers = object(json!({"a": {
            "session_count": 2, "client": ["ttys2", "ttys1"],
        }}));
        let sessions = object(json!({
            "a-1": {"server": "a", "name": "b", "client": client("ttys1")},
            "a-0": {"server": "a", "name": "z", "client": client("ttys2")},
        }));
        assert_eq!(
            tmux(&servers, &sessions, None, true),
            ["tm\ta:2", "tm\tttys2 a:z 0:sh", "tm\tttys1 a:b 0:sh"]
        );
    }

    #[test]
    fn a_server_that_failed_hides_no_other() {
        let servers = object(json!({
            "a": {"error": "tmux: no"}, "b": {"session_count": 1},
            "empty": {"session_count": 0},
        }));
        let failed = object(json!({"b": {"error": "orchbus: boom"}}));
        let none = Object::new();
        assert_eq!(
            tmux(&servers, &none, None, false),
            ["tm\tb:1", "tm\ta: tmux: no"]
        );
        assert_eq!(agents(&servers, &failed, false), ["ag\tb: orchbus: boom"]);
    }

    fn agent(server: &str, runtime: &str, window: &str, glyph: &str) -> Value {
        json!({"server": server, "runtime": runtime, "window": window,
            "glyph": glyph})
    }

    #[test]
    fn agents_are_counted_by_runtime_server_and_session() {
        let all = object(json!({
            "1": agent("a", "claude", "rc/main:1", "[!]"),
            "2": agent("a", "claude", "my box:4", "[=]"),
            "3": agent("a", "claude", "rc/main:2", "[*]"),
            "4": agent("a", "opencode", "rc/main:3", "[.]"),
            "5": agent("b", "codex", "x:1", "[=]"),
            "6": agent("a", "claude", "my box:5", "[!]"),
            "77": {"server": null, "runtime": "claude", "glyph": null},
        }));
        assert_eq!(
            agents(&servers(), &all, false),
            ["cc\t[!] 2  [*] 1  [=] 1 (a:4)", "cx\t[=] 1 (b:1)"]
        );
        assert_eq!(
            agents(&servers(), &all, true),
            [
                "cc\t[!] 2  [*] 1  [=] 1 (a:4)",
                "cc\t[!] 1  [*] 1 {rc/main:2}",
                "cc\t[!] 1  [=] 1 {my box:2}",
                "cx\t[=] 1 (b:1)",
                "cx\t[=] 1 {x:1}",
            ]
        );
    }

    #[test]
    fn patches_are_counted_from_an_old_list_or_a_new_one() {
        let old = "o/a\t[✓]\no/long-name\t[!]\no/a\t[✓]\no/a\t[c]\n\
            o/long-name\t[!]\n";
        let new = old.replace('\t', "\t7\tA title\tfeat/x\t");
        for list in [old, &new] {
            assert_eq!(
                patches(list, 0, 7500, false),
                ["pr\t[!] 2  [c] 1  [✓] 2 (2h)"]
            );
            assert_eq!(
                patches(list, 0, 60, true),
                ["pr\t[c] 1  [✓] 2  a (1m)", "pr\t[!] 2         long-name"]
            );
        }
        assert!(patches("[✓]\n[!]\n", 0, 0, false).is_empty(), "no repos");
    }
}
