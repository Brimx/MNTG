//! Llamadas de sistema compartidas: esperas por eventos, procesos con plazo y sockets.

use std::collections::HashMap;
use std::io::{self, Read, Write};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::OpenOptionsExt;
use std::os::unix::process::{CommandExt, ExitStatusExt};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicI32, Ordering};
use std::time::{Duration, Instant};

pub type Env = HashMap<String, String>;

pub fn environment() -> Env {
    std::env::vars_os()
        .filter_map(|(k, v)| Some((k.into_string().ok()?, v.into_string().ok()?)))
        .collect()
}

pub fn get<'a>(env: &'a Env, key: &str) -> &'a str {
    env.get(key).map_or("", String::as_str)
}

/// Ejecutable real, o el falso de `MNTG_TEST_BIN` solo en pruebas (`MNTG_TEST`).
pub fn tool(env: &Env, default: &str) -> PathBuf {
    let folder = get(env, "MNTG_TEST_BIN");
    if !get(env, "MNTG_TEST").is_empty() && !folder.is_empty() {
        if let Some(name) = Path::new(default).file_name() {
            return Path::new(folder).join(name);
        }
    }
    PathBuf::from(default)
}

pub fn command(env: &Env, default: &str) -> Command {
    let mut cmd = Command::new(tool(env, default));
    cmd.env_clear().envs(env).stdin(Stdio::null());
    cmd
}

fn check(result: i32) -> io::Result<i32> {
    if result < 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(result)
    }
}

/// Espera hasta que algún descriptor sea legible; `None` espera sin plazo.
pub fn poll(fds: &[RawFd], timeout: Option<Duration>) -> io::Result<Vec<bool>> {
    let mut entries: Vec<libc::pollfd> = fds
        .iter()
        .map(|&fd| libc::pollfd { fd, events: libc::POLLIN, revents: 0 })
        .collect();
    let deadline = timeout.map(|t| Instant::now() + t);
    loop {
        let millis = match deadline {
            None => -1,
            Some(d) => d
                .saturating_duration_since(Instant::now())
                .as_micros()
                .div_ceil(1000)
                .min(i32::MAX as u128) as i32,
        };
        let result = unsafe { libc::poll(entries.as_mut_ptr(), entries.len() as libc::nfds_t, millis) };
        match check(result) {
            Ok(_) => return Ok(entries.iter().map(|e| e.revents != 0).collect()),
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        }
    }
}

pub fn readable(fd: RawFd, timeout: Duration) -> bool {
    poll(&[fd], Some(timeout)).is_ok_and(|ready| ready[0])
}

/// Aviso de parada: una vez activado, permanece legible.
pub struct Event(OwnedFd);

impl Event {
    pub fn new() -> io::Result<Self> {
        let fd = check(unsafe { libc::eventfd(0, libc::EFD_CLOEXEC | libc::EFD_NONBLOCK) })?;
        Ok(Self(unsafe { OwnedFd::from_raw_fd(fd) }))
    }

    pub fn set(&self) {
        let one = 1u64.to_ne_bytes();
        unsafe { libc::write(self.fd(), one.as_ptr().cast(), one.len()) };
    }

    pub fn fd(&self) -> RawFd {
        self.0.as_raw_fd()
    }

    pub fn is_set(&self) -> bool {
        readable(self.fd(), Duration::ZERO)
    }

    /// Pausa interrumpible; devuelve true si se pidió parar.
    pub fn wait(&self, time: Duration) -> bool {
        readable(self.fd(), time)
    }
}

static SIGNAL_FD: AtomicI32 = AtomicI32::new(-1);
static SIGNAL_NUMBER: AtomicI32 = AtomicI32::new(0);

extern "C" fn on_signal(number: libc::c_int) {
    SIGNAL_NUMBER.store(number, Ordering::SeqCst);
    let fd = SIGNAL_FD.load(Ordering::SeqCst);
    let one = 1u64.to_ne_bytes();
    unsafe { libc::write(fd, one.as_ptr().cast(), one.len()) };
}

/// SIGTERM, SIGINT y SIGHUP activan `event`. exec restaura el trato por defecto.
pub fn watch_signals(event: &Event) -> io::Result<()> {
    SIGNAL_FD.store(event.fd(), Ordering::SeqCst);
    for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
        let mut action: libc::sigaction = unsafe { std::mem::zeroed() };
        action.sa_sigaction = on_signal as extern "C" fn(libc::c_int) as usize;
        action.sa_flags = libc::SA_RESTART;
        check(unsafe { libc::sigaction(signal, &action, std::ptr::null_mut()) })?;
    }
    Ok(())
}

pub fn received_signal() -> i32 {
    SIGNAL_NUMBER.load(Ordering::SeqCst)
}

