//! Telling you when an agent waits for you.

use crate::tmux::Server;
use crate::tree::Object;
use anyhow::Result;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::process::Command;

/// What one scan says about agents that wait: by name, what each asks. None
/// when the agents could not be read.
pub struct Scan {
    asking: Option<HashMap<String, Ask>>,
    focused: HashSet<String>,
}

#[derive(Clone, Debug, PartialEq)]
struct Ask {
    /// Another ask of the same agent has another identity: often only the
    /// call differs. An `input` has no call, and an older probe restarts its
    /// time while the agent waits.
    id: String,
    topic: String,
    question: String,
}

impl Scan {
    pub fn new<'a>(
        agents: &Result<Object>,
        servers: impl Iterator<Item = &'a Server>,
    ) -> Scan {
        let text = |a: &Value, key: &str| {
            a[key].as_str().unwrap_or_default().to_string()
        };
        let ask = |(name, agent): (&String, &Value)| {
            let state = text(agent, "state");
            if state != "approve" && state != "input" {
                return None;
            }
            let question = text(agent, "question");
            let mut id = format!("{state} {question}");
            if state == "approve" {
                id += &format!(" {} {}", agent["tool_use_id"], agent["since"]);
            }
            let topic = text(agent, "topic");
            Some((name.clone(), Ask { id, topic, question }))
        };
        let asking = agents.as_ref().ok();
        let looked_at = |s: &Server| {
            let name = s.name.clone();
            let pane = move |p: &String| {
                format!("{name}-{}", p.trim_start_matches('%'))
            };
            s.focused.iter().map(pane).collect::<Vec<_>>()
        };
        Scan {
            asking: asking.map(|a| a.iter().filter_map(ask).collect()),
            focused: servers.flat_map(looked_at).collect(),
        }
    }
}

/// Who waits already, and whether you were told.
#[derive(Default)]
pub struct Waiting {
    known: HashMap<String, (Ask, bool)>,
}

impl Waiting {
    pub fn update(&mut self, scan: &Scan) {
        let Some((title, text)) = words(&self.due(scan)) else { return };
        // no notifier is no reason to stop watching
        if let Err(e) = send(&title, &text) {
            eprintln!("rcd: notification: {e:#}");
        }
    }

    /// The asks seen a second time: one answered at once is no news, nor is
    /// one on the pane you are looking at.
    fn due(&mut self, scan: &Scan) -> Vec<Ask> {
        let Some(asking) = &scan.asking else {
            return Vec::new();
        };
        let mut due = Vec::new();
        let mut known = HashMap::new();
        for (name, ask) in asking {
            let told = match self.known.get(name) {
                Some((old, told)) if old.id == ask.id => {
                    if !told && !scan.focused.contains(name) {
                        due.push(ask.clone());
                    }
                    true
                }
                _ => false,
            };
            known.insert(name.clone(), (ask.clone(), told));
        }
        self.known = known;
        due
    }
}

/// A title and a text for all that is due: when rcd starts, that is whoever
/// waited already, and one notification each would bury you.
fn words(due: &[Ask]) -> Option<(String, String)> {
    match due {
        [] => None,
        [ask] => {
            let who =
                if ask.topic.is_empty() { "An agent" } else { &ask.topic };
            Some((format!("{who} waits for you"), ask.question.clone()))
        }
        many => {
            let mut topics: Vec<&str> =
                many.iter().map(|ask| ask.topic.as_str()).collect();
            topics.retain(|topic| !topic.is_empty());
            topics.sort();
            let title = format!("{} agents wait for you", many.len());
            Some((title, topics.join(", ")))
        }
    }
}

