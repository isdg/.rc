//! `watch` and `wait`: following the tree as it changes.

use crate::print::{self, plain};
use anyhow::{bail, Result};
use rcd::client::{self, Down, Events};
use rcd::tree::{Object, Path};
use serde_json::Value;
use std::collections::HashMap;
use std::process::ExitCode;
use std::time::Duration;
use tokio::time::{sleep, timeout, timeout_at, Instant};

/// What `timeout(1)` exits with.
const TIMED_OUT: u8 = 124;

/// An agent just launched takes a scan or two to appear.
const APPEARS: Duration = Duration::from_secs(30);

/// rcd restarts after an update; don't give up over it.
const RETURNS: Duration = Duration::from_secs(20);

pub async fn watch(under: &str, json: bool) -> Result<ExitCode> {
    let mut events = client::events(under, false).await?;
    let mut known: HashMap<String, Object> = HashMap::new();
    let mut ready = false;
    while let Some(change) = events.next().await? {
        if json {
            print::text(&format!("{change}\n"))?;
            continue;
        }
        let path = plain(&change["path"]);
        let old = known.remove(&path);
        if let Some(new) = change["value"].as_object() {
            known.insert(path.clone(), new.clone());
        }
        match change["change"].as_str().unwrap_or("") {
            "ready" => ready = true,
            _ if !ready => {}
            "changed" if change["value"]["error"].is_null() => {
                let new = known.get(&path);
                let facts = moved(&old.unwrap_or_default(), new);
                print::text(&format!("changed  {path}  {facts}\n"))?;
            }
            "failed" => {
                let error = plain(&change["error"]);
                print::text(&format!("failed   {path}  {error}\n"))?;
            }
            _ if change["value"]["error"].is_string() => {
                let error = plain(&change["value"]["error"]);
                print::text(&format!("failed   {path}  {error}\n"))?;
            }
            other => print::text(&format!("{other:7}  {path}\n"))?,
        }
    }
    bail!("rcd stopped")
}

/// `state: running -> idle`, for each fact that differs; times only when
/// nothing else does.
fn moved(old: &Object, new: Option<&Object>) -> String {
    let facts =
        new.into_iter().flatten().filter(|(k, v)| old.get(*k) != Some(v));
    let (times, others): (Vec<_>, Vec<_>) =
        facts.partition(|(k, _)| print::TIMES.contains(&k.as_str()));
    let shown = if others.is_empty() { times } else { others };
    let line = |(k, v): (&String, &Value)| {
        let was = plain(old.get(k).unwrap_or(&Value::Null));
        format!("{k}: {was} -> {}", plain(v))
    };
    shown.into_iter().map(line).collect::<Vec<_>>().join(", ")
}

pub struct Wait {
    /// Of one item, its machine named.
    pub path: Path,
    pub values: Vec<String>,
    pub not: Vec<String>,
    pub timeout: Duration,
}

/// One item as it goes: what to conclude from each change.
struct Item {
    fact: String,
    values: Vec<String>,
    not: Vec<String>,
    /// The fact as last read; none before the item is there.
    last: Option<String>,
    pid: Option<u64>,
    /// The value the condition holds with, and the scans it has held for.
    holds: Option<(String, u32)>,
}

impl Item {
    fn wanted(&self, value: &Value) -> bool {
        let text = plain(value);
        let among = |list: &[String]| list.contains(&text);
        // an agent that can't be read may still be running
        let known = !value.is_null() && value != "unknown";
        match self.not.is_empty() {
            true => among(&self.values),
            false => known && !among(&self.not),
        }
    }

    fn take(&mut self, facts: &Object) -> Result<()> {
        let pid = facts.get("pid").and_then(Value::as_u64);
        // unknown at first is no other process
        if let (Some(old), Some(new)) = (self.pid, pid) {
            if old != new {
                bail!("gone: another process took its place");
            }
        }
        self.pid = pid.or(self.pid);
        let Some(value) = facts.get(&self.fact) else {
            bail!("no such fact: {}", self.fact);
        };
        self.holds = match self.wanted(value) {
            true => {
                let scans = self.holds.take().map_or(0, |(_, scans)| scans);
                Some((plain(value), scans))
            }
            false => None,
        };
        self.last = Some(plain(value));
        Ok(())
    }
}

/// Wait until the condition has held for a second scan: agents pause between
/// steps, and a pause is not the end.
pub async fn wait(wait: Wait) -> Result<ExitCode> {
    let Wait { path, values, not, timeout: limit } = wait;
    let shown = path.to_string();
    let fact = path.fact.clone().unwrap_or_else(|| "state".into());
    let item = Path { fact: None, ..path }.to_string();
    let mut state =
        Item { fact, values, not, last: None, pid: None, holds: None };
    match timeout(limit, until(&item, &mut state)).await {
        Ok(value) => {
            let value = value.map_err(|e| e.context(shown))?;
            print::text(&format!("{value}\n"))?;
            Ok(ExitCode::SUCCESS)
        }
        Err(_) => {
            let last = match state.last {
                Some(value) => format!("{} is {value}", state.fact),
                None => "it is not there".into(),
            };
            eprintln!("rcctl: {shown}: gave up after {limit:?}, {last}");
            Ok(ExitCode::from(TIMED_OUT))
        }
    }
}

