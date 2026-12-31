//! The wall: one window that shows several games (docs/wall.md, host/wall). The launcher starts it,
//! tells its games where it is, and starts a game again when the player asks for that there.
//!
//! Only the Mac client carries it. The launcher writes commands to its stdin and reads "restart
//! <account>" and "closed" from its stdout. It outlives the launcher, as the games do.

use crate::game::{self, Running};
use serde::Serialize;
use std::fs::File;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::{ChildStdin, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter};

/// A wall that crashes sooner than this is not opened again by itself.
const SETTLED: Duration = Duration::from_secs(10);

#[derive(Default)]
pub struct Wall {
    open: Mutex<Option<Open>>,
    /// the last one opened: its program and where it logs
    last: Mutex<Option<(PathBuf, PathBuf)>>,
}

struct Open {
    id: u32,
    input: ChildStdin,
}

/// What the home screen shows of it.
#[derive(Serialize, Clone, Default, Debug, PartialEq)]
pub struct State {
    pub open: bool,
    /// games are running that would show in it
    pub games: bool,
}

/// The wall beside a client, when that client has one.
pub fn program(host: &Path) -> Option<PathBuf> {
    Some(host.with_file_name("wall")).filter(|p| cfg!(target_os = "macos") && p.is_file())
}

/// Each run of the launcher has its own wall: one that an earlier run left open listens to nobody.
fn name() -> String {
    format!("launcher{}", std::process::id())
}

/// FFXI_WALL for an account's game.
pub fn place(account_id: &str) -> String {
    format!("{}:{account_id}", name())
}

impl Wall {
    pub fn is_open(&self) -> bool {
        self.open.lock().unwrap().is_some()
    }

    fn tell(&self, command: &str) {
        if let Some(wall) = self.open.lock().unwrap().as_mut() {
            let _ = writeln!(wall.input, "{command}");
        }
    }

    /// The account's game is about to be stopped, which is no crash.
    pub fn closing(&self, account_id: &str) {
        self.tell(&format!("closing {account_id}"));
    }

    /// The game a tile asked for does not come.
    pub fn failed(&self, account_id: &str) {
        self.tell(&format!("failed {account_id}"));
    }

    /// No game runs any more: the wall ends unless a crashed one is still on it.
    pub fn idle(&self) {
        self.tell("idle");
    }
}

/// Opens the wall unless it is open.
pub fn open(app: &AppHandle, running: &Arc<Running>, program: &Path, log: &Path) -> Result<(), String> {
    let mut open = running.wall.open.lock().unwrap();
    if open.is_some() {
        return Ok(());
    }
    let mut child = Command::new(program)
        .args(["--name", &name(), "--launcher"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(File::create(log).map_or_else(|_| Stdio::null(), Stdio::from))
        .spawn()
        .map_err(|e| format!("Cannot start {}: {e}", program.display()))?;
    let id = child.id();
    let output = child.stdout.take().unwrap();
    *open = Some(Open { id, input: child.stdin.take().unwrap() });
    *running.wall.last.lock().unwrap() = Some((program.into(), log.into()));
    drop(open);
    changed(app, running);

    let (app, running) = (app.clone(), running.clone());
    thread::spawn(move || {
        let started = Instant::now();
        for line in BufReader::new(output).lines().map_while(Result::ok) {
            if let Some(account_id) = restart_wanted(&line) {
                let _ = app.emit("wall-restart", account_id);
            } else if line == "closed" {
                game::stop_on_wall(&running);
                let _ = app.emit("wall-closed", ());
            }
        }
        let crashed = child.wait().is_ok_and(|s| game::crashed(&s));
        {
            let mut open = running.wall.open.lock().unwrap();
            if open.as_ref().is_some_and(|w| w.id == id) {
                *open = None;
            }
        }
        // the games wait a while for a new one before they open windows of their own
        if crashed && started.elapsed() > SETTLED && running.on_wall() {
            let _ = reopen(&app, &running);
        }
        if !running.wall.is_open() && !game::is_running(&running) {
            game::show_window(&app, true);
        }
        changed(&app, &running);
    });
    Ok(())
}

/// Opens the wall again for the games that belong on it.
pub fn reopen(app: &AppHandle, running: &Arc<Running>) -> Result<(), String> {
    let last = running.wall.last.lock().unwrap().clone();
    let (program, log) = last.ok_or("No game was started for the shared window.")?;
    open(app, running, &program, &log)
}

fn restart_wanted(line: &str) -> Option<&str> {
    line.strip_prefix("restart ").filter(|id| !id.is_empty())
}

pub fn state(running: &Running) -> State {
    State { open: running.wall.is_open(), games: running.on_wall() }
}

/// Tells the home screen.
pub fn changed(app: &AppHandle, running: &Running) {
    let _ = app.emit("wall-state", state(running));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_only_the_restart_lines() {
        assert_eq!(restart_wanted("restart acct-1"), Some("acct-1"));
        assert_eq!(restart_wanted("restart "), None);
        assert_eq!(restart_wanted("[wall] acct-1 joined"), None);
    }

    #[test]
    fn a_place_names_this_run_and_the_account() {
        assert_eq!(place("acct-1"), format!("launcher{}:acct-1", std::process::id()));
    }

    #[test]
    fn only_a_client_with_a_wall_has_one() {
        let dir = std::env::temp_dir().join(format!("xi-wall-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let host = dir.join("host64");
        assert_eq!(program(&host), None);
        std::fs::write(dir.join("wall"), "").unwrap();
        assert_eq!(program(&host).is_some(), cfg!(target_os = "macos"));
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