/// Passed as arguments, never as part of a script: the words are an agent's.
fn send(title: &str, text: &str) -> Result<()> {
    let mut cmd = if cfg!(target_os = "macos") {
        let mut c = Command::new("osascript");
        c.args(["-e", "on run {said, called}"])
            .args(["-e", "display notification said with title called"])
            .args(["-e", "end run", "--"]);
        c.args([text, title]);
        c
    } else {
        let mut c = Command::new("notify-send");
        c.args(["--app-name=rcd", "--", title, text]);
        c
    };
    match crate::run::output(&mut cmd) {
        Err(e) if crate::run::missing(&e) => Ok(()),
        done => done.map(|_| ()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn scan(state: &str, question: u64, focused: &str) -> Scan {
        let question = format!("{question}?");
        let agents = json!({"lab-1": {
            "state": state, "question": question, "topic": "T",
        }});
        let focused = vec![focused.to_string()];
        let server =
            Server { name: "lab".into(), focused, ..Server::default() };
        let agents = Ok(agents.as_object().unwrap().clone());
        Scan::new(&agents, [&server].into_iter())
    }

    fn told(scans: &[(&str, u64, &str)]) -> Vec<usize> {
        let mut waiting = Waiting::default();
        let count =
            |(s, t, f): &(&str, u64, &str)| waiting.due(&scan(s, *t, f)).len();
        scans.iter().map(count).collect()
    }

    #[test]
    fn an_ask_is_told_once_when_it_lasts() {
        let (run, ask) = (("running", 1, ""), ("approve", 5, ""));
        assert_eq!(told(&[run, ask, ask, ask]), [0, 0, 1, 0]);
        assert_eq!(told(&[run, ask, run, ask]), [0, 0, 0, 0], "answered");
        let next = ("approve", 9, "");
        assert_eq!(told(&[run, ask, ask, next, next]), [0, 0, 1, 0, 1]);
        assert_eq!(told(&[run, ("input", 5, ""), ("input", 5, "")])[2], 1);
    }

    #[test]
    fn the_next_ask_may_read_the_same() {
        let asks = |state: &str, call: &str, since: u64| {
            let agents = json!({"lab-1": {
                "state": state, "question": "Edit: x", "topic": "T",
                "tool_use_id": call, "since": since,
            }});
            let agents = Ok(agents.as_object().unwrap().clone());
            Scan::new(&agents, [].into_iter())
        };
        let mut waiting = Waiting::default();
        waiting.due(&asks("running", "", 1));
        let mut told = |scan: Scan| waiting.due(&scan).len();
        let counts = [
            told(asks("approve", "t1", 5)),
            told(asks("approve", "t1", 5)),
            told(asks("approve", "t2", 5)),
            told(asks("approve", "t2", 5)),
        ];
        assert_eq!(counts, [0, 1, 0, 1]);
        let mut told = |since| waiting.due(&asks("input", "", since)).len();
        assert_eq!([told(6), told(7), told(8)], [0, 1, 0], "one question");
    }

    #[test]
    fn who_waited_before_the_start_is_told_once() {
        let ask = ("approve", 5, "");
        assert_eq!(told(&[ask, ask, ask]), [0, 1, 0]);
        let ask = |topic: &str| Ask {
            id: String::new(),
            topic: topic.into(),
            question: "Which?".into(),
        };
        let said = |due: &[Ask]| words(due).map(|(t, q)| format!("{t}: {q}"));
        assert_eq!(said(&[]), None);
        let one = said(&[ask("Plan")]);
        assert_eq!(one.unwrap(), "Plan waits for you: Which?");
        let all = said(&[ask("Plan"), ask(""), ask("Build")]);
        assert_eq!(all.unwrap(), "3 agents wait for you: Build, Plan");
    }

    #[test]
    fn the_pane_you_look_at_stays_quiet() {
        let run = ("running", 1, "%1");
        let seen = ("approve", 5, "%1");
        assert_eq!(told(&[run, seen, seen, ("approve", 5, "")]), [0; 4]);
        let other = ("approve", 5, "%2");
        assert_eq!(told(&[run, other, other]), [0, 0, 1]);
    }

    #[test]
    fn a_failed_scan_forgets_nothing() {
        let mut waiting = Waiting::default();
        waiting.due(&scan("running", 1, ""));
        waiting.due(&scan("approve", 5, ""));
        let failed = Scan { asking: None, focused: HashSet::new() };
        assert!(waiting.due(&failed).is_empty());
        assert_eq!(waiting.due(&scan("approve", 5, "")).len(), 1);
    }
}
