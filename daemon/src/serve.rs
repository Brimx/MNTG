//! `mntg-daemon serve`: un proceso, un hilo por módulo, ordenado por stdin.
//!
//! Órdenes (una por línea): `start <módulo>`, `stop <módulo>`, `status`.
//! Respuesta: `ok <activos separados por comas>` o `error <mensaje>`.
//! El fin de la entrada (supervisor caído) detiene todo.

use std::collections::BTreeMap;
use std::io::Read;
use std::os::fd::FromRawFd;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{sync_channel, SyncSender};
use std::sync::Arc;
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use crate::sys::{self, Env, Event};
use crate::{audio, gestures, monitor, recording};

pub const MODULES: [&str; 4] = ["recording", "gestures", "monitor-watch", "audio-inhibit"];
const RESTARTS: usize = 3;
const WINDOW: Duration = Duration::from_secs(60);

struct Module {
    stop: Arc<Event>,
    alive: Arc<AtomicBool>,
    thread: JoinHandle<()>,
}

impl Module {
    fn running(&self) -> bool {
        self.alive.load(Ordering::SeqCst)
    }

    fn finish(self) {
        self.stop.set();
        let _ = self.thread.join();
    }
}

fn run_once(name: &str, env: &Env, stop: &Event, ready: &dyn Fn()) -> Result<(), String> {
    if !sys::get(env, "MNTG_TEST").is_empty() && sys::get(env, "MNTG_TEST_PANIC") == name {
        ready();
        panic!("pánico de prueba");
    }
    if name == "recording" {
        return recording::run(env, stop, ready);
    }
    ready();
    match name {
        "gestures" => gestures::run(env, stop),
        "monitor-watch" => monitor::run(env, stop, false),
        "audio-inhibit" => audio::run(env, stop, false),
        _ => Err(format!("Módulo desconocido: {name}")),
    }
}

/// Un pánico solo reinicia su módulo, con límite.
fn supervise(name: &'static str, env: Env, stop: Arc<Event>, ready: SyncSender<Result<(), String>>) {
    let mut failures: Vec<Instant> = Vec::new();
    let report = || {
        let _ = ready.try_send(Ok(()));
    };
    loop {
        match catch_unwind(AssertUnwindSafe(|| run_once(name, &env, &stop, &report))) {
            Ok(Ok(())) => return,
            Ok(Err(e)) => {
                eprintln!("{name}: {e}");
                let _ = ready.try_send(Err(e));
                return;
            }
            Err(_) => {
                failures.retain(|at| at.elapsed() < WINDOW);
                if failures.len() >= RESTARTS {
                    eprintln!("{name}: demasiados reinicios, módulo detenido");
                    return;
                }
                failures.push(Instant::now());
                if stop.wait(Duration::from_millis(500)) {
                    return;
                }
            }
        }
    }
}

fn start(name: &'static str, env: &Env) -> Result<Module, String> {
    let stop = Arc::new(Event::new().map_err(|e| e.to_string())?);
    let alive = Arc::new(AtomicBool::new(true));
    let (sender, receiver) = sync_channel(1);
    let (env, stopped, flag) = (env.clone(), stop.clone(), alive.clone());
    let thread = std::thread::Builder::new()
        .name(name.into())
        .spawn(move || {
            supervise(name, env, stopped, sender);
            flag.store(false, Ordering::SeqCst);
        })
        .map_err(|e| e.to_string())?;
    let module = Module { stop, alive, thread };
    match receiver.recv_timeout(Duration::from_secs(3)) {
        Ok(Ok(())) => Ok(module),
        Ok(Err(e)) => {
            module.finish();
            Err(e)
        }
        Err(e) => {
            module.stop.set();
            Err(e.to_string())
        }
    }
}

#[derive(Default)]
struct Host {
    modules: BTreeMap<&'static str, Module>,
}

impl Host {
    fn order(&mut self, env: &Env, line: &str) -> Result<(), String> {
        let (verb, target) = line.split_once(' ').unwrap_or((line, ""));
        if verb == "status" {
            return Ok(());
        }
        let name = MODULES
            .iter()
            .copied()
            .find(|m| *m == target)
            .ok_or("Módulo desconocido")?;
        match verb {
            "start" => {
                if !self.modules.get(name).is_some_and(Module::running) {
                    if let Some(old) = self.modules.remove(name) {
                        old.finish();
                    }
                    self.modules.insert(name, start(name, env)?);
                }
                Ok(())
            }
            "stop" => {
                if let Some(module) = self.modules.remove(name) {
                    module.finish();
                }
                Ok(())
            }
            _ => Err("Orden desconocida".into()),
        }
    }

    fn running(&self) -> String {
        let names: Vec<&str> = self.modules.iter().filter(|(_, m)| m.running()).map(|(n, _)| *n).collect();
        names.join(",")
    }

    fn close(self) {
        for module in self.modules.values() {
            module.stop.set();
        }
        for module in self.modules.into_values() {
            module.finish();
        }
    }
}

fn reply(text: &str) {
    let data = text.as_bytes();
    let sent = unsafe { libc::send(0, data.as_ptr().cast(), data.len(), libc::MSG_NOSIGNAL) };
    if sent < 0 {
        // La entrada no es un socket (uso manual).
        print!("{text}");
    }
}

pub fn run(env: Env, initial: &[String]) -> Result<(), String> {
    let stop = Event::new().map_err(|e| e.to_string())?;
    sys::watch_signals(&stop).map_err(|e| e.to_string())?;
    let mut host = Host::default();
    for name in initial {
        if let Err(e) = host.order(&env, &format!("start {name}")) {
            eprintln!("serve: {name}: {e}");
        }
    }
    // Sin búfer propio: poll y lectura deben ver los mismos datos.
    let mut input = std::mem::ManuallyDrop::new(unsafe { std::fs::File::from_raw_fd(0) });
    let mut pending = Vec::new();
    let mut chunk = [0u8; 256];
    loop {
        let ready = sys::poll(&[stop.fd(), 0], None).map_err(|e| e.to_string())?;
        if ready[0] {
            break;
        }
        match input.read(&mut chunk) {
            Ok(0) | Err(_) => break,
            Ok(n) => pending.extend_from_slice(&chunk[..n]),
        }
        while let Some(end) = pending.iter().position(|&b| b == b'\n') {
            let line: Vec<u8> = pending.drain(..=end).collect();
            let line = String::from_utf8_lossy(&line);
            match host.order(&env, line.trim()) {
                Ok(()) => reply(&format!("ok {}\n", host.running())),
                Err(e) => reply(&format!("error {}\n", e.replace('\n', " "))),
            }
        }
        if pending.len() > 4096 {
            break;
        }
    }
    host.close();
    Ok(())
}

/// Subcomando suelto (`monitor-watch`, `audio-inhibit`, `gestures`, `session`).
pub fn standalone(env: Env, names: &[&'static str], once: bool) -> Result<(), String> {
    let stop = Arc::new(Event::new().map_err(|e| e.to_string())?);
    sys::watch_signals(&stop).map_err(|e| e.to_string())?;
    let threads: Vec<_> = names
        .iter()
        .map(|&name| {
            let (env, stop) = (env.clone(), stop.clone());
            std::thread::spawn(move || {
                let result = match name {
                    "monitor-watch" => monitor::run(&env, &stop, once),
                    "audio-inhibit" => audio::run(&env, &stop, once),
                    _ => gestures::run(&env, &stop),
                };
                if let Err(e) = result {
                    eprintln!("{name}: {e}");
                }
            })
        })
        .collect();
    for thread in threads {
        let _ = thread.join();
    }
    Ok(())
}
