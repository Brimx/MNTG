mod json;

use std::collections::{HashMap, HashSet};
use std::env;
use std::io::{BufRead, BufReader};
use std::os::unix::net::UnixStream;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

const HYPRCTL: &str = "/usr/bin/hyprctl";
const PACTL: &str = "/usr/bin/pactl";
const COOLDOWN_SEC: u64 = 15;
const MAX_TRIES: u32 = 3;

const IGNORED_BINARIES: &[&str] = &[
    "pipewire",
    "wireplumber",
    "pulseaudio",
    "pipewire-pulse",
    "speech-dispatcher",
    "mpris-proxy",
];

fn run_cmd(bin: &str, args: &[&str]) -> Result<String, String> {
    let out = Command::new(bin)
        .args(args)
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("{bin}: {e}"))?;
    if !out.status.success() {
        return Err(format!("{bin} exited with {}", out.status));
    }
    String::from_utf8(out.stdout).map_err(|e| format!("{bin} utf8: {e}"))
}

// ============================================================================
// monitor-watch: event-driven over Hyprland .socket2.sock (zero polling)
// ============================================================================

struct MonitorState {
    last_sig: Vec<String>,
    tries: u32,
    last_reload: Option<Instant>,
}

impl MonitorState {
    fn new() -> Self {
        Self {
            last_sig: Vec::new(),
            tries: 0,
            last_reload: None,
        }
    }

    fn check(&mut self) -> Result<(), String> {
        let raw = run_cmd(HYPRCTL, &["-j", "monitors"])?;
        let parsed = json::parse(&raw)?;
        let monitors = parsed.as_array().ok_or("monitors is not array")?;

        let mut names: Vec<String> = monitors
            .iter()
            .filter_map(|m| m.get("name")?.as_str().map(String::from))
            .collect();
        names.sort();

        if names != self.last_sig {
            self.last_sig = names;
            self.tries = 0;
            self.last_reload = None;
        }

        let stuck: Vec<String> = monitors
            .iter()
            .filter(|m| !m.get("disabled").and_then(|v| v.as_bool()).unwrap_or(false))
            .filter(|m| {
                let w = m.get("width").and_then(|v| v.as_i64()).unwrap_or(0);
                let h = m.get("height").and_then(|v| v.as_i64()).unwrap_or(0);
                w == 0 || h == 0
            })
            .filter_map(|m| m.get("name")?.as_str().map(String::from))
            .collect();

        if stuck.is_empty() {
            self.tries = 0;
            return Ok(());
        }

        if let Some(prev) = self.last_reload {
            if prev.elapsed() < Duration::from_secs(COOLDOWN_SEC) {
                return Ok(());
            }
        }

        if self.tries >= MAX_TRIES {
            println!("0x0 persiste en {:?}, backoff hasta replug", stuck);
            self.last_reload = Some(Instant::now());
            return Ok(());
        }

        self.tries += 1;
        self.last_reload = Some(Instant::now());
        println!("0x0 detectado en {:?}, reload ({}/{})", stuck, self.tries, MAX_TRIES);
        let _ = run_cmd(HYPRCTL, &["reload"]);
        Ok(())
    }
}

fn is_monitor_event(line: &str) -> bool {
    line.starts_with("monitoradded")
        || line.starts_with("monitorremoved")
        || line.starts_with("configreloaded")
}

fn run_monitor_watch(once: bool) {
    let mut state = MonitorState::new();
    if let Err(e) = state.check() {
        eprintln!("monitor-watch: {e}");
    }
    if once {
        return;
    }

    loop {
        let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_default();
        let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default();
        let sock_path = format!("{runtime}/hypr/{sig}/.socket2.sock");
        match UnixStream::connect(&sock_path) {
            Ok(stream) => {
                let mut reader = BufReader::new(stream);
                let mut line = String::new();
                loop {
                    line.clear();
                    match reader.read_line(&mut line) {
                        Ok(0) => break, // EOF -> reconnect
                        Ok(_) => {
                            if is_monitor_event(&line) {
                                if let Err(e) = state.check() {
                                    eprintln!("monitor-watch: {e}");
                                }
                            }
                        }
                        Err(e) => {
                            eprintln!("monitor-watch: {e}");
                            break;
                        }
                    }
                }
            }
            Err(_) => {
                thread::sleep(Duration::from_secs(3));
            }
        }
        thread::sleep(Duration::from_secs(1));
    }
}

// ============================================================================
// audio-inhibit: event-driven over `pactl subscribe` (zero 2s polling)
// ============================================================================

