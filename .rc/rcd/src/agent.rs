//! Agents: those in tmux panes, as orchbus sees them, and Claude Code's
//! background ones, which have no pane.

use crate::run;
use crate::tmux::{self, Server, Socket};
use crate::tree::Object;
use anyhow::{Context, Result};
use serde_json::{json, Value};
use std::process::Command;

/// orchbus's tags and the programs they stand for.
const RUNTIMES: [(&str, &str); 4] =
    [("CC", "claude"), ("CX", "codex"), ("FX", "fx"), ("OC", "opencode")];

/// The rows of `orchbus scan --json` for one server. It scans the server in
/// `$TMUX`.
pub fn scan(socket: &Socket) -> Result<Vec<Object>> {
    let mut cmd = Command::new("orchbus");
    cmd.args(["scan", "--json"])
        .env("TMUX", format!("{},0,0", socket.path.display()))
        .env_remove("TMUX_PANE");
    let text = run::output(&mut cmd)?;
    serde_json::from_str(&text).context("orchbus: unexpected output")
}

/// Could the agent `name` be told in this tree? Not while its server, or
/// Claude Code for a background one, gives an error.
pub fn readable(agents: &Value, name: &str) -> bool {
    let of = |error: &String| match name.contains('-') {
        true => name.starts_with(&format!("{error}-")),
        false => error == BACKGROUND,
    };
    let items = agents.as_object();
    let failed =
        |(key, item): (&String, &Value)| !item["error"].is_null() && of(key);
    !items.is_some_and(|items| items.iter().any(failed))
}

/// A server's agents by `<server>-<pane>`, in orchbus's order. Every field of
/// a row is kept, those added later included.
pub fn in_panes(server: &Server, rows: Vec<Object>) -> Object {
    let mut agents = Object::new();
    for mut row in rows {
        let Some(pane) = row.get("pane").and_then(Value::as_str) else {
            continue;
        };
        // a crashed agent's pane may stay, and orchbus still reads it
        if !server.ttys.contains_key(pane) {
            continue;
        }
        let key = format!("{}-{}", server.name, pane.trim_start_matches('%'));
        let tag = row.remove("agent").unwrap_or_default();
        let mut agent = Object::new();
        agent.insert("runtime".into(), runtime(&tag).into());
        agent.append(&mut row);
        if let Some(topic) = agent.get_mut("topic") {
            *topic = unmarked(topic.as_str().unwrap_or_default()).into();
        }
        agent.insert("server".into(), server.name.clone().into());
        agent.insert("pid".into(), Value::Null);
        agent.insert("session_name".into(), Value::Null);
        agent.insert("kind".into(), Value::Null);
        agents.insert(key, agent.into());
    }
    agents
}

/// Tell which process each agent in a pane is: another one in the same pane
/// is another agent.
pub fn add_pids(agents: &mut Object, servers: &[Server]) {
    let tty = |agent: &Value| {
        let server = servers.iter().find(|s| agent["server"] == s.name)?;
        server.ttys.get(agent["pane"].as_str()?).cloned()
    };
    let ttys: Vec<Option<String>> = agents.values().map(tty).collect();
    let known: Vec<&str> = ttys.iter().flatten().map(String::as_str).collect();
    let foreground = tmux::foreground(&known);
    for (agent, tty) in agents.values_mut().zip(&ttys) {
        if tty.is_none() {
            continue;
        }
        agent["pid"] = json!(tty.as_ref().and_then(|t| foreground.get(t)));
    }
}

fn runtime(tag: &Value) -> String {
    let tag = tag.as_str().unwrap_or_default();
    let known = RUNTIMES.iter().find(|(t, _)| *t == tag);
    known.map_or_else(|| tag.to_lowercase(), |(_, name)| (*name).into())
}

/// The title without its leading status mark, which Claude Code animates
/// while it works: every frame would look like a change.
fn unmarked(title: &str) -> &str {
    let mut chars = title.chars();
    match (chars.next(), chars.next()) {
        (Some(mark), Some(' '))
            if !mark.is_ascii() && !mark.is_alphanumeric() =>
        {
            chars.as_str()
        }
        _ => title,
    }
}

/// What Claude Code says about its own sessions, background ones included.
pub fn claude_sessions() -> Result<Vec<Object>> {
    let mut cmd = Command::new("claude");
    cmd.args(["agents", "--json"]);
    let text = run::output(&mut cmd)?;
    serde_json::from_str(&text).context("claude: unexpected output")
}

/// Stands for Claude Code's background agents when it can't name them.
pub const BACKGROUND: &str = "background";

