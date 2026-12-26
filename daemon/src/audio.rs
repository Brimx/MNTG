//! audio-inhibit: etiqueta ventanas con audio activo a partir de `pactl subscribe`.

use std::collections::{HashMap, HashSet};
use std::io::Read;
use std::os::fd::AsRawFd;
use std::process::Stdio;
use std::time::{Duration, Instant};

use crate::json;
use crate::sys::{self, Env, Event};

const THROTTLE: Duration = Duration::from_millis(120);
const IGNORED_BINARIES: &[&str] = &[
    "pipewire",
    "wireplumber",
    "pulseaudio",
    "pipewire-pulse",
    "speech-dispatcher",
    "mpris-proxy",
];

fn pactl(env: &Env, args: &[&str]) -> Result<String, String> {
    sys::run(sys::command(env, "/usr/bin/pactl").args(args), Duration::from_secs(4))
}

fn hyprctl(env: &Env, args: &[&str]) -> Result<String, String> {
    sys::run(sys::command(env, "/usr/bin/hyprctl").args(args), Duration::from_secs(4))
}

pub fn is_ruled_class(class: &str) -> bool {
    let c = class.to_ascii_lowercase();
    matches!(
        c.as_str(),
        "mpv"
            | "celluloid"
            | "io.github.celluloid_player.celluloid"
            | "com.stremio.stremio"
            | "stremio"
            | "steam_proton"
            | "com.usebottles.bottles"
            | "bottles"
    ) || c.starts_with("wine")
        || c.starts_with("proton")
        || c.ends_with(".exe")
}

pub fn is_valid_address(addr: &str) -> bool {
    let hex = addr.strip_prefix("0x").unwrap_or(addr);
    !hex.is_empty() && hex.bytes().all(|b| b.is_ascii_hexdigit())
}

fn active_audio_pids(env: &Env) -> Result<HashSet<i64>, String> {
    let mut pids = HashSet::new();
    for kind in ["sink-inputs", "source-outputs"] {
        let raw = pactl(env, &["-f", "json", "list", kind])?;
        let parsed = json::parse(&raw)?;
        let Some(rows) = parsed.as_array() else {
            continue;
        };
        for row in rows {
            let corked = row.get("corked").and_then(|v| v.as_bool()).unwrap_or(true);
            if corked {
                continue;
            }
            let props = row.get("properties");
            let binary = props
                .and_then(|p| p.get("application.process.binary"))
                .and_then(|v| v.as_str())
                .unwrap_or("");
            if IGNORED_BINARIES.contains(&binary) {
                continue;
            }
            if let Some(pid) = props
                .and_then(|p| p.get("application.process.id"))
                .and_then(|v| v.as_i64())
            {
                if pid > 0 {
                    pids.insert(pid);
                }
            }
        }
    }
    Ok(pids)
}

fn ancestor_pids(mut pid: i64) -> Vec<i64> {
    let mut chain = Vec::with_capacity(6);
    for _ in 0..8 {
        if pid <= 1 {
            break;
        }
        chain.push(pid);
        let path = format!("/proc/{pid}/stat");
        let Ok(content) = std::fs::read_to_string(path) else {
            break;
        };
        let Some(rparen) = content.rfind(')') else {
            break;
        };
        let rest = content[rparen + 1..].trim_start();
        let mut parts = rest.split_whitespace();
        let _state = parts.next();
        let Some(ppid_str) = parts.next() else {
            break;
        };
        let Ok(ppid) = ppid_str.parse::<i64>() else {
            break;
        };
        if ppid == pid {
            break;
        }
        pid = ppid;
    }
    chain
}

