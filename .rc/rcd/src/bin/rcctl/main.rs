//! rcctl: read the tree.

mod completion;
mod follow;
mod overview;
mod print;

use anyhow::{bail, Result};
use clap::{CommandFactory, Parser, Subcommand, ValueEnum};
use rcd::client::{self, Down};
use rcd::tree::{self, Node, Object, Path, Tree};
use rcd::{collect, machine, patch, status, tmux};
use serde_json::Value;
use std::process::ExitCode;
use std::time::Duration;
use tokio::time::timeout;

/// Read one tree of facts about your machines: tmux sessions, agents,
/// worktrees, patches, jobs.
///
/// A path is [machine/]kind[/name[/fact]]. Without a machine, a list covers
/// all of them and a single item is on this one. Kinds: version, machine,
/// server, session, agent, worktree, patch, patch_listed, job.
#[derive(Parser)]
#[command(
    name = "rcctl",
    version = env!("RC_VERSION"),
    arg_required_else_help = true
)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// List what a path holds; without one, what there is to look at
    Ls {
        #[arg(default_value = "")]
        path: String,
        #[command(flatten)]
        how: How,
    },
    /// Print an object's facts, or a single fact
    Cat {
        path: String,
        #[command(flatten)]
        how: How,
    },
    /// Print changes as they happen, until interrupted
    Watch {
        #[arg(default_value = "")]
        path: String,
        /// Print JSON instead: first what is there, then `ready`, then changes
        #[arg(short, long, value_name = "FORMAT")]
        output: Option<Format>,
    },
    /// Wait until a fact has a value, and print it
    ///
    /// An item alone means its state. The value must hold for a second scan,
    /// about 5 seconds. Exits 1 when the item is gone or another process took
    /// its place, 124 when time is up.
    Wait {
        path: String,
        #[arg(required_unless_present = "not", conflicts_with = "not")]
        value: Vec<String>,
        /// Wait until it has any other value that is known
        #[arg(long, value_name = "VALUE")]
        not: Vec<String>,
        /// Give up after this long: 90s, 10m, 2h
        #[arg(long, default_value = "10m", value_parser = follow::duration)]
        timeout: Duration,
    },
    /// Print the banner's status lines
    Status {
        #[arg(value_enum, default_value = "short")]
        form: Form,
    },
    /// Print the versions of .rc and of this program
    Version,
    /// The names below a path, for the shell's completion
    #[command(hide = true)]
    Paths {
        #[arg(default_value = "")]
        path: String,
    },
    /// Print a shell's completion script
    Completion { shell: clap_complete::Shell },
}

#[derive(clap::Args)]
struct How {
    /// Print JSON instead
    #[arg(short, long, value_name = "FORMAT")]
    output: Option<Format>,
    /// Check every worktree for work not committed or pushed, not only
    /// those with an agent
    #[arg(long)]
    fresh: bool,
}

#[derive(Clone, Copy, ValueEnum)]
enum Format {
    Json,
}

