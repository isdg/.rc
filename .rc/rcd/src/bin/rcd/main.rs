//! rcd: keep the tree and serve it. launchd or systemd starts it, keeps it
//! running and collects what it prints.

use clap::Parser;
use std::process::ExitCode;

/// Serve this machine's tree on ~/.local/state/rcd/rcd.sock, in the
/// foreground. Read it with rcctl.
#[derive(Parser)]
#[command(name = "rcd", version = env!("RC_VERSION"))]
struct Cli {}

#[tokio::main(worker_threads = 2)]
async fn main() -> ExitCode {
    Cli::parse();
    match rcd::server::run().await {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("rcd: {e:#}");
            ExitCode::FAILURE
        }
    }
}
