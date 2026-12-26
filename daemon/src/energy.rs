//! Energía y bloqueo: protocolo e invariantes de `sesion/energy.py`.
//! Proceso aparte a propósito: no debe caer por un fallo de los demás módulos.

use std::io::{Read, Write};
use std::os::fd::{AsRawFd, OwnedFd};
use std::os::unix::fs::FileTypeExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Stdio};
use std::time::{Duration, Instant};

use crate::dbus::ScreenSaver;
use crate::json;
use crate::recording;
use crate::sys::{self, BootTimer, Env, Event};

const HYPRIDLE: &str = "/usr/bin/hypridle";
const HYPRLOCK: &str = "/usr/bin/hyprlock";
const HYPRCTL: &str = "/usr/bin/hyprctl";
const PACTL: &str = "/usr/bin/pactl";
const BUSCTL: &str = "/usr/bin/busctl";
const LOCK_SETTLE: Duration = Duration::from_millis(500);
const LOCK_RESTARTS: usize = 3;
const LOCK_WINDOW: Duration = Duration::from_secs(60);
/// La paleta y el fondo se generan en Python; nunca retrasan más el bloqueo.
const CONFIG_LIMIT: Duration = Duration::from_millis(1500);
const IDLE_ACTIONS: [&str; 3] = ["idle-lock", "idle-off", "idle-suspend"];
const CALLBACKS: [&str; 6] = ["idle-lock", "idle-off", "idle-suspend", "external-lock", "lock-changed", "resume"];
const LOCK_ACTIONS: [&str; 5] = ["lock", "lock-suspend", "external-lock", "idle-lock", "idle-suspend"];

pub fn known_action(action: &str) -> bool {
    ["status", "lock", "lock-suspend", "awake"].contains(&action) || CALLBACKS.contains(&action)
}

fn duration(mode: &str) -> Option<Option<f64>> {
    match mode {
        "30m" => Some(Some(1800.0)),
        "1h" => Some(Some(3600.0)),
        "until" => Some(None),
        _ => None,
    }
}

/// Efectos de la política; las pruebas los simulan.
pub trait System {
    fn inhibit(&mut self, wanted: bool) -> Result<(), String>;
    fn applied(&self) -> bool;
    fn locked(&mut self) -> Result<bool, String>;
    fn lock(&mut self) -> Result<(), String>;
    fn dpms(&mut self, on: bool) -> Result<(), String>;
    fn login(&mut self, method: &str, args: &[&str], interactive: bool) -> Result<String, String>;
    fn clock(&self) -> f64;
    fn wall(&self) -> f64;
}

pub struct Policy<S: System> {
    pub system: S,
    pub awake: bool,
    pub deadline: Option<f64>,
    expires: Option<f64>,
    pub audio: bool,
    locked: bool,
    pub pending: Option<(f64, bool)>,
    pub error: Option<String>,
}

impl<S: System> Policy<S> {
    pub fn new(system: S) -> Self {
        Self {
            system,
            awake: false,
            deadline: None,
            expires: None,
            audio: false,
            locked: false,
            pending: None,
            error: None,
        }
    }

    pub fn apply(&mut self) -> Result<(), String> {
        self.system.inhibit(self.awake || self.audio)
    }

    pub fn set_awake(&mut self, mode: &str) -> Result<(), String> {
        if mode == "off" {
            self.awake = false;
            self.deadline = None;
            self.expires = None;
        } else {
            let time = duration(mode).ok_or_else(|| format!("Duración de vigilia desconocida: {mode}"))?;
            if !self.locked {
                self.awake = true;
                self.deadline = time.map(|t| self.system.clock() + t);
                self.expires = time.map(|t| self.system.wall() + t);
            }
        }
        self.apply()
    }

    pub fn action(&mut self, action: &str, option: &str) -> Result<(), String> {
        if action == "status" {
            return Ok(());
        }
        if action == "awake" {
            self.error = None;
            self.refresh_lock()?;
            let mode = match option {
                "" if self.awake => "off",
                "" => "until",
                other => other,
            };
            return self.set_awake(mode);
        }
        if IDLE_ACTIONS.contains(&action) && (self.awake || self.audio) {
            return Ok(());
        }
        if matches!(action, "lock" | "lock-suspend" | "external-lock") {
            self.error = None;
            // Un fallo al liberar vigilia nunca impide bloquear manualmente.
            if let Err(e) = self.set_awake("off") {
                self.error = Some(e);
            }
        }
        match action {
            "lock-changed" => self.refresh_lock()?,
            "resume" => {
                self.pending = None;
                self.system.dpms(true)?;
            }
            "idle-off" => self.system.dpms(false)?,
            _ if LOCK_ACTIONS.contains(&action) => {
                self.system.lock()?;
                if matches!(action, "lock-suspend" | "idle-suspend") {
                    self.pending = Some((self.system.clock() + 4.0, action == "lock-suspend"));
                }
            }
            _ => {}
        }
        Ok(())
    }