fn sync_audio_inhibit(env: &Env, tagged: &mut HashMap<String, String>) -> Result<(), String> {
    let audio_pids = active_audio_pids(env)?;
    let mut expanded_pids = HashSet::new();
    for &p in &audio_pids {
        for anc in ancestor_pids(p) {
            expanded_pids.insert(anc);
        }
    }

    let raw = hyprctl(env, &["clients", "-j"])?;
    let parsed = json::parse(&raw)?;
    let clients = parsed.as_array().ok_or("clients is not array")?;

    let mut wanted: HashMap<String, String> = HashMap::new();
    for client in clients {
        let Some(addr) = client.get("address").and_then(|v| v.as_str()) else {
            continue;
        };
        if !is_valid_address(addr) {
            continue;
        }
        let class = client.get("class").and_then(|v| v.as_str()).unwrap_or("");
        if is_ruled_class(class) {
            continue;
        }
        let pid = client.get("pid").and_then(|v| v.as_i64()).unwrap_or(0);
        if pid > 0 && expanded_pids.contains(&pid) {
            wanted.insert(addr.to_string(), class.to_string());
        }
    }

    for (addr, class) in &wanted {
        if !tagged.contains_key(addr) {
            let expr = format!(
                "hl.dispatch(hl.dsp.window.tag({{ tag = \"+audio_active\", window = \"address:{addr}\" }}))"
            );
            if hyprctl(env, &["eval", &expr]).is_ok() {
                println!("inhibit {class}: {addr}");
                tagged.insert(addr.clone(), class.clone());
            }
        }
    }

    let to_release: Vec<(String, String)> = tagged
        .iter()
        .filter(|(addr, _)| !wanted.contains_key(*addr))
        .map(|(a, c)| (a.clone(), c.clone()))
        .collect();

    for (addr, class) in to_release {
        let expr = format!(
            "hl.dispatch(hl.dsp.window.tag({{ tag = \"-audio_active\", window = \"address:{addr}\" }}))"
        );
        let _ = hyprctl(env, &["eval", &expr]);
        println!("release {class}: {addr}");
        tagged.remove(&addr);
    }

    Ok(())
}

pub fn is_audio_stream_event(line: &str) -> bool {
    line.contains("sink-input") || line.contains("source-output")
}

fn sync(env: &Env, tagged: &mut HashMap<String, String>) {
    if let Err(e) = sync_audio_inhibit(env, tagged) {
        eprintln!("audio-inhibit: {e}");
    }
}

pub fn run(env: &Env, stop: &Event, once: bool) -> Result<(), String> {
    let mut tagged: HashMap<String, String> = HashMap::new();
    sync(env, &mut tagged);
    if once {
        return Ok(());
    }
    while !stop.is_set() {
        let mut cmd = sys::command(env, "/usr/bin/pactl");
        cmd.arg("subscribe").stdout(Stdio::piped()).stderr(Stdio::null());
        sys::child_setup(&mut cmd, false, libc::SIGTERM, None);
        match cmd.spawn() {
            Ok(mut proc) => {
                let mut pipe = proc.stdout.take().expect("stdout en tubería");
                let mut chunk = [0u8; 4096];
                let mut last_sync: Option<Instant> = None;
                let mut dirty = false;
                loop {
                    // Los eventos en ráfaga se agrupan sin perder el estado final.
                    let timeout = dirty.then(|| {
                        last_sync.map_or(Duration::ZERO, |at| THROTTLE.saturating_sub(at.elapsed()))
                    });
                    let Ok(ready) = sys::poll(&[stop.fd(), pipe.as_raw_fd()], timeout) else { break };
                    if ready[0] {
                        break;
                    }
                    if ready[1] {
                        match pipe.read(&mut chunk) {
                            Ok(0) | Err(_) => break,
                            Ok(n) => dirty |= is_audio_stream_event(&String::from_utf8_lossy(&chunk[..n])),
                        }
                    }
                    if dirty && last_sync.is_none_or(|at| at.elapsed() >= THROTTLE) {
                        dirty = false;
                        sync(env, &mut tagged);
                        last_sync = Some(Instant::now());
                    }
                }
                sys::kill_and_wait(&mut proc);
            }
            Err(e) => eprintln!("audio-inhibit: pactl subscribe: {e}"),
        }
        if stop.wait(Duration::from_secs(2)) {
            break;
        }
    }
    Ok(())
}
