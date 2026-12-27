//! rcctl: read the tree.

mod print;

use anyhow::{bail, Result};
use clap::{CommandFactory, Parser, Subcommand, ValueEnum};
use rcd::tree::{self, Node, Object, Path, Tree};
use rcd::{collect, machine, patch, status, tmux};
use serde_json::Value;
use std::process::ExitCode;

/// Read one tree of facts about your machines: tmux sessions, agents,
/// worktrees, patches, jobs.
///
/// A path is [machine/]kind[/name[/fact]]. Without a machine, a list covers
/// all of them and a single item is on this one. Kinds: version, machine,
/// server, session, agent, worktree, patch, patch_listed, job.
#[derive(Parser)]
#[command(name = "rcctl", version, arg_required_else_help = true)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// List what a path holds; the machines without one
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
    /// Print the banner's status lines
    Status {
        #[arg(value_enum, default_value = "short")]
        form: Form,
    },
    /// Print the versions of .rc and of this program
    Version,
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

fn main() -> ExitCode {
    match run(Cli::parse().command) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("rcctl: {e:#}");
            ExitCode::FAILURE
        }
    }
}

fn run(command: Command) -> Result<()> {
    match command {
        Command::Ls { path, how } => ls(&Path::parse(&path)?, &how),
        Command::Cat { path, how } => cat(&path, &how),
        Command::Status { form } => status_lines(form == Form::Long),
        Command::Version => version(),
        Command::Completion { shell } => {
            let mut out = Vec::new();
            let command = &mut Cli::command();
            clap_complete::generate(shell, command, "rcctl", &mut out);
            print::text(&String::from_utf8_lossy(&out))
        }
    }
}

/// This machine's tree, with only the kinds `path` needs.
fn tree(path: &Path, fresh: bool) -> Tree {
    let kinds: Vec<&str> = path.kind.as_deref().into_iter().collect();
    Tree::from([(machine::host(), collect::collect(&kinds, fresh))])
}

fn ls(path: &Path, how: &How) -> Result<()> {
    let own = machine::host();
    if path.kind.is_none() && how.output.is_none() {
        return match &path.machine {
            None => {
                let path =
                    Path { kind: Some("machine".into()), ..path.clone() };
                ls(&path, how)
            }
            Some(m) if *m == own => {
                print::text(&(tree::KINDS.join("\n") + "\n"))
            }
            Some(m) => bail!("{m}: no such machine or kind"),
        };
    }
    let node = tree::get(&tree(path, how.fresh), path, &own)?;
    let part = |o: &Object| o.contains_key("error");
    let failed = matches!(&node, Node::Many(all) if all.iter().any(part));
    show(path, node, how)?;
    // what could be read is printed; the gap still counts as a failure
    std::process::exit(failed.into());
}

fn show(path: &Path, node: Node, how: &How) -> Result<()> {
    if how.output.is_some() {
        return print::json(&node);
    }
    match node {
        Node::Many(objects) => print::table(&objects),
        Node::One(object) => {
            let names: Vec<&str> = object.keys().map(String::as_str).collect();
            print::text(&(names.join("\n") + "\n"))
        }
        Node::Fact(_) => print::text(&format!("{path}\n")),
    }
}

fn cat(text: &str, how: &How) -> Result<()> {
    let mut path = Path::parse(text)?;
    let own = machine::host();
    path.machine.get_or_insert_with(|| own.clone());
    let node = tree::get(&tree(&path, how.fresh), &path, &own)?;
    match (&node, how.output) {
        (_, Some(Format::Json)) => print::json(&node),
        (Node::Many(_), _) => bail!("{text} is a list: rcctl ls {text}"),
        (Node::One(object), _) => print::facts(object),
        (Node::Fact(value), _) => print::text(&(print::plain(value) + "\n")),
    }
}

fn status_lines(long: bool) -> Result<()> {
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
    let own = tmux::own(&servers);
    let mut lines = status::tmux(&servers, &sessions, own.as_deref(), long);
    lines.extend(status::agents(&servers, &agents, long));
    let list = patch::list_path(&collect::home());
    if let Some(listed) = patch::listed(&list) {
        let text = std::fs::read_to_string(&list).unwrap_or_default();
        lines.extend(status::patches(&text, listed, collect::now(), long));
    }
    lines.iter().try_for_each(|line| print::text(&format!("{line}\n")))
}

fn version() -> Result<()> {
    let rc = machine::version(&collect::home());
    let here = rc["rc"].as_str().unwrap_or("unknown");
    let origin = match rc["origin"].as_str() {
        Some(there) if there != here => format!(" (origin/main {there})"),
        _ => String::new(),
    };
    let own = env!("CARGO_PKG_VERSION");
    print::text(&format!(".rc    {here}{origin}\nrcctl  {own}\n"))
}