/// Name the agents in panes after their sessions, and add those without one.
pub fn add_claude(agents: &mut Object, sessions: &[Object], home: &str) {
    let text = |o: &Object, k: &str| {
        o.get(k).and_then(Value::as_str).unwrap_or_default().to_string()
    };
    for session in sessions {
        let id = text(session, "sessionId");
        let in_pane = agents
            .values_mut()
            .filter(|a| a["error"].is_null())
            .find(|a| !id.is_empty() && a["session_id"] == id.as_str());
        if let Some(agent) = in_pane {
            agent["session_name"] = session.get("name").cloned().into();
            agent["kind"] = session.get("kind").cloned().into();
        } else if text(session, "kind") == "background" {
            let state = match text(session, "status").as_str() {
                "busy" => "running",
                "waiting" => "input",
                "idle" => "idle",
                _ => "unknown",
            };
            let started = session.get("startedAt").and_then(Value::as_u64);
            let agent = json!({
                "runtime": "claude",
                "pane": null,
                "state": state,
                "glyph": null,
                "window": null,
                "dir": crate::collect::tilde(&text(session, "cwd"), home),
                "name": null,
                "topic": session.get("name"),
                "question": text(session, "waitingFor"),
                "since": null,
                "session_id": id,
                "tool": null,
                "tool_use_id": null,
                "server": null,
                "pid": session.get("pid"),
                "session_name": session.get("name"),
                "kind": "background",
                "started": started.map(|ms| ms / 1000),
            });
            let short = text(session, "id");
            let key = if short.is_empty() { id } else { short };
            agents.insert(key, agent);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    fn rows(text: &str) -> Vec<Object> {
        serde_json::from_str(text).unwrap()
    }

    fn lab() -> Server {
        let ttys = HashMap::from([("%1".into(), "ttys1".into())]);
        Server { name: "lab".into(), ttys, ..Server::default() }
    }

    fn row() -> Vec<Object> {
        rows(
            r#"[{"pane":"%1","state":"approve","glyph":"[!]","agent":"CC",
            "window":"rc/main:4","dir":"~/x","name":"claude",
            "topic":"✳ Plan it","question":"Approve plan?","since":9,
            "session_id":"5a1","tool":"Bash","tool_use_id":"t1",
            "server":{"socket":"/t/lab","pid":7},"later":"kept"}]"#,
        )
    }

    #[test]
    fn an_agent_carries_every_field_of_the_scan() {
        let scan = row();
        let agents = in_panes(&lab(), scan.clone());
        let agent = agents["lab-1"].as_object().unwrap();
        for (field, value) in &scan[0] {
            match field.as_str() {
                "agent" => assert_eq!(agent["runtime"], "claude"),
                "topic" => assert_eq!(agent["topic"], "Plan it"),
                "server" => assert_eq!(agent["server"], "lab"),
                _ => assert_eq!(&agent[field], value, "{field}"),
            }
        }
    }

    #[test]
    fn only_an_animated_mark_leaves_the_topic() {
        for (title, topic) in [
            ("◐ Claude Code", "Claude Code"),
            ("⠂ Работа", "Работа"),
            ("Я тут", "Я тут"),
            ("a plan", "a plan"),
            ("* note", "* note"),
            ("✳", "✳"),
            ("", ""),
        ] {
            assert_eq!(unmarked(title), topic);
        }
    }

    #[test]
    fn claude_names_its_sessions_and_adds_those_without_a_pane() {
        let mut agents = in_panes(&lab(), row());
        let sessions = rows(
            r#"[{"sessionId":"5a1","name":"Plans","kind":"interactive"},
            {"sessionId":"77-1","id":"77","name":"Night run","pid":8,
             "kind":"background","status":"waiting","cwd":"/h/y",
             "waitingFor":"which one?","startedAt":5000},
            {"sessionId":"99","name":"elsewhere","kind":"interactive"}]"#,
        );
        add_claude(&mut agents, &sessions, "/h");
        assert_eq!(agents["lab-1"]["session_name"], "Plans");
        assert_eq!(agents["lab-1"]["kind"], "interactive");
        assert_eq!(agents["77"]["state"], "input");
        assert_eq!(agents["77"]["question"], "which one?");
        assert_eq!(agents["77"]["dir"], "~/y");
        assert_eq!(agents["77"]["started"], 5);
        assert_eq!(agents.len(), 2, "an interactive one is in a pane");
    }

    #[test]
    fn an_error_hides_only_its_own_agents() {
        let agents = json!({
            "lab": {"error": "no"}, "b-1": {"state": "idle"},
        });
        assert!(!readable(&agents, "lab-1"));
        assert!(readable(&agents, "b-1"));
        assert!(readable(&agents, "07de8d67"));
        let agents = json!({"background": {"error": "no"}});
        assert!(!readable(&agents, "07de8d67"));
        assert!(readable(&agents, "lab-1"));
    }
}
