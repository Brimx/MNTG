//! Controlador de grabación: protocolo, estados y archivos de `sesion/recording.py`.
//! En reposo no despierta: espera socket, pidfd del grabador y pidfd de la barra.

use std::io::Read;
use std::os::fd::{AsRawFd, OwnedFd};
use std::os::unix::fs::MetadataExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Stdio};
use std::time::Duration;

use crate::json;
use crate::sys::{self, Env, Event, Packet};

pub const ENDPOINT: &str = "mntg-recording.sock";
pub const STATE: &str = "mntg-recording.json";
/// Permite recuperar el registro de la barra si este proceso se relanza.
const BAR: &str = "mntg-recording.bar";
const RECORDER: &str = "/usr/bin/gpu-screen-recorder";
const SLURP: &str = "/usr/bin/slurp";
const HYPRCTL: &str = "/usr/bin/hyprctl";
/// El supervisor espera 18 s a `serve`: debe superar este plazo.
pub const STOP_TIMEOUT: Duration = Duration::from_secs(if cfg!(test) { 1 } else { 15 });

#[derive(PartialEq, Clone, Copy, Debug)]
pub enum Phase {
    Idle,
    Selecting,
    Recording,
    Stopping,
}

impl Phase {
    fn name(self) -> &'static str {
        match self {
            Phase::Idle => "idle",
            Phase::Selecting => "selecting",
            Phase::Recording => "recording",
            Phase::Stopping => "stopping",
        }
    }
}

struct Process {
    child: Child,
    pidfd: OwnedFd,
}

pub struct Recording {
    env: Env,
    root: PathBuf,
    bar: Option<OwnedFd>,
    process: Option<Process>,
    pub phase: Phase,
    audio: bool,
    pending: Option<PathBuf>,
    pub output: Option<PathBuf>,
    pub error: Option<String>,
    folder: Option<PathBuf>,
    started: Option<f64>,
}

struct CapturePrefs {
    record_dir: String,
    notify: bool,
}

fn capture_prefs(env: &Env) -> CapturePrefs {
    let mut prefs = CapturePrefs { record_dir: String::new(), notify: true };
    let base = match sys::get(env, "XDG_CONFIG_HOME") {
        "" if sys::get(env, "HOME").is_empty() => return prefs,
        "" => Path::new(sys::get(env, "HOME")).join(".config"),
        base => PathBuf::from(base),
    };
    if !base.is_absolute() {
        return prefs;
    }
    let Ok(text) = std::fs::read_to_string(base.join("mntg/capture.json")) else {
        return prefs;
    };
    if let Ok(data) = json::parse(&text) {
        if let Some(value) = data.get("recordDir").and_then(|v| v.as_str()) {
            prefs.record_dir = value.to_string();
        }
        if let Some(value) = data.get("notify").and_then(|v| v.as_bool()) {
            prefs.notify = value;
        }
    }
    prefs
}

/// Carpeta elegida en Ajustes, absoluta; `None` si está vacía o no es válida.
fn chosen_folder(env: &Env, value: &str) -> Option<PathBuf> {
    let mut value = value.trim().to_string();
    if value == "~" || value.starts_with("~/") {
        value = format!("{}{}", sys::get(env, "HOME"), &value[1..]);
    }
    let path = PathBuf::from(value);
    path.is_absolute().then_some(path)
}

pub fn region_arg(geometry: &str) -> Result<String, String> {
    let invalid = || "El selector devolvió una región inválida".to_string();
    let digits = |t: &str| !t.is_empty() && t.bytes().all(|b| b.is_ascii_digit());
    let coordinate = |t: &str| digits(t.strip_prefix('-').unwrap_or(t));
    let size = |t: &str| digits(t) && !t.starts_with('0');
    let (origin, extent) = geometry.trim().split_once(' ').ok_or_else(invalid)?;
    let (x, y) = origin.split_once(',').ok_or_else(invalid)?;
    let (w, h) = extent.split_once('x').ok_or_else(invalid)?;
    if coordinate(x) && coordinate(y) && size(w) && size(h) {
        Ok(format!("{w}x{h}+{x}+{y}"))
    } else {
        Err(invalid())
    }
}