    pub fn refresh_lock(&mut self) -> Result<(), String> {
        self.locked = self.system.locked().unwrap_or(false);
        if self.locked && self.awake {
            self.set_awake("off")?;
        }
        Ok(())
    }

    pub fn tick(&mut self) -> Result<(), String> {
        if self.deadline.is_some_and(|d| self.system.clock() >= d) {
            self.set_awake("off")?;
        }
        let Some((deadline, interactive)) = self.pending else {
            return Ok(());
        };
        self.refresh_lock()?;
        if self.system.clock() >= deadline {
            self.pending = None;
            return Err("El compositor no confirmó el bloqueo a tiempo".into());
        }
        if !self.locked {
            return Ok(());
        }
        self.pending = None;
        if !interactive && (self.awake || self.audio) {
            return Ok(());
        }
        let support = self.system.login("CanSuspend", &[], false)?;
        let challenge = interactive && support == "s \"challenge\"";
        if support != "s \"yes\"" && !challenge {
            return Err("Suspensión no disponible o sin autorización".into());
        }
        if !self.system.locked()? {
            return Err("No hay bloqueo confirmado para suspender".into());
        }
        self.system.login("SuspendWithFlags", &["t", "1"], challenge).map(drop)
    }

    pub fn status(&self) -> String {
        let applied = self.system.applied();
        format!(
            "{{\"awake\": {}, \"awake_until\": {}, \"audio\": {}, \"locked\": {}, \"error\": {}}}",
            self.awake && applied,
            json::optional_number(self.expires.filter(|_| applied)),
            self.audio && applied,
            self.locked,
            json::optional_string(self.error.as_deref()),
        )
    }
}

/// hyprlock en su propia sesión: la caída del daemon no lo arrastra.
pub struct Locker {
    env: Env,
    config: PathBuf,
    /// Script que regenera hyprlock.conf antes de cada arranque.
    prepare: Option<PathBuf>,
    process: Option<(Child, OwnedFd)>,
    restarts: Vec<Instant>,
}

impl Locker {
    pub fn new(env: Env, config: PathBuf, prepare: Option<PathBuf>) -> Self {
        Self { env, config, prepare, process: None, restarts: Vec::new() }
    }

    pub fn running(&mut self) -> bool {
        self.process.as_mut().is_some_and(|(c, _)| matches!(c.try_wait(), Ok(None)))
    }

    pub fn watched(&self) -> Option<i32> {
        self.process.as_ref().map(|(_, fd)| fd.as_raw_fd())
    }

    pub fn start(&mut self) -> Result<(), String> {
        if let Some(script) = &self.prepare {
            write_lock_config(&self.env, script);
        }
        let mut cmd = sys::command(&self.env, HYPRLOCK);
        cmd.arg("-c").arg(&self.config);
        sys::child_setup(&mut cmd, true, 0, None);
        let mut child = cmd.spawn().map_err(|e| format!("hyprlock: {e}"))?;
        match sys::wait_timeout(&mut child, LOCK_SETTLE) {
            Ok(Some(status)) => Err(format!(
                "hyprlock terminó al arrancar (código {})",
                sys::exit_code(status)
            )),
            _ => {
                let fd = sys::pidfd(child.id() as i32).map_err(|e| e.to_string())?;
                self.process = Some((child, fd));
                Ok(())
            }
        }
    }

    /// Código 0 es un desbloqueo; otro deja la sesión bloqueada sin cliente.
    pub fn check(&mut self) -> Result<(), String> {
        let Some((child, _)) = self.process.as_mut() else { return Ok(()) };
        let Ok(Some(status)) = child.try_wait() else { return Ok(()) };
        self.process = None;
        if status.success() {
            return Ok(());
        }
        let now = Instant::now();
        self.restarts.retain(|at| now.duration_since(*at) < LOCK_WINDOW);
        while self.restarts.len() < LOCK_RESTARTS {
            self.restarts.push(now);
            match self.start() {
                Ok(()) => return Ok(()),
                Err(e) => eprintln!("Relanzando hyprlock: {e}"),
            }
        }
        Err("hyprlock falla repetidamente; no se relanza más".into())
    }
}