#[derive(Clone, Copy, PartialEq, ValueEnum)]
enum Form {
    Short,
    Long,
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> ExitCode {
    match run(Cli::parse().command).await {
        Ok(code) => code,
        Err(e) => {
            eprintln!("rcctl: {e:#}");
            ExitCode::FAILURE
        }
    }
}

async fn run(command: Command) -> Result<ExitCode> {
    match command {
        Command::Ls { path, how } => ls(&Path::parse(&path)?, &how).await,
        Command::Cat { path, how } => cat(&path, &how).await,
        Command::Watch { path, output } => {
            daemon_only("watch")?;
            follow::watch(&path, output.is_some()).await
        }
        Command::Wait { path, value, not, timeout } => {
            daemon_only("wait")?;
            let mut item = Path::parse(&path)?;
            if item.kind.is_none() || (item.name.is_none() && is_list(&item)) {
                bail!("{path}: wait for one item, not a list");
            }
            item.machine.get_or_insert_with(machine::host);
            let wait = follow::Wait { path: item, values: value, not, timeout };
            follow::wait(wait).await
        }
        Command::Status { form } => status_lines(form == Form::Long).await,
        Command::Version => version().await,
        Command::Paths { path } => paths(&path).await,
        Command::Completion { shell } => {
            print::text(&completion::script(shell, &Cli::command()))?;
            Ok(ExitCode::SUCCESS)
        }
    }
}

fn is_list(path: &Path) -> bool {
    let single = ["version", "machine", "patch_listed"];
    path.kind.as_deref().is_none_or(|kind| !single.contains(&kind))
}

fn daemon_only(command: &str) -> Result<()> {
    if client::is_local() {
        bail!("{command} needs rcd, and ~/.config/isg/rcd says local");
    }
    Ok(())
}

/// What is at `path`: from rcd, or collected here on a machine that does
/// without it.
async fn node(path: &Path, fresh: bool) -> Result<Node> {
    if client::is_local() {
        let kinds: Vec<&str> = path.kind.as_deref().into_iter().collect();
        let own = machine::host();
        let facts = collect::collect(&kinds, fresh);
        return Ok(tree::get(&Tree::from([(own.clone(), facts)]), path, &own)?);
    }
    let answer = client::get(&path.to_string(), fresh).await?;
    let own = concat!("rcd/", env!("RC_VERSION"));
    if answer.server != own {
        eprintln!(
            "rcctl: {} answered, this is {own}: restart it",
            answer.server
        );
    }
    if let Some(late) = answer.late() {
        eprintln!("rcctl: {late}");
    }
    Ok(match answer.value {
        value if path.fact.is_some() => Node::Fact(value),
        Value::Array(all) => {
            let object = |v| match v {
                Value::Object(o) => Some(o),
                _ => None,
            };
            Node::Many(all.into_iter().filter_map(object).collect())
        }
        Value::Object(object) => Node::One(object),
        value => Node::Fact(value),
    })
}

/// Failure when a part could not be read, though the rest was printed.
fn whole(objects: &[Object]) -> ExitCode {
    match objects.iter().any(|o| o.contains_key("error")) {
        true => ExitCode::FAILURE,
        false => ExitCode::SUCCESS,
    }
}

async fn ls(path: &Path, how: &How) -> Result<ExitCode> {
    let node = node(path, how.fresh).await?;
    if let (None, None, Node::One(object)) = (&path.kind, how.output, &node) {
        return overview(path, object);
    }
    let code = match &node {
        Node::Many(objects) => whole(objects),
        _ => ExitCode::SUCCESS,
    };
    if how.output.is_some() {
        print::json(&node)?;
        return Ok(code);
    }
    match node {
        Node::Many(objects) => print::table(&objects)?,
        Node::One(object) => {
            let names: Vec<&str> = object.keys().map(String::as_str).collect();
            print::text(&(names.join("\n") + "\n"))?;
        }
        Node::Fact(_) => print::text(&format!("{path}\n"))?,
    }
    Ok(code)
}

/// Every kind of each machine, or of the one named.
fn overview(path: &Path, object: &Object) -> Result<ExitCode> {
    let machines: Vec<(&String, &Object)> = match &path.machine {
        Some(host) => vec![(host, object)],
        None => {
            let kinds = |(host, v)| Some((host, Value::as_object(v)?));
            object.iter().filter_map(kinds).collect()
        }
    };
    let texts = machines.iter().map(|(host, o)| overview::machine(host, o));
    print::text(&texts.collect::<Vec<_>>().join("\n"))?;
    // the word, not an item that happens to have the name
    let error = |value: &Value| value["error"].is_string();
    let failed = |value: &Value| {
        let mut items = value.as_object().into_iter().flatten();
        error(value) || items.any(|(_, item)| error(item))
    };
    let gap = machines.iter().any(|(_, kinds)| kinds.values().any(failed));
    Ok(if gap { ExitCode::FAILURE } else { ExitCode::SUCCESS })
}

/// One name a line, a slash behind one that holds more, then a tab and a few
/// words on it.
async fn paths(text: &str) -> Result<ExitCode> {
    let path = Path::parse(text)?;
    let mut lines = Vec::new();
    let mut line = |name: &str, about: &str| {
        lines.push(format!("{name}\t{about}\n"));
    };
    match (&path.kind, &path.machine) {
        (None, machine) => {
            for (kind, about) in overview::KINDS {
                let end = if kind == "patch_listed" { "" } else { "/" };
                line(&format!("{kind}{end}"), about);
            }
            if machine.is_none() {
                line(&format!("{}/", machine::host()), "this machine");
            }
        }
        (Some(kind), _) if path.fact.is_none() => {
            let on = match is_list(&path) && path.name.is_none() {
                true => path.clone(),
                false => {
                    let own = Some(machine::host());
                    Path {
                        machine: path.machine.clone().or(own),
                        ..path.clone()
                    }
                }
            };
            match node(&on, false).await? {
                Node::Many(items) => {
                    for item in &items {
                        let full = item["path"].as_str().unwrap_or_default();
                        let name = full.rsplit('/').next().unwrap_or_default();
                        let about = overview::about(kind, item);
                        line(&format!("{name}/"), &about);
                    }
                }
                Node::One(object) => {
                    for (fact, value) in &object {
                        line(fact, &print::plain(value));
                    }
                }
                Node::Fact(_) => {}
            }
        }
        _ => {}
    }
    print::text(&lines.concat())?;
    Ok(ExitCode::SUCCESS)
}

async fn cat(text: &str, how: &How) -> Result<ExitCode> {
    let mut path = Path::parse(text)?;
    path.machine.get_or_insert_with(machine::host);
    let node = node(&path, how.fresh).await?;
    match (&node, how.output) {
        (_, Some(Format::Json)) => print::json(&node)?,
        (Node::Many(_), _) => bail!("{text} is a list: rcctl ls {text}"),
        (Node::One(object), _) => print::facts(object)?,
        (Node::Fact(value), _) => {
            print::text(&(print::plain(value) + "\n"))?;
        }
    }
    Ok(ExitCode::SUCCESS)
}

/// The servers, sessions and agents by name, as rcd keeps them, and whether
/// they are late.
async fn kept() -> Result<([Object; 3], Option<String>)> {
    let host = machine::host();
    let mut late = None;
    let mut kinds = <[Object; 3]>::default();
    for (all, kind) in kinds.iter_mut().zip(["server", "session", "agent"]) {
        let answer = client::get(&format!("{host}/{kind}"), false).await?;
        late = late.or(answer.late());
        for item in answer.value.as_array().into_iter().flatten() {
            let path = item["path"].as_str().unwrap_or_default();
            let name = path.rsplit('/').next().unwrap_or_default();
            all.insert(name.into(), item.clone());
        }
    }
    Ok((kinds, late))
}

/// The same, collected here; without tmux or orchbus there is nothing to say.
fn collected() -> Result<[Object; 3]> {
    let panes = collect::panes(true);
    let mut servers = Object::new();
    let mut sessions = Object::new();
    let none = |e| match rcd::run::missing(&e) {
        true => Ok(()),
        false => Err(e),
    };
    for server in panes.servers.or_else(|e| none(e).map(|()| Vec::new()))? {
        servers.insert(server.name, Value::Object(server.facts));
        sessions.extend(server.sessions);
    }
    let agents = panes.agents.or_else(|e| none(e).map(|()| Object::new()))?;
    Ok([servers, sessions, agents])
}

const STARTING: Duration = Duration::from_millis(500);

async fn status_lines(long: bool) -> Result<ExitCode> {
    let mut lines = Vec::new();
    let kept = match client::is_local() {
        true => None,
        // one that is only starting must not hold up a new shell
        false => match timeout(STARTING, kept())
            .await
            .unwrap_or_else(|_| Err(anyhow::anyhow!("starting")))
        {
            Err(e) if e.is::<Down>() => {
                lines.push("rcd\tnot running".to_string());
                None
            }
            Err(e) => {
                lines.push(format!("rcd\t{e:#}"));
                None
            }
            Ok((kept, late)) => {
                lines.extend(late.map(|late| format!("rcd\t{late}")));
                Some(kept)
            }
        },
    };
    let [servers, sessions, agents] = match kept {
        Some(kept) => kept,
        None => collected()?,
    };
    let own = tmux::own(&servers);
    let mut all = status::tmux(&servers, &sessions, own.as_deref(), long);
    all.extend(status::agents(&servers, &agents, long));
    let list = patch::list_path(&collect::home());
    if let Some(listed) = patch::listed(&list) {
        let text = std::fs::read_to_string(&list).unwrap_or_default();
        all.extend(status::patches(&text, listed, collect::now(), long));
    }
    all.append(&mut lines);
    all.iter().try_for_each(|line| print::text(&format!("{line}\n")))?;
    Ok(ExitCode::SUCCESS)
}

async fn version() -> Result<ExitCode> {
    let rc = machine::version(&collect::home());
    let here = rc["rc"].as_str().unwrap_or("unknown");
    let origin = match rc["origin"].as_str() {
        Some(there) if there != here => format!(" (origin/main {there})"),
        _ => String::new(),
    };
    let own = env!("RC_VERSION");
    print::text(&format!(".rc    {here}{origin}\nrcctl  {own}\n"))?;
    if !client::is_local() {
        let path = format!("{}/version/rcd", machine::host());
        let rcd = match client::get(&path, false).await {
            Ok(answer) => print::plain(&answer.value),
            Err(e) if e.is::<Down>() => "not running".into(),
            Err(e) => format!("{e:#}"),
        };
        print::text(&format!("rcd    {rcd}\n"))?;
    }
    print::text("api    v1\n")?;
    Ok(ExitCode::SUCCESS)
}