/// Fecha local y 32 hexadecimales aleatorios, como `uuid4().hex`.
pub fn recording_name() -> String {
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    let now = sys::wall() as libc::time_t;
    unsafe { libc::localtime_r(&now, &mut tm) };
    let mut id = [0u8; 16];
    unsafe { libc::getrandom(id.as_mut_ptr().cast(), id.len(), 0) };
    id[6] = (id[6] & 0x0f) | 0x40;
    id[8] = (id[8] & 0x3f) | 0x80;
    let hex: String = id.iter().map(|b| format!("{b:02x}")).collect();
    format!(
        "Grabación {:04}-{:02}-{:02} {:02}.{:02}.{:02} {hex}",
        tm.tm_year + 1900,
        tm.tm_mon + 1,
        tm.tm_mday,
        tm.tm_hour,
        tm.tm_min,
        tm.tm_sec
    )
}

fn bar_pidfd(pid: i32, env: &Env) -> Result<OwnedFd, String> {
    let keys = ["XDG_RUNTIME_DIR", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE"];
    if pid <= 0 || keys.iter().any(|k| sys::get(env, k).is_empty()) {
        return Err("Se requiere el PID de Quickshell de esta sesión".into());
    }
    let fd = sys::pidfd(pid).map_err(|e| e.to_string())?;
    let path = PathBuf::from(format!("/proc/{pid}"));
    let owner = std::fs::metadata(&path).map_err(|e| e.to_string())?.uid();
    let exe = std::fs::canonicalize(path.join("exe")).map_err(|e| e.to_string())?;
    let arguments = std::fs::read(path.join("environ")).map_err(|e| e.to_string())?;
    let arguments: Vec<&[u8]> = arguments.split(|&b| b == 0).collect();
    let matches = keys.iter().all(|k| {
        let expected = format!("{k}={}", sys::get(env, k));
        arguments.contains(&expected.as_bytes())
    });
    let name = exe.file_name().and_then(|n| n.to_str()).unwrap_or("");
    if owner != unsafe { libc::getuid() }
        || !matches!(name, "qs" | "quickshell")
        || !matches
        || sys::readable(fd.as_raw_fd(), Duration::ZERO)
    {
        return Err("El PID no corresponde a Quickshell de esta sesión".into());
    }
    Ok(fd)
}

fn start_child(env: &Env, program: &str, args: &[String], capture: bool) -> Result<Process, String> {
    let mut cmd = sys::command(env, program);
    cmd.args(args);
    if capture {
        cmd.stdout(Stdio::piped());
    }
    sys::child_setup(&mut cmd, true, libc::SIGINT, Some(0o077));
    let mut child = cmd.spawn().map_err(|e| format!("{program}: {e}"))?;
    match sys::pidfd(child.id() as i32) {
        Ok(pidfd) => Ok(Process { child, pidfd }),
        Err(e) => {
            sys::kill_and_wait(&mut child);
            Err(e.to_string())
        }
    }
}

fn notify(env: &Env, title: &str, body: &str, folder: &str, video: &str) {
    let actions = sys::session_dir(env).join("actions.py");
    let mut cmd = sys::command(env, "/usr/bin/python3");
    cmd.arg("-I").arg(actions).args(["notice", title, body, folder, ""]);
    if !video.is_empty() {
        cmd.arg(video);
    }
    cmd.stdout(Stdio::null()).process_group(0);
    match cmd.spawn() {
        // El aviso espera su botón: se recoge aparte para no dejar zombis.
        Ok(mut child) => {
            std::thread::spawn(move || {
                let _ = child.wait();
            });
        }
        Err(e) => eprintln!("Grabación: no se pudo avisar ({e})"),
    }
}

impl Recording {
    pub fn new(env: Env) -> Self {
        let root = PathBuf::from(sys::get(&env, "XDG_RUNTIME_DIR"));
        Self {
            env,
            root,
            bar: None,
            process: None,
            phase: Phase::Idle,
            audio: false,
            pending: None,
            output: None,
            error: None,
            folder: None,
            started: None,
        }
    }

    /// `MNTG_RECORD_DIR` manda; si es el valor por defecto, manda Ajustes.
    pub fn directory(&self) -> Result<String, String> {
        let location = sys::get(&self.env, "MNTG_RECORD_DIR");
        if !location.is_empty() && location == sys::get(&self.env, "MNTG_RECORD_DIR_DEFAULT") {
            if let Some(chosen) = chosen_folder(&self.env, &capture_prefs(&self.env).record_dir) {
                std::fs::create_dir_all(&chosen)
                    .map_err(|e| format!("La carpeta de grabaciones de Ajustes no sirve: {e}"))?;
                return Ok(chosen.to_string_lossy().into_owned());
            }
        }
        Ok(location.to_string())
    }

    pub fn status(&self) -> String {
        format!(
            "{{\"active\": {}, \"phase\": \"{}\", \"audio\": {}, \"started\": {}, \"output\": {}, \"error\": {}}}",
            matches!(self.phase, Phase::Recording | Phase::Stopping),
            self.phase.name(),
            self.audio,
            json::optional_number(self.started),
            json::optional_string(self.output.as_ref().map(|p| p.to_string_lossy()).as_deref()),
            json::optional_string(self.error.as_deref()),
        )
    }

    pub fn publish(&self) -> Result<(), String> {
        let temporary = self.root.join(format!("{STATE}.tmp"));
        std::fs::write(&temporary, self.status() + "\n")
            .and_then(|()| std::fs::rename(&temporary, self.root.join(STATE)))
            .map_err(|e| e.to_string())
    }

    fn publish_logged(&self) {
        if let Err(e) = self.publish() {
            eprintln!("Grabación: {e}");
        }
    }

    pub fn bar_alive(&self) -> bool {
        self.bar.as_ref().is_some_and(|fd| !sys::readable(fd.as_raw_fd(), Duration::ZERO))
    }

    #[cfg(test)]
    pub fn set_bar(&mut self, fd: OwnedFd) {
        self.bar = Some(fd);
    }

    fn register_bar(&mut self, pid: i32) -> Result<(), String> {
        self.bar = Some(bar_pidfd(pid, &self.env)?);
        if let Err(e) = std::fs::write(self.root.join(BAR), pid.to_string()) {
            eprintln!("Grabación: {e}");
        }
        Ok(())
    }

    fn restore_bar(&mut self) {
        if let Some(pid) = std::fs::read_to_string(self.root.join(BAR)).ok().and_then(|t| t.parse().ok()) {
            self.bar = bar_pidfd(pid, &self.env).ok();
        }
    }

    fn start(&mut self, action: &str) -> Result<(), String> {
        if !self.bar_alive() {
            return Err("La barra de MNTG no está disponible".into());
        }
        let location = self.directory()?;
        if location.is_empty() || !Path::new(&location).is_dir() {
            return Err("MNTG no tiene un directorio de grabación configurado".into());
        }
        self.folder = Some(location.into());
        self.error = None;
        self.output = None;
        self.audio = action == "toggle-audio";
        if action == "toggle-region" {
            self.process = Some(start_child(&self.env, SLURP, &[], true)?);
            self.phase = Phase::Selecting;
            self.publish()
        } else {
            let monitor = self.focused_monitor()?;
            self.capture(vec!["-w".into(), monitor])
        }
    }

    fn focused_monitor(&self) -> Result<String, String> {
        let raw = sys::run(
            sys::command(&self.env, HYPRCTL).args(["-j", "monitors"]),
            Duration::from_secs(1),
        )?;
        let parsed = json::parse(&raw)?;
        for monitor in parsed.as_array().unwrap_or_default() {
            let name = monitor.get("name").and_then(|v| v.as_str()).unwrap_or("");
            if monitor.get("focused").and_then(|v| v.as_bool()) == Some(true)
                && !name.is_empty()
                && name.chars().all(|c| c.is_alphanumeric() || matches!(c, '_' | '.' | '-'))
            {
                return Ok(name.to_string());
            }
        }
        Err("Hyprland no informó un monitor activo".into())
    }

    fn capture(&mut self, mut arguments: Vec<String>) -> Result<(), String> {
        if !self.bar_alive() {
            return Err("La barra de MNTG dejó de estar disponible".into());
        }
        let name = recording_name();
        let folder = self.folder.clone().unwrap_or_default();
        self.output = Some(folder.join(format!("{name}.mp4")));
        let pending = folder.join(format!(".{name}.partial"));
        self.pending = Some(pending.clone());
        arguments.extend(["-c".into(), "mp4".into()]);
        if self.audio {
            arguments.extend(["-a".into(), "default_output".into()]);
        }
        arguments.extend(["-o".into(), pending.to_string_lossy().into_owned()]);
        self.phase = Phase::Recording;
        self.started = Some(sys::wall());
        self.publish()?;
        self.process = Some(start_child(&self.env, RECORDER, &arguments, false)?);
        Ok(())
    }

    fn complete(&mut self, mut error: Option<String>) {
        let attempted = self.pending.is_some();
        if let Some(pending) = self.pending.take() {
            error = self.keep(&pending, error);
        }
        self.process = None;
        self.phase = Phase::Idle;
        self.audio = false;
        self.started = None;
        self.error = error;
        self.publish_logged();
        self.announce(attempted);
    }

    fn announce(&self, attempted: bool) {
        let (title, body) = match (&self.error, &self.output) {
            (Some(error), output) => (
                if output.is_some() { "Grabación incompleta" } else { "La grabación falló" },
                error.clone(),
            ),
            (None, Some(output)) if attempted && capture_prefs(&self.env).notify => {
                ("Grabación guardada", output.to_string_lossy().into_owned())
            }
            _ => return,
        };
        let mut folder = self.folder.clone();
        let mut video = String::new();
        if let Some(output) = &self.output {
            folder = output.parent().map(Path::to_path_buf);
            // Un parcial que no se pudo renombrar no se ofrece para abrir.
            if output.extension().is_some_and(|e| e == "mp4") && output.is_file() {
                video = output.to_string_lossy().into_owned();
            }
        }
        let folder = folder
            .filter(|f| f.is_dir())
            .map_or(String::new(), |f| f.to_string_lossy().into_owned());
        notify(&self.env, title, &body, &folder, &video);
    }

    /// Publica el archivo parcial; nunca elimina una grabación con contenido.
    fn keep(&mut self, pending: &Path, error: Option<String>) -> Option<String> {
        let target = self.output.take();
        let size = match std::fs::metadata(pending) {
            Ok(info) => info.len(),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                return error.or_else(|| Some("GPU Screen Recorder no creó el archivo".into()));
            }
            Err(e) => {
                return Some(format!("{}. Revise {}", error.unwrap_or(e.to_string()), pending.display()));
            }
        };
        if size == 0 {
            if let Err(e) = std::fs::remove_file(pending) {
                eprintln!("Grabación: {e}");
            }
            return error.or_else(|| Some("GPU Screen Recorder devolvió un archivo vacío".into()));
        }
        let mut error = error;
        let mut target = target.unwrap_or_else(|| pending.to_path_buf());
        if error.is_some() {
            let stem = target.file_stem().unwrap_or_default().to_string_lossy().into_owned();
            target.set_file_name(format!("{stem} (incompleta).mp4"));
        }
        if let Err(e) = std::fs::rename(pending, &target) {
            target = pending.to_path_buf();
            let previous = error.map_or(String::new(), |t| t + ". ");
            error = Some(format!("{previous}No se pudo renombrar ({e})"));
        }
        let message = error.map(|e| format!("{e}. Grabación conservada en {}", target.display()));
        self.output = Some(target);
        message
    }

    pub fn tick(&mut self) {
        if self.process.is_none() {
            return;
        }
        if !self.bar_alive() {
            self.stop();
            return;
        }
        let Some(process) = self.process.as_mut() else { return };
        let code = match process.child.try_wait() {
            Ok(Some(status)) => sys::exit_code(status),
            _ => return,
        };
        if self.phase != Phase::Selecting {
            self.complete(Some(format!("GPU Screen Recorder terminó antes de detener la grabación ({code})")));
            return;
        }
        let mut geometry = String::new();
        if let Some(pipe) = process.child.stdout.take() {
            let _ = pipe.take(4096).read_to_string(&mut geometry);
        }
        self.process = None;
        if code != 0 {
            self.complete((code != 1).then(|| format!("El selector de región terminó ({code})")));
            return;
        }
        let result = region_arg(&geometry)
            .and_then(|region| self.capture(vec!["-w".into(), "region".into(), "-region".into(), region]));
        if let Err(e) = result {
            self.complete(Some(e));
        }
    }

    pub fn stop(&mut self) {
        let selecting = self.phase == Phase::Selecting;
        if self.process.is_none() {
            return;
        }
        if !selecting {
            self.phase = Phase::Stopping;
            self.publish_logged();
        }
        let Some(mut process) = self.process.take() else { return };
        let mut error = None;
        sys::signal_child(&process.child, if selecting { libc::SIGTERM } else { libc::SIGINT });
        match sys::wait_timeout(&mut process.child, STOP_TIMEOUT) {
            Ok(Some(status)) => {
                if !status.success() && !selecting {
                    error = Some(format!(
                        "GPU Screen Recorder no finalizó correctamente ({})",
                        sys::exit_code(status)
                    ));
                }
            }
            _ => {
                sys::kill_and_wait(&mut process.child);
                if !selecting {
                    error = Some("GPU Screen Recorder no finalizó en el plazo establecido".into());
                }
            }
        }
        self.complete(error);
    }

    pub fn handle(&mut self, request: &[&str]) -> Result<(), String> {
        match request {
            ["bar-ready", pid] => self.register_bar(pid.parse().map_err(|_| "PID inválido")?),
            ["stop", ..] => {
                self.stop();
                Ok(())
            }
            [action @ ("toggle" | "toggle-audio" | "toggle-region"), ..] => {
                if self.process.is_some() {
                    self.stop();
                    return Ok(());
                }
                self.start(action).inspect_err(|e| self.complete(Some(e.clone())))
            }
            _ => Err("Acción de grabación inválida".into()),
        }
    }

    /// Descriptores que anuncian el fin del grabador o de la barra.
    fn watched(&self) -> Vec<i32> {
        match &self.process {
            Some(p) => std::iter::once(p.pidfd.as_raw_fd())
                .chain(self.bar.as_ref().map(AsRawFd::as_raw_fd))
                .collect(),
            None => Vec::new(),
        }
    }
}