pub fn write_lock_config(env: &Env, script: &Path) {
    let mut cmd = sys::command(env, "/usr/bin/python3");
    cmd.args(["-B", "-E", "-s"]).arg(script).arg("write-lock-config");
    let result = cmd.spawn().map_err(|e| e.to_string()).and_then(|mut child| {
        match sys::wait_timeout(&mut child, CONFIG_LIMIT) {
            Ok(Some(status)) if status.success() => Ok(()),
            Ok(Some(status)) => Err(format!("código {}", sys::exit_code(status))),
            _ => {
                sys::kill_and_wait(&mut child);
                Err("superó el plazo".into())
            }
        }
    });
    if let Err(e) = result {
        eprintln!("Bloqueo: se conserva la configuración anterior ({e})");
    }
}

fn stop_recording(env: &Env) {
    if !sys::get(env, "MNTG_RECORDER").is_empty() {
        if let Err(e) = recording::request(env, "stop", Duration::from_secs(2)) {
            eprintln!("Grabación antes del bloqueo: {e}");
        }
    }
}

fn query(env: &Env, program: &str, args: &[&str]) -> Result<String, String> {
    sys::run(
        sys::command(env, program).args(args).stderr(Stdio::null()),
        Duration::from_secs(2),
    )
    .map(|out| out.trim().to_string())
}

/// Reproducción o captura sin silenciar, incluidas aplicaciones sin ventana.
pub fn audio_streaming(rows: &str) -> Result<bool, String> {
    let parsed = json::parse(rows)?;
    let flag = |row: &json::Value, key: &str, default: bool| {
        row.get(key).and_then(|v| v.as_bool()).unwrap_or(default)
    };
    Ok(parsed
        .as_array()
        .ok_or("pactl no devolvió una lista")?
        .iter()
        .any(|row| !flag(row, "corked", true) && !flag(row, "mute", false)))
}

fn active_audio(env: &Env) -> Result<bool, String> {
    for kind in ["sink-inputs", "source-outputs"] {
        if audio_streaming(&query(env, PACTL, &["-f", "json", "list", kind])?)? {
            return Ok(true);
        }
    }
    Ok(false)
}

struct Real {
    env: Env,
    saver: ScreenSaver,
    locker: Locker,
}

impl System for Real {
    fn inhibit(&mut self, wanted: bool) -> Result<(), String> {
        self.saver.inhibit(wanted)
    }
    fn applied(&self) -> bool {
        self.saver.cookie.is_some()
    }
    fn locked(&mut self) -> Result<bool, String> {
        self.saver.locked()
    }
    fn lock(&mut self) -> Result<(), String> {
        if self.locker.running() {
            return Ok(());
        }
        stop_recording(&self.env);
        self.locker.start()
    }
    fn dpms(&mut self, on: bool) -> Result<(), String> {
        let value = if on { "on" } else { "off" };
        let expr = format!("hl.dispatch(hl.dsp.dpms({{ action = \"{value}\" }}))");
        query(&self.env, HYPRCTL, &["eval", &expr]).map(drop)
    }
    fn login(&mut self, method: &str, args: &[&str], interactive: bool) -> Result<String, String> {
        let allow = format!(
            "--allow-interactive-authorization={}",
            if interactive { "yes" } else { "no" }
        );
        let mut argv = vec![
            "--system",
            "--auto-start=no",
            &allow,
            "call",
            "org.freedesktop.login1",
            "/org/freedesktop/login1",
            "org.freedesktop.login1.Manager",
            method,
        ];
        argv.extend_from_slice(args);
        query(&self.env, BUSCTL, &argv)
    }
    fn clock(&self) -> f64 {
        sys::boottime()
    }
    fn wall(&self) -> f64 {
        sys::wall()
    }
}

/// Retira socket, estado e hijos al salir, también durante un pánico.
/// hyprlock no se detiene: la pantalla debe permanecer bloqueada.
struct Cleanup {
    endpoint: PathBuf,
    status: PathBuf,
    idle: Option<Child>,
    audio: Option<Child>,
}

impl Drop for Cleanup {
    fn drop(&mut self) {
        if let Some(mut audio) = self.audio.take() {
            sys::kill_and_wait(&mut audio);
        }
        if let Some(mut idle) = self.idle.take() {
            if matches!(idle.try_wait(), Ok(None)) {
                sys::signal_child(&idle, libc::SIGTERM);
            }
        }
        let _ = std::fs::remove_file(&self.endpoint);
        let _ = std::fs::remove_file(&self.status);
    }
}