fn is_ruled_class(class: &str) -> bool {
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

fn is_valid_address(addr: &str) -> bool {
    let hex = addr.strip_prefix("0x").unwrap_or(addr);
    !hex.is_empty() && hex.bytes().all(|b| b.is_ascii_hexdigit())
}

fn active_audio_pids() -> Result<HashSet<i64>, String> {
    let mut pids = HashSet::new();
    for kind in ["sink-inputs", "source-outputs"] {
        let raw = run_cmd(PACTL, &["-f", "json", "list", kind])?;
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

fn sync_audio_inhibit(tagged: &mut HashMap<String, String>) -> Result<(), String> {
    let audio_pids = active_audio_pids()?;
    let mut expanded_pids = HashSet::new();
    for &p in &audio_pids {
        for anc in ancestor_pids(p) {
            expanded_pids.insert(anc);
        }
    }

    let raw = run_cmd(HYPRCTL, &["clients", "-j"])?;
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
            if run_cmd(HYPRCTL, &["eval", &expr]).is_ok() {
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
        let _ = run_cmd(HYPRCTL, &["eval", &expr]);
        println!("release {class}: {addr}");
        tagged.remove(&addr);
    }

    Ok(())
}

fn is_audio_stream_event(line: &str) -> bool {
    line.contains("sink-input") || line.contains("source-output")
}

fn run_audio_inhibit(once: bool) {
    let mut tagged: HashMap<String, String> = HashMap::new();
    if let Err(e) = sync_audio_inhibit(&mut tagged) {
        eprintln!("audio-inhibit: {e}");
    }
    if once {
        return;
    }

    loop {
        let child = Command::new(PACTL)
            .arg("subscribe")
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn();
        match child {
            Ok(mut proc) => {
                if let Some(stdout) = proc.stdout.take() {
                    let mut reader = BufReader::new(stdout);
                    let mut line = String::new();
                    let mut last_sync = Instant::now() - Duration::from_secs(1);
                    loop {
                        line.clear();
                        match reader.read_line(&mut line) {
                            Ok(0) => break,
                            Ok(_) => {
                                if is_audio_stream_event(&line)
                                    && last_sync.elapsed() >= Duration::from_millis(120)
                                {
                                    last_sync = Instant::now();
                                    if let Err(e) = sync_audio_inhibit(&mut tagged) {
                                        eprintln!("audio-inhibit: {e}");
                                    }
                                }
                            }
                            Err(_) => break,
                        }
                    }
                }
                let _ = proc.kill();
                let _ = proc.wait();
            }
            Err(e) => {
                eprintln!("audio-inhibit: pactl subscribe: {e}");
            }
        }
        thread::sleep(Duration::from_secs(2));
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let once = args.iter().any(|a| a == "--once");
    match args.first().map(|s| s.as_str()) {
        Some("monitor-watch") => run_monitor_watch(once),
        Some("audio-inhibit") => run_audio_inhibit(once),
        Some("session") => {
            let t1 = thread::spawn(move || run_monitor_watch(once));
            let t2 = thread::spawn(move || run_audio_inhibit(once));
            let _ = t1.join();
            let _ = t2.join();
        }
        _ => {
            eprintln!("Uso: mntg-daemon <monitor-watch|audio-inhibit|session> [--once]");
            std::process::exit(2);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_monitor_and_audio_json() {
        let v = json::parse(r#"[{"name":"eDP-1","width":1920,"height":1200,"disabled":false}]"#).unwrap();
        let arr = v.as_array().unwrap();
        assert_eq!(arr[0].get("name").unwrap().as_str().unwrap(), "eDP-1");
        assert_eq!(arr[0].get("width").unwrap().as_i64().unwrap(), 1920);
        assert_eq!(arr[0].get("disabled").unwrap().as_bool().unwrap(), false);
    }

    #[test]
    fn filters_ruled_classes_and_addresses() {
        assert!(is_ruled_class("mpv"));
        assert!(is_ruled_class("sekiro.exe"));
        assert!(is_ruled_class("Proton-Experimental"));
        assert!(!is_ruled_class("firefox"));
        assert!(is_valid_address("0x55ef05b4f850"));
        assert!(!is_valid_address("0x123; rm -rf /"));
    }

    #[test]
    fn detects_relevant_events() {
        assert!(is_monitor_event("monitoradded>>HDMI-A-1\n"));
        assert!(!is_monitor_event("workspace>>2\n"));
        assert!(is_audio_stream_event("Event 'new' on sink-input #42\n"));
        assert!(!is_audio_stream_event("Event 'change' on card #1\n"));
    }
}