async fn until(item: &str, state: &mut Item) -> Result<String> {
    let start = Instant::now();
    let mut events = client::events(item, true).await?;
    // told by this rcd: one that restarted starts over
    let mut present = false;
    loop {
        let next = match state.last.is_some() {
            true => events.next().await,
            false => match timeout_at(start + APPEARS, events.next()).await {
                Ok(next) => next,
                Err(_) => bail!("not there after {APPEARS:?}"),
            },
        };
        let Some(change) = next? else {
            events = again(item).await?;
            present = false;
            continue;
        };
        match change["change"].as_str().unwrap_or("") {
            // it left while rcd was away
            "scan" if state.last.is_some() && !present => bail!("gone"),
            "scan" => {
                if let Some((value, scans)) = &mut state.holds {
                    *scans += 1;
                    if *scans >= 2 {
                        return Ok(value.clone());
                    }
                }
            }
            _ if change["path"] != item => {}
            "removed" => bail!("gone"),
            _ => match change["value"].as_object() {
                Some(facts) if !facts.contains_key("error") => {
                    present = true;
                    state.take(facts)?;
                }
                _ => {}
            },
        }
    }
}

async fn again(under: &str) -> Result<Events> {
    let start = Instant::now();
    loop {
        match client::events(under, true).await {
            Err(e) if e.is::<Down>() && start.elapsed() < RETURNS => {
                sleep(Duration::from_millis(500)).await;
            }
            done => return done,
        }
    }
}

/// `90s`, `10m` or `2h`.
pub fn duration(text: &str) -> Result<Duration, String> {
    let wrong = || format!("{text}: not a time such as 90s, 10m or 2h");
    let unit = match text.chars().last() {
        Some('s') => 1,
        Some('m') => 60,
        Some('h') => 3600,
        _ => return Err(wrong()),
    };
    let count: u64 = text[..text.len() - 1].parse().map_err(|_| wrong())?;
    Ok(Duration::from_secs(count.checked_mul(unit).ok_or_else(wrong)?))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn item(values: &[&str], not: &[&str]) -> Item {
        let owned =
            |list: &[&str]| list.iter().map(|v| v.to_string()).collect();
        Item {
            fact: "state".into(),
            values: owned(values),
            not: owned(not),
            last: None,
            pid: None,
            holds: None,
        }
    }

    fn facts(state: &str, pid: Value) -> Object {
        let facts = json!({"state": state, "pid": pid});
        facts.as_object().unwrap().clone()
    }

    #[test]
    fn a_condition_holds_whatever_value_it_holds_with() {
        let mut i = item(&[], &["running"]);
        i.take(&facts("running", json!(1))).unwrap();
        assert!(i.holds.is_none());
        i.take(&facts("idle", json!(1))).unwrap();
        i.holds.as_mut().unwrap().1 = 1;
        i.take(&facts("approve", json!(1))).unwrap();
        assert_eq!(i.holds, Some(("approve".into(), 1)), "still not running");
        i.take(&facts("running", json!(1))).unwrap();
        assert!(i.holds.is_none(), "it was only a pause");
    }

    #[test]
    fn what_is_not_known_is_no_other_value() {
        let mut i = item(&[], &["running"]);
        for unread in [json!("unknown"), Value::Null] {
            let facts = json!({"state": unread});
            i.take(facts.as_object().unwrap()).unwrap();
            assert!(i.holds.is_none(), "{unread}");
        }
        i.take(&facts("", json!(1))).unwrap();
        assert!(i.holds.is_some(), "empty is a value");
        let mut i = item(&["unknown"], &[]);
        i.take(&facts("unknown", json!(1))).unwrap();
        assert!(i.holds.is_some(), "unless it is what you wait for");
    }

    #[test]
    fn another_process_is_another_agent() {
        let mut i = item(&["idle"], &[]);
        i.take(&facts("running", Value::Null)).unwrap();
        i.take(&facts("running", json!(7))).unwrap();
        i.take(&facts("running", Value::Null)).unwrap();
        i.take(&facts("running", json!(7))).unwrap();
        assert!(i.take(&facts("idle", json!(8))).is_err());
    }

    #[test]
    fn a_change_names_the_facts_that_moved() {
        let old = json!({"state": "running", "since": 1, "dir": "~"});
        let new = json!({"state": "idle", "since": 2, "dir": "~"});
        let (old, new) = (old.as_object().unwrap(), new.as_object());
        assert_eq!(moved(old, new), "state: running -> idle");
        let later = json!({"state": "running", "since": 5, "dir": "~"});
        assert_eq!(moved(old, later.as_object()), "since: 1 -> 5");
    }

    #[test]
    fn a_duration_has_a_unit() {
        assert_eq!(duration("90s"), Ok(Duration::from_secs(90)));
        assert_eq!(duration("2h"), Ok(Duration::from_secs(7200)));
        for bad in ["", "5", "m", "-1s", "1.5h", "99999999999999999999h"] {
            assert!(duration(bad).is_err(), "{bad}");
        }
    }
}
