//! monitor-watch: eventos de Hyprland por .socket2.sock, sin sondeo.

use std::io::Read;
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::time::{Duration, Instant};

use crate::json;
use crate::sys::{self, Env, Event};

const COOLDOWN: Duration = Duration::from_secs(15);
const MAX_TRIES: u32 = 3;

#[derive(Default)]
struct MonitorState {
    last_sig: Vec<String>,
    tries: u32,
    gave_up: bool,
    last_reload: Option<Instant>,
    stuck: bool,
}

impl MonitorState {
    fn check(&mut self, env: &Env) -> Result<(), String> {
        let hyprctl = |args: &[&str]| {
            sys::run(sys::command(env, "/usr/bin/hyprctl").args(args), Duration::from_secs(3))
        };
        let parsed = json::parse(&hyprctl(&["-j", "monitors"])?)?;
        let monitors = parsed.as_array().ok_or("monitors is not array")?;

        let mut names: Vec<String> = monitors
            .iter()
            .filter_map(|m| m.get("name")?.as_str().map(String::from))
            .collect();
        names.sort();
        if names != self.last_sig {
            self.last_sig = names;
            self.tries = 0;
            self.gave_up = false;
            self.last_reload = None;
        }

        let stuck: Vec<String> = monitors
            .iter()
            .filter(|m| !m.get("disabled").and_then(|v| v.as_bool()).unwrap_or(false))
            .filter(|m| {
                m.get("width").and_then(|v| v.as_i64()) == Some(0)
                    || m.get("height").and_then(|v| v.as_i64()) == Some(0)
            })
            .map(|m| m.get("name").and_then(|v| v.as_str()).unwrap_or("?").to_string())
            .collect();
        self.stuck = !stuck.is_empty();
        if stuck.is_empty() || self.gave_up || self.retry_in().is_some_and(|d| !d.is_zero()) {
            return Ok(());
        }
        if self.tries >= MAX_TRIES {
            self.gave_up = true;
            println!("0x0 persiste en {stuck:?}, backoff hasta replug");
            return Ok(());
        }
        self.tries += 1;
        self.last_reload = Some(Instant::now());
        println!("0x0 detectado en {stuck:?}, reload ({}/{MAX_TRIES})", self.tries);
        hyprctl(&["reload"]).map(drop)
    }

    fn retry_in(&self) -> Option<Duration> {
        self.last_reload.map(|at| COOLDOWN.saturating_sub(at.elapsed()))
    }

    /// Plazo del siguiente reintento; solo existe mientras haya una salida atascada.
    fn timer(&self) -> Option<Duration> {
        (self.stuck && !self.gave_up).then(|| self.retry_in().unwrap_or(COOLDOWN).max(Duration::from_secs(1)))
    }

    fn step(&mut self, env: &Env) {
        if let Err(e) = self.check(env) {
            eprintln!("monitor-watch: {e}");
        }
    }
}

pub fn is_monitor_event(line: &str) -> bool {
    line.starts_with("monitoradded")
        || line.starts_with("monitorremoved")
        || line.starts_with("configreloaded")
}

pub fn run(env: &Env, stop: &Event, once: bool) -> Result<(), String> {
    let mut state = MonitorState::default();
    state.step(env);
    if once {
        return Ok(());
    }
    let path = format!(
        "{}/hypr/{}/.socket2.sock",
        sys::get(env, "XDG_RUNTIME_DIR"),
        sys::get(env, "HYPRLAND_INSTANCE_SIGNATURE")
    );
    while !stop.is_set() {
        let Ok(mut stream) = UnixStream::connect(&path) else {
            if stop.wait(state.timer().unwrap_or(Duration::from_secs(4)).min(Duration::from_secs(4))) {
                break;
            }
            if state.stuck {
                state.step(env);
            }
            continue;
        };
        let mut pending = Vec::new();
        let mut chunk = [0u8; 4096];
        loop {
            let ready = sys::poll(&[stop.fd(), stream.as_raw_fd()], state.timer())
                .map_err(|e| e.to_string())?;
            if ready[0] {
                return Ok(());
            }
            if !ready[1] {
                state.step(env);
                continue;
            }
            let n = match stream.read(&mut chunk) {
                Ok(0) | Err(_) => break,
                Ok(n) => n,
            };
            pending.extend_from_slice(&chunk[..n]);
            let mut relevant = false;
            while let Some(end) = pending.iter().position(|&b| b == b'\n') {
                relevant |= is_monitor_event(&String::from_utf8_lossy(&pending[..end]));
                pending.drain(..=end);
            }
            if pending.len() > 1 << 16 {
                pending.clear();
            }
            if relevant {
                state.step(env);
            }
        }
        if stop.wait(Duration::from_secs(1)) {
            break;
        }
    }
    Ok(())
}