fn respond(policy: &mut Policy<Real>, mut connection: UnixStream) {
    let limit = Some(Duration::from_millis(400));
    let _ = connection.set_read_timeout(limit);
    let _ = connection.set_write_timeout(limit);
    let mut data = [0u8; 128];
    let result = connection
        .read(&mut data)
        .map_err(|e| e.to_string())
        .and_then(|n| std::str::from_utf8(&data[..n]).map_err(|e| e.to_string()))
        .and_then(|message| {
            let (action, option) = message.split_once(' ').unwrap_or((message, ""));
            if !known_action(action) {
                return Err("Acción de energía desconocida".into());
            }
            policy.action(action, option)?;
            if action == "status" {
                return Ok(policy.status());
            }
            let error = policy.error.take();
            let response = policy.status();
            policy.error = error;
            Ok(response)
        });
    let response = result.unwrap_or_else(|e| format!("{{\"error\": {}}}", json::quote(&e)));
    let _ = connection.write_all(response.as_bytes());
}

pub fn daemon(env: Env, script: PathBuf) -> Result<i32, String> {
    let root = PathBuf::from(sys::get(&env, "XDG_RUNTIME_DIR"));
    let address = format!("unix:path={}", root.join("bus").display());
    if sys::get(&env, "MNTG_ENERGY") != "1" || sys::get(&env, "DBUS_SESSION_BUS_ADDRESS") != address {
        return Err("Energía requiere habilitación y bus de sesión activos".into());
    }
    let folder = PathBuf::from(env.get("MNTG_ENERGY_DIR").ok_or("Falta MNTG_ENERGY_DIR")?);
    let stop = Event::new().map_err(|e| e.to_string())?;
    sys::watch_signals(&stop).map_err(|e| e.to_string())?;
    let timer = BootTimer::new().map_err(|e| e.to_string())?;

    let endpoint = root.join("mntg-energy.sock");
    let status_path = root.join("mntg-energy.json");
    if let Ok(info) = std::fs::symlink_metadata(&endpoint) {
        if !info.file_type().is_socket() {
            return Err("El socket de energía está ocupado".into());
        }
        std::fs::remove_file(&endpoint).map_err(|e| e.to_string())?;
    }
    let server = UnixListener::bind(&endpoint).map_err(|e| e.to_string())?;
    let mut cleanup = Cleanup { endpoint, status: status_path.clone(), idle: None, audio: None };

    let mut cmd = sys::command(&env, HYPRIDLE);
    cmd.arg("-c").arg(folder.join("hypridle.conf"));
    sys::child_setup(&mut cmd, false, libc::SIGTERM, None);
    let child = cmd.spawn().map_err(|e| format!("hypridle: {e}"))?;
    let pid = child.id();
    let idle = cleanup.idle.insert(child);
    let idle_fd = sys::pidfd(pid as i32).map_err(|e| e.to_string())?;
    let saver = ScreenSaver::connect(pid)?;
    let locker = Locker::new(env.clone(), folder.join("hyprlock.conf"), Some(script));
    let mut policy = Policy::new(Real { env: env.clone(), saver, locker });

    let pulse = !sys::get(&env, "PULSE_SERVER").is_empty();
    let mut audio_fd = None;
    if pulse && sys::tool(&env, PACTL).exists() {
        let mut cmd = sys::command(&env, PACTL);
        cmd.arg("subscribe").stdout(Stdio::piped()).stderr(Stdio::null());
        sys::child_setup(&mut cmd, false, libc::SIGTERM, None);
        if let Ok(mut child) = cmd.spawn() {
            audio_fd = child.stdout.take();
            cleanup.audio = Some(child);
        }
    }

    let mut previous = String::new();
    let mut audio_dirty = true;
    let (mut probe, mut retry) = (0.0, 0.0);
    let save = |status: String, previous: &mut String| {
        if status != *previous {
            let temporary = status_path.with_extension("tmp");
            match sys::write_atomic(&status_path, &temporary, status.as_bytes(), 0o600) {
                Ok(()) => *previous = status,
                Err(e) => eprintln!("MNTG energía: {e}"),
            }
        }
    };

    loop {
        if let Ok(Some(status)) = idle.try_wait() {
            return Err(format!("hypridle terminó con código {}", sys::exit_code(status)));
        }
        if stop.is_set() {
            return Ok(128 + sys::received_signal());
        }
        let now = sys::boottime();
        let wanted = |p: &Policy<Real>| (p.awake || p.audio) != p.system.applied();
        let due = audio_dirty || (pulse && audio_fd.is_none() && now >= probe);
        if due || (wanted(&policy) && now >= retry) {
            if due {
                audio_dirty = false;
                probe = now + 5.0;
                if pulse {
                    policy.audio = active_audio(&env).unwrap_or(false);
                }
            }
            retry = now + 5.0;
            if let Err(e) = policy.apply() {
                policy.error = Some(e);
            }
        }
        if let Err(e) = policy.system.locker.check() {
            policy.error = Some(e);
        }
        if let Err(e) = policy.tick() {
            policy.error = Some(e);
        }
        save(policy.status(), &mut previous);

        // Sin vigilia, suspensión pendiente ni reintentos no hay ningún plazo.
        let next = [
            policy.deadline,
            policy.pending.map(|(deadline, _)| deadline.min(sys::boottime() + 0.25)),
            wanted(&policy).then_some(retry),
            (pulse && audio_fd.is_none()).then_some(probe),
        ]
        .into_iter()
        .flatten()
        .reduce(f64::min);
        timer.arm(next);

        let mut fds = vec![stop.fd(), server.as_raw_fd(), timer.fd(), idle_fd.as_raw_fd()];
        fds.push(audio_fd.as_ref().map_or(-1, AsRawFd::as_raw_fd));
        fds.push(policy.system.locker.watched().unwrap_or(-1));
        let ready = sys::poll(&fds, None).map_err(|e| e.to_string())?;
        if ready[4] {
            let mut chunk = [0u8; 4096];
            let n = audio_fd.as_mut().map_or(Ok(0), |pipe| pipe.read(&mut chunk)).unwrap_or(0);
            if n == 0 {
                audio_fd = None;
            } else {
                let text = String::from_utf8_lossy(&chunk[..n]);
                audio_dirty |= text.contains("sink-input") || text.contains("source-output");
            }
        }
        if ready[1] {
            if let Ok((connection, _)) = server.accept() {
                respond(&mut policy, connection);
                save(policy.status(), &mut previous);
            }
        }
    }
}