impl Drop for Recording {
    /// También durante un pánico: la grabación se finaliza y se conserva.
    fn drop(&mut self) {
        self.stop();
    }
}

pub fn run(env: &Env, stop: &Event, ready: &dyn Fn()) -> Result<(), String> {
    let mut recording = Recording::new(env.clone());
    let endpoint = recording.root.join(ENDPOINT);
    let lock = std::fs::OpenOptions::new()
        .append(true)
        .create(true)
        .open(recording.root.join(format!("{ENDPOINT}.lock")))
        .map_err(|e| e.to_string())?;
    if unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        return Err("Ya hay un controlador de grabación".into());
    }
    let _ = std::fs::remove_file(&endpoint);
    let server = Packet::listen(&endpoint).map_err(|e| e.to_string())?;
    recording.restore_bar();
    let result = serve(&mut recording, &server, stop, ready);
    drop(recording);
    let _ = std::fs::remove_file(&endpoint);
    result
}

fn serve(recording: &mut Recording, server: &Packet, stop: &Event, ready: &dyn Fn()) -> Result<(), String> {
    recording.publish()?;
    ready();
    loop {
        let mut fds = vec![stop.fd(), server.fd()];
        fds.extend(recording.watched());
        let events = sys::poll(&fds, None).map_err(|e| e.to_string())?;
        if events[0] {
            return Ok(());
        }
        recording.tick();
        if !events[1] {
            continue;
        }
        let Ok(client) = server.accept() else { continue };
        if client.timeout(Duration::from_millis(300)).is_err() {
            continue;
        }
        let reply = match client.recv(256).map_err(|e| e.to_string()).and_then(|data| {
            String::from_utf8(data).map_err(|e| e.to_string())
        }) {
            Ok(text) => {
                let request: Vec<&str> = text.split_whitespace().collect();
                if request.is_empty() || stop.is_set() {
                    continue;
                }
                recording.handle(&request).err().unwrap_or_default()
            }
            Err(e) => e,
        };
        let _ = client.send(format!("{reply}\n").as_bytes());
    }
}

/// Cliente del socket: la respuesta vacía significa éxito.
pub fn request(env: &Env, command: &str, limit: Duration) -> Result<(), String> {
    let endpoint = Path::new(sys::get(env, "XDG_RUNTIME_DIR")).join(ENDPOINT);
    let client = Packet::connect(&endpoint, limit).map_err(|e| e.to_string())?;
    client.send(command.as_bytes()).map_err(|e| e.to_string())?;
    let packet = client.recv(4096).map_err(|e| e.to_string())?;
    if packet.is_empty() {
        return Err("El controlador cerró antes de confirmar la acción".into());
    }
    match String::from_utf8_lossy(&packet).trim() {
        "" => Ok(()),
        reply => Err(reply.to_string()),
    }
}
