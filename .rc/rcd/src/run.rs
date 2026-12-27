//! Child processes, each with a time limit: one that hangs must not take the
//! whole answer with it.

use anyhow::{bail, Context, Result};
use std::fmt::{Display, Formatter};
use std::io::Read;
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::time::Duration;

const LIMIT: Duration = Duration::from_secs(10);

/// A program that ran and said no.
#[derive(Debug)]
pub struct Failure {
    name: String,
    pub code: Option<i32>,
    reason: String,
}

impl Display for Failure {
    fn fmt(&self, f: &mut Formatter) -> std::fmt::Result {
        write!(f, "{}: {}", self.name, self.reason)
    }
}

impl std::error::Error for Failure {}

/// What `cmd` prints. An error when it is missing, fails or takes too long.
pub fn output(cmd: &mut Command) -> Result<String> {
    output_within(cmd, LIMIT)
}

fn output_within(cmd: &mut Command, limit: Duration) -> Result<String> {
    let name = cmd.get_program().to_string_lossy().into_owned();
    let mut child = cmd
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .with_context(|| name.clone())?;
    let mut out = child.stdout.take().context("no stdout")?;
    let mut err = child.stderr.take().context("no stderr")?;
    let (done, wait) = mpsc::channel();
    let complaint = std::thread::spawn(move || {
        let mut text = String::new();
        let _ = err.read_to_string(&mut text);
        text
    });
    std::thread::spawn(move || {
        let mut bytes = Vec::new();
        let read = out.read_to_end(&mut bytes);
        let _ = done.send(read.map(|_| bytes));
    });
    let Ok(read) = wait.recv_timeout(limit) else {
        let _ = child.kill();
        let _ = child.wait();
        bail!("{name}: no answer in {} s", limit.as_secs());
    };
    let status = child.wait()?;
    if !status.success() {
        let text = complaint.join().unwrap_or_default();
        let reason = text.lines().next().unwrap_or("failed").to_string();
        return Err(Failure { name, code: status.code(), reason }.into());
    }
    Ok(String::from_utf8_lossy(&read?).into_owned())
}

/// Is this the error of a program that is not installed?
pub fn missing(err: &anyhow::Error) -> bool {
    err.downcast_ref::<std::io::Error>()
        .is_some_and(|e| e.kind() == std::io::ErrorKind::NotFound)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sh(script: &str) -> Command {
        let mut c = Command::new("sh");
        c.args(["-c", script]);
        c
    }

    #[test]
    fn output_is_what_it_prints() {
        assert_eq!(output(&mut sh("echo hi")).unwrap(), "hi\n");
    }

    #[test]
    fn a_failure_says_why() {
        let err = output(&mut sh("echo no >&2; exit 3")).unwrap_err();
        assert_eq!(err.to_string(), "sh: no");
        assert!(!missing(&err));
    }

    #[test]
    fn a_missing_program_is_told_apart() {
        let err = output(&mut Command::new("no-such-program")).unwrap_err();
        assert!(missing(&err), "{err:?}");
    }

    #[test]
    fn a_hung_program_is_given_up() {
        let limit = Duration::from_millis(50);
        let err = output_within(&mut sh("exec sleep 30"), limit).unwrap_err();
        assert!(err.to_string().starts_with("sh: no answer"), "{err}");
    }
}