fn exchange(env: &Env, message: &str) -> Result<(String, json::Value), String> {
    let endpoint = Path::new(sys::get(env, "XDG_RUNTIME_DIR")).join("mntg-energy.sock");
    let mut client = UnixStream::connect(endpoint).map_err(|e| e.to_string())?;
    let limit = Some(Duration::from_secs(5));
    client.set_read_timeout(limit).map_err(|e| e.to_string())?;
    client.set_write_timeout(limit).map_err(|e| e.to_string())?;
    client.write_all(message.as_bytes()).map_err(|e| e.to_string())?;
    let mut data = [0u8; 4096];
    let n = client.read(&mut data).map_err(|e| e.to_string())?;
    let text = String::from_utf8_lossy(&data[..n]).into_owned();
    let value = json::parse(&text)?;
    value.as_object().ok_or("respuesta inválida")?;
    Ok((text, value))
}

fn lock_without_daemon(env: &Env) -> Result<(), String> {
    let folder = sys::get(env, "MNTG_ENERGY_DIR");
    if folder.is_empty() {
        return Err("Sin configuración de bloqueo de MNTG".into());
    }
    let script = sys::session_dir(env).join("energy.py");
    stop_recording(env);
    write_lock_config(env, &script);
    Locker::new(env.clone(), Path::new(folder).join("hyprlock.conf"), None).start()
}

/// Cliente `energy-call`, equivalente a `energy.py <acción>`.
pub fn call(env: &Env, action: &str, option: &str) -> Result<(), String> {
    if !known_action(action) || (!option.is_empty() && (action != "awake" || (option != "off" && duration(option).is_none()))) {
        return Err("Acción de energía desconocida".into());
    }
    let message = if option.is_empty() { action.to_string() } else { format!("{action} {option}") };
    match exchange(env, &message) {
        // Bloquear nunca depende de que el daemon siga vivo.
        Err(e) if LOCK_ACTIONS.contains(&action) => {
            eprintln!("MNTG energía: daemon sin respuesta ({e}); bloqueo directo");
            lock_without_daemon(env)?;
            if matches!(action, "lock-suspend" | "idle-suspend") {
                return Err("Bloqueado sin suspender: no hay daemon que confirme el bloqueo".into());
            }
            Ok(())
        }
        Err(e) => Err(e),
        Ok((text, value)) => {
            if action == "status" {
                println!("{text}");
                return Ok(());
            }
            match value.get("error").and_then(|v| v.as_str()) {
                Some(error) if !error.is_empty() => Err(error.to_string()),
                _ => Ok(()),
            }
        }
    }
}