pub fn boottime() -> f64 {
    let mut now: libc::timespec = unsafe { std::mem::zeroed() };
    unsafe { libc::clock_gettime(libc::CLOCK_BOOTTIME, &mut now) };
    now.tv_sec as f64 + now.tv_nsec as f64 / 1e9
}

pub fn wall() -> f64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0.0, |d| d.as_secs_f64())
}

/// Temporizador absoluto en CLOCK_BOOTTIME: vence también tras una suspensión.
pub struct BootTimer(OwnedFd);

impl BootTimer {
    pub fn new() -> io::Result<Self> {
        let fd = check(unsafe {
            libc::timerfd_create(libc::CLOCK_BOOTTIME, libc::TFD_CLOEXEC | libc::TFD_NONBLOCK)
        })?;
        Ok(Self(unsafe { OwnedFd::from_raw_fd(fd) }))
    }

    pub fn fd(&self) -> RawFd {
        self.0.as_raw_fd()
    }

    /// Rearmar borra además cualquier vencimiento pendiente de leer.
    pub fn arm(&self, deadline: Option<f64>) {
        let mut spec: libc::itimerspec = unsafe { std::mem::zeroed() };
        if let Some(at) = deadline {
            let at = at.max(0.001);
            spec.it_value.tv_sec = at.trunc() as libc::time_t;
            spec.it_value.tv_nsec = (at.fract() * 1e9) as _;
        }
        unsafe { libc::timerfd_settime(self.fd(), libc::TFD_TIMER_ABSTIME, &spec, std::ptr::null_mut()) };
    }
}

pub fn pidfd(pid: i32) -> io::Result<OwnedFd> {
    let fd = check(unsafe { libc::syscall(libc::SYS_pidfd_open, pid, 0) } as i32)?;
    Ok(unsafe { OwnedFd::from_raw_fd(fd) })
}

pub fn exit_code(status: ExitStatus) -> i32 {
    status.code().unwrap_or_else(|| -status.signal().unwrap_or(0))
}

/// Prepara el hijo: sesión propia, señal al morir el padre y máscara de archivos.
pub fn child_setup(cmd: &mut Command, new_session: bool, death_signal: i32, umask: Option<u32>) {
    let parent = std::process::id();
    unsafe {
        cmd.pre_exec(move || {
            if new_session {
                check(libc::setsid())?;
            }
            if death_signal != 0 {
                check(libc::prctl(libc::PR_SET_PDEATHSIG, death_signal as libc::c_ulong, 0, 0, 0))?;
                if libc::getppid() as u32 != parent {
                    libc::_exit(1);
                }
            }
            if let Some(mask) = umask {
                libc::umask(mask);
            }
            Ok(())
        });
    }
}

pub fn signal_child(child: &Child, signal: i32) {
    unsafe { libc::kill(child.id() as i32, signal) };
}

/// Espera con plazo; `None` si el hijo sigue vivo.
pub fn wait_timeout(child: &mut Child, time: Duration) -> io::Result<Option<ExitStatus>> {
    if let Some(status) = child.try_wait()? {
        return Ok(Some(status));
    }
    let fd = pidfd(child.id() as i32)?;
    if readable(fd.as_raw_fd(), time) {
        return child.wait().map(Some);
    }
    Ok(None)
}

pub fn kill_and_wait(child: &mut Child) {
    let _ = child.kill();
    let _ = child.wait();
}

/// Salida estándar de una orden que debe terminar con éxito antes del plazo.
pub fn run(cmd: &mut Command, limit: Duration) -> Result<String, String> {
    let name = cmd.get_program().to_string_lossy().into_owned();
    let fail = |what: String| format!("{name}: {what}");
    let mut child = cmd.stdout(Stdio::piped()).spawn().map_err(|e| fail(e.to_string()))?;
    let deadline = Instant::now() + limit;
    let mut pipe = child.stdout.take().expect("stdout en tubería");
    let mut output = Vec::new();
    let mut chunk = [0u8; 8192];
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() || !readable(pipe.as_raw_fd(), left) {
            kill_and_wait(&mut child);
            return Err(fail("superó el plazo".into()));
        }
        match pipe.read(&mut chunk) {
            Ok(0) => break,
            Ok(n) if output.len() < 8 << 20 => output.extend_from_slice(&chunk[..n]),
            Ok(_) => {
                kill_and_wait(&mut child);
                return Err(fail("salida demasiado grande".into()));
            }
            Err(e) => {
                kill_and_wait(&mut child);
                return Err(fail(e.to_string()));
            }
        }
    }
    match wait_timeout(&mut child, deadline.saturating_duration_since(Instant::now())) {
        Ok(Some(status)) if status.success() => {
            String::from_utf8(output).map_err(|_| fail("salida no UTF-8".into()))
        }
        Ok(Some(status)) => Err(fail(format!("terminó con código {}", exit_code(status)))),
        _ => {
            kill_and_wait(&mut child);
            Err(fail("superó el plazo".into()))
        }
    }
}

