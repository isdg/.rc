//! rcd and rcctl together, in a throwaway home.

mod common;

use common::Home;
use serde_json::Value;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixListener;
use std::process::{Child, Stdio};
use std::time::{Duration, Instant};

struct Daemon(Child);

impl Daemon {
    fn start(home: &Home) -> Daemon {
        Daemon::with_pause(home, "500")
    }

    fn with_pause(home: &Home, ms: &str) -> Daemon {
        let mut rcd = home.command(env!("CARGO_BIN_EXE_rcd"));
        rcd.env("RCD_SCAN_MS", ms);
        let daemon = Daemon(rcd.spawn().unwrap());
        let start = Instant::now();
        while !home.rcctl(&["cat", "machine/os"]).status.success() {
            assert!(start.elapsed() < Duration::from_secs(20), "rcd is slow");
            std::thread::sleep(Duration::from_millis(50));
        }
        daemon
    }

    fn signal(&mut self, name: &str) {
        let pid = self.0.id().to_string();
        let mut kill = std::process::Command::new("kill");
        assert!(kill.args(["-s", name, &pid]).status().unwrap().success());
        self.0.wait().unwrap();
    }
}

impl Drop for Daemon {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).into_owned()
}

/// One agent in pane 0 of server `a`, in the state the file `state` holds.
fn agent(home: &Home, state: &str) {
    home.tmux("a", &["new-session", "-d"]);
    set(home, state);
    home.stub(
        "orchbus",
        "read state < \"$HOME/state\"
        [ \"$state\" = none ] && echo '[]' && exit
        [ \"$state\" = fail ] && echo boom >&2 && exit 1
        n=$(($(cat \"$HOME/n\" 2>/dev/null) + 1)); echo $n > \"$HOME/n\"
        mark=$([ $((n % 2)) = 0 ] && echo ◐ || echo ◑)
        echo '[{\"pane\":\"%0\",\"state\":\"'$state'\",\"agent\":\"CC\",
        \"glyph\":\"[=]\",\"window\":\"0:0\",\"dir\":\"~\",\"since\":5,
        \"topic\":\"'$mark' Work\",\"question\":\"\",\"session_id\":null}]'",
    );
}

fn set(home: &Home, state: &str) {
    std::fs::write(home.dir.join("state"), format!("{state}\n")).unwrap();
}

#[test]
fn the_socket_is_yours_and_goes_with_rcd() {
    let home = Home::new("sock");
    let down = home.rcctl(&["ls", "agent"]);
    assert!(!down.status.success());
    assert!(text(&down.stderr).contains("rcd does not answer on"));
    assert_eq!(text(&home.rcctl(&["status"]).stdout), "rcd\tnot running\n");

    let mut rcd = Daemon::start(&home);
    let dir = home.dir.join(".local/state/rcd");
    let mode = |path: &std::path::Path| {
        std::fs::metadata(path).unwrap().permissions().mode() & 0o777
    };
    assert_eq!(mode(&dir), 0o700);
    assert_eq!(mode(&dir.join("rcd.sock")), 0o600);
    let second = home.command(env!("CARGO_BIN_EXE_rcd")).output().unwrap();
    assert!(!second.status.success());
    assert!(text(&second.stderr).contains("another rcd holds"));

    rcd.signal("TERM");
    assert!(!dir.join("rcd.sock").exists());
    // killed, it leaves its socket: the next one takes the place
    let mut rcd = Daemon::start(&home);
    rcd.signal("KILL");
    assert!(dir.join("rcd.sock").exists());
    Daemon::start(&home);
}

#[test]
fn plain_http_serves_the_tree() {
    let home = Home::new("http");
    std::fs::create_dir_all(home.dir.join(".rc")).unwrap();
    std::fs::write(home.dir.join(".rc/VERSION"), "0.1.2\n").unwrap();
    home.tmux("a", &["new-session", "-d", "-s", "x y"]);
    let _rcd = Daemon::start(&home);
    let curl = |args: &[&str]| {
        let mut curl = home.command("curl");
        curl.args(["-sS", "--unix-socket"]);
        curl.arg(home.dir.join(".local/state/rcd/rcd.sock"));
        text(&curl.args(args).output().unwrap().stdout)
    };
    assert_eq!(curl(&["http://rcd/v1/box/session/a-0/name"]), "x y\n");
    assert_eq!(curl(&["http://rcd/v1/box/server/a/session_count"]), "1\n");
    let all: Value = serde_json::from_str(&curl(&["http://rcd/v1/"])).unwrap();
    assert_eq!(all["box"]["session"]["a-0"]["server"], "a");
    let list = curl(&["http://rcd/v1/session"]);
    let list: Value = serde_json::from_str(&list).unwrap();
    assert_eq!(list[0]["path"], "box/session/a-0");
    let code = ["-o", "/dev/null", "-w", "%{http_code} %header{server}"];
    let version = concat!(" rcd/", env!("RC_VERSION"));
    for (path, status) in
        [("box/session/a-9", "404"), ("pi", "404"), ("box/version", "200")]
    {
        let url = format!("http://rcd/v1/{path}");
        let got = curl(&[&code[..], &[url.as_str()]].concat());
        assert_eq!(got, format!("{status}{version}"), "{path}");
    }

    // a merge shows at the next request
    assert_eq!(curl(&["http://rcd/v1/box/version/rc"]), "0.1.2\n");
    std::fs::write(home.dir.join(".rc/VERSION"), "0.1.3\n").unwrap();
    assert_eq!(curl(&["http://rcd/v1/box/version/rc"]), "0.1.3\n");
}

#[test]
fn watch_tells_changes_and_nothing_else() {
    let home = Home::new("watch");
    agent(&home, "idle");
    let _rcd = Daemon::start(&home);
    let mut watch = home.command(env!("CARGO_BIN_EXE_rcctl"));
    let watch = watch.args(["watch", "box/agent"]).stdout(Stdio::piped());
    let mut watch = Daemon(watch.spawn().unwrap());
    let mut lines = BufReader::new(watch.0.stdout.take().unwrap()).lines();
    // two scans in which only the title's mark moves
    std::thread::sleep(Duration::from_millis(1700));
    set(&home, "running");
    let line = lines.next().unwrap().unwrap();
    assert_eq!(line, "changed  box/agent/a-0  state: idle -> running");
    home.tmux("a", &["kill-server"]);
    let line = lines.next().unwrap().unwrap();
    assert_eq!(line, "removed  box/agent/a-0");
}

#[test]
fn wait_ends_when_the_agent_stops_running() {
    let home = Home::new("wait");
    agent(&home, "none");
    let _rcd = Daemon::start(&home);
    let wait = |args: &[&str]| {
        let mut wait = home.command(env!("CARGO_BIN_EXE_rcctl"));
        wait.args([&["wait", "agent/a-0"], args].concat());
        wait.stdout(Stdio::piped()).stderr(Stdio::piped()).spawn().unwrap()
    };
    // started before the agent shows
    let stops = wait(&["--not", "running"]);
    let late = wait(&["idle", "--timeout", "2s"]);
    set(&home, "running");
    std::thread::sleep(Duration::from_millis(2300));
    let late = late.wait_with_output().unwrap();
    assert_eq!(late.status.code(), Some(124), "{}", text(&late.stderr));
    set(&home, "approve");
    let stops = stops.wait_with_output().unwrap();
    assert_eq!(text(&stops.stdout), "approve\n", "{}", text(&stops.stderr));

    let gone = wait(&["idle"]);
    std::thread::sleep(Duration::from_secs(1));
    home.tmux("a", &["kill-server"]);
    let gone = gone.wait_with_output().unwrap();
    assert_eq!(gone.status.code(), Some(1));
    assert_eq!(text(&gone.stderr), "rcctl: box/agent/a-0: gone\n");
}

#[test]
fn an_agent_that_cannot_be_read_has_not_stopped() {
    let home = Home::new("unread");
    agent(&home, "unknown");
    let _rcd = Daemon::start(&home);
    let args = ["wait", "agent/a-0", "--not", "running", "--timeout", "2s"];
    let done = home.rcctl(&args);
    assert_eq!(done.status.code(), Some(124), "{}", text(&done.stdout));
    let said = text(&done.stderr);
    assert!(said.ends_with("gave up after 2s, state is unknown\n"), "{said}");
}

#[test]
fn an_agent_that_waited_before_rcd_is_announced_once() {
    let home = Home::new("told");
    agent(&home, "approve");
    let _rcd = Daemon::start(&home);
    std::thread::sleep(Duration::from_secs(3));
    let told = std::fs::read_to_string(home.dir.join("told")).unwrap();
    assert_eq!(told.matches("Work waits for you").count(), 1, "{told}");
}

#[test]
fn an_rcd_that_fell_behind_does_not_pass_for_current() {
    let home = Home::new("late");
    let dir = home.dir.join(".local/state/rcd");
    std::fs::create_dir_all(&dir).unwrap();
    let socket = UnixListener::bind(dir.join("rcd.sock")).unwrap();
    let answers = |age: &'static str, args: &[&str], times: usize| {
        std::thread::scope(|s| {
            s.spawn(|| {
                for _ in 0..times {
                    let (mut io, _) = socket.accept().unwrap();
                    let lines = BufReader::new(io.try_clone().unwrap()).lines();
                    lines.map_while(Result::ok).find(|l| l.is_empty());
                    let version = env!("RC_VERSION");
                    let head = format!("server: rcd/{version}\r\nage: {age}");
                    let length = "content-length: 2\r\nconnection: close";
                    let ok = "HTTP/1.1 200 OK";
                    write!(io, "{ok}\r\n{head}\r\n{length}\r\n\r\n[]").unwrap();
                }
            });
            home.rcctl(args)
        })
    };
    let said = answers("300", &["ls", "agent"], 1);
    assert_eq!(text(&said.stderr), "rcctl: from 5m ago, rcd is behind\n");
    let said = answers("300", &["status"], 3);
    assert_eq!(text(&said.stdout), "rcd\tfrom 5m ago, rcd is behind\n");
    let said = answers("60", &["ls", "agent"], 1);
    assert_eq!(text(&said.stderr), "", "a slow kind is no late one");
}

#[test]
fn watch_reads_a_path_as_ls_does() {
    let home = Home::new("paths");
    agent(&home, "idle");
    let _rcd = Daemon::start(&home);
    for (path, count) in
        [("", 6), ("agent", 1), ("agent/a-0", 1), ("box/agent", 1)]
    {
        let mut watch = home.command(env!("CARGO_BIN_EXE_rcctl"));
        watch.args(["watch", path, "-o", "json"]).stdout(Stdio::piped());
        let mut watch = Daemon(watch.spawn().unwrap());
        let lines = BufReader::new(watch.0.stdout.take().unwrap()).lines();
        let first = lines.map(|l| l.unwrap());
        let first = first.take_while(|l| !l.contains("ready")).count();
        assert!(first >= count, "{path}: {first}");
    }
    for path in ["nonsense", "box/agnet", "pi/agent"] {
        let out = home.rcctl(&["watch", path]);
        assert!(!out.status.success(), "{path}");
        assert!(text(&out.stderr).contains("no such"), "{path}");
    }
}

#[test]
fn a_scan_that_fails_once_is_not_the_end() {
    let home = Home::new("once");
    agent(&home, "running");
    let _rcd = Daemon::start(&home);
    let mut wait = home.command(env!("CARGO_BIN_EXE_rcctl"));
    wait.args(["wait", "agent/a-0", "idle", "--timeout", "20s"]);
    let wait = wait.stdout(Stdio::piped()).stderr(Stdio::piped());
    let wait = wait.spawn().unwrap();
    std::thread::sleep(Duration::from_millis(700));
    set(&home, "fail");
    std::thread::sleep(Duration::from_millis(1300));
    let agents = home.rcctl(&["ls", "agent"]);
    let shown = text(&agents.stdout);
    assert!(shown.contains("orchbus: boom"), "{shown}");
    assert!(shown.contains("a-0  "), "what was known stays: {shown}");
    set(&home, "idle");
    let done = wait.wait_with_output().unwrap();
    assert_eq!(text(&done.stdout), "idle\n", "{}", text(&done.stderr));
}

#[test]
fn wait_notices_what_left_while_rcd_was_away() {
    let home = Home::new("away");
    agent(&home, "running");
    let mut rcd = Daemon::start(&home);
    let mut wait = home.command(env!("CARGO_BIN_EXE_rcctl"));
    wait.args(["wait", "agent/a-0", "idle", "--timeout", "20s"])
        .stderr(Stdio::piped());
    let wait = wait.spawn().unwrap();
    std::thread::sleep(Duration::from_millis(700));
    rcd.signal("TERM");
    set(&home, "none");
    let _rcd = Daemon::start(&home);
    let done = wait.wait_with_output().unwrap();
    assert_eq!(done.status.code(), Some(1));
    assert_eq!(text(&done.stderr), "rcctl: box/agent/a-0: gone\n");
}

#[test]
fn a_crashed_agent_is_gone_though_its_pane_stays() {
    let home = Home::new("crash");
    agent(&home, "running");
    home.tmux("a", &["set-option", "-g", "remain-on-exit", "on"]);
    let _rcd = Daemon::start(&home);
    let mut wait = home.command(env!("CARGO_BIN_EXE_rcctl"));
    wait.args(["wait", "agent/a-0", "--not", "running", "--timeout", "20s"]);
    let wait = wait.stderr(Stdio::piped()).spawn().unwrap();
    std::thread::sleep(Duration::from_millis(700));
    home.tmux("a", &["respawn-pane", "-k", "-t", "%0", "exit 1"]);
    let done = wait.wait_with_output().unwrap();
    assert_eq!(done.status.code(), Some(1));
    assert_eq!(text(&done.stderr), "rcctl: box/agent/a-0: gone\n");
}

#[test]
fn a_scan_asked_for_is_not_time_gone_by() {
    let home = Home::new("fresh");
    agent(&home, "idle");
    let _rcd = Daemon::with_pause(&home, "2000");
    let mut wait = home.command(env!("CARGO_BIN_EXE_rcctl"));
    wait.args(["wait", "agent/a-0", "--not", "running", "--timeout", "5s"]);
    let wait = wait.stdout(Stdio::piped()).stderr(Stdio::piped());
    let wait = wait.spawn().unwrap();
    std::thread::sleep(Duration::from_millis(200));
    for _ in 0..3 {
        home.rcctl(&["ls", "agent", "--fresh"]);
    }
    set(&home, "running");
    let done = wait.wait_with_output().unwrap();
    assert_eq!(done.status.code(), Some(124), "{}", text(&done.stdout));
}

#[test]
fn a_value_must_hold_for_a_second_scan() {
    let home = Home::new("twice");
    agent(&home, "idle");
    let _rcd = Daemon::with_pause(&home, "1000");
    let start = Instant::now();
    let done = home.rcctl(&["wait", "agent/a-0", "idle", "--timeout", "9s"]);
    assert_eq!(text(&done.stdout), "idle\n");
    assert!(
        start.elapsed() > Duration::from_millis(990),
        "one scan is not two"
    );
}