/// Escritura atómica: temporal junto al destino y renombrado.
pub fn write_atomic(path: &Path, temporary: &Path, data: &[u8], mode: u32) -> io::Result<()> {
    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(mode)
        .custom_flags(libc::O_NOFOLLOW)
        .open(temporary)?;
    file.write_all(data)?;
    drop(file);
    std::fs::rename(temporary, path)
}

fn address(path: &Path) -> io::Result<(libc::sockaddr_un, libc::socklen_t)> {
    let bytes = path.as_os_str().as_bytes();
    let mut addr: libc::sockaddr_un = unsafe { std::mem::zeroed() };
    if bytes.len() >= addr.sun_path.len() {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "ruta de socket demasiado larga"));
    }
    addr.sun_family = libc::AF_UNIX as libc::sa_family_t;
    for (target, source) in addr.sun_path.iter_mut().zip(bytes) {
        *target = *source as libc::c_char;
    }
    Ok((addr, std::mem::size_of::<libc::sockaddr_un>() as libc::socklen_t))
}

/// Socket SOCK_SEQPACKET (la biblioteca estándar no lo ofrece).
pub struct Packet(OwnedFd);

impl Packet {
    fn new() -> io::Result<Self> {
        let fd = check(unsafe { libc::socket(libc::AF_UNIX, libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC, 0) })?;
        Ok(Self(unsafe { OwnedFd::from_raw_fd(fd) }))
    }

    pub fn listen(path: &Path) -> io::Result<Self> {
        let socket = Self::new()?;
        let (addr, len) = address(path)?;
        check(unsafe { libc::bind(socket.fd(), std::ptr::addr_of!(addr).cast(), len) })?;
        check(unsafe { libc::listen(socket.fd(), 128) })?;
        Ok(socket)
    }

    pub fn connect(path: &Path, limit: Duration) -> io::Result<Self> {
        let socket = Self::new()?;
        socket.timeout(limit)?;
        let (addr, len) = address(path)?;
        check(unsafe { libc::connect(socket.fd(), std::ptr::addr_of!(addr).cast(), len) })?;
        Ok(socket)
    }

    pub fn accept(&self) -> io::Result<Self> {
        let fd = check(unsafe {
            libc::accept4(self.fd(), std::ptr::null_mut(), std::ptr::null_mut(), libc::SOCK_CLOEXEC)
        })?;
        Ok(Self(unsafe { OwnedFd::from_raw_fd(fd) }))
    }

    pub fn timeout(&self, limit: Duration) -> io::Result<()> {
        let value = libc::timeval {
            tv_sec: limit.as_secs() as libc::time_t,
            tv_usec: limit.subsec_micros() as libc::suseconds_t,
        };
        for option in [libc::SO_RCVTIMEO, libc::SO_SNDTIMEO] {
            check(unsafe {
                libc::setsockopt(
                    self.fd(),
                    libc::SOL_SOCKET,
                    option,
                    std::ptr::addr_of!(value).cast(),
                    std::mem::size_of_val(&value) as libc::socklen_t,
                )
            })?;
        }
        Ok(())
    }

    pub fn recv(&self, limit: usize) -> io::Result<Vec<u8>> {
        let mut data = vec![0u8; limit];
        let n = unsafe { libc::recv(self.fd(), data.as_mut_ptr().cast(), limit, 0) };
        if n < 0 {
            return Err(io::Error::last_os_error());
        }
        data.truncate(n as usize);
        Ok(data)
    }

    pub fn send(&self, data: &[u8]) -> io::Result<()> {
        let n = unsafe { libc::send(self.fd(), data.as_ptr().cast(), data.len(), libc::MSG_NOSIGNAL) };
        if n < 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(())
    }

    pub fn fd(&self) -> RawFd {
        self.0.as_raw_fd()
    }
}

/// Carpeta `sesion/`: la declara el supervisor o se deduce de `bin/`.
pub fn session_dir(env: &Env) -> PathBuf {
    for key in ["MNTG_ACTIONS", "MNTG_POWER"] {
        if let Some(parent) = Path::new(get(env, key)).parent().filter(|p| p.is_absolute()) {
            return parent.to_path_buf();
        }
    }
    std::env::current_exe()
        .ok()
        .and_then(|exe| Some(exe.parent()?.parent()?.join("sesion")))
        .unwrap_or_default()
}
