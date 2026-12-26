mod actions;
mod audio;
mod dbus;
mod energy;
mod gestures;
mod json;
mod lyrics;
mod monitor;
mod recording;
mod serve;
mod sys;

#[cfg(test)]
mod tests;

use std::path::PathBuf;
use std::process::ExitCode;

const USAGE: &str = "Uso: mntg-daemon <serve|energy|energy-call ACCIÓN [DURACIÓN]|record ACCIÓN [PID]|\
media ACCIÓN|volume ACCIÓN|lyrics|monitor-watch|audio-inhibit|gestures|session> [--once]";

fn run(args: &[String]) -> Result<i32, (&'static str, String)> {
    let env = sys::environment();
    let once = args.iter().any(|a| a == "--once");
    let words: Vec<&str> = args.iter().map(String::as_str).filter(|a| *a != "--once").collect();
    let tag = |name: &'static str| move |e: String| (name, e);
    match words.as_slice() {
        // services.py lo usa para comprobar que el binario arranca en este equipo.
        ["--version"] => {
            println!("mntg-daemon {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        ["lyrics"] => lyrics::run(&env).map_err(tag("Letras")),
        ["serve", ..] => serve::run(env, &args[1..]).map_err(tag("MNTG serve")),
        ["monitor-watch"] => serve::standalone(env, &["monitor-watch"], once).map_err(tag("monitor-watch")),
        ["audio-inhibit"] => serve::standalone(env, &["audio-inhibit"], once).map_err(tag("audio-inhibit")),
        ["gestures"] => serve::standalone(env, &["gestures"], false).map_err(tag("gestures")),
        ["session"] => serve::standalone(env, &["monitor-watch", "audio-inhibit"], once).map_err(tag("session")),
        ["energy", rest @ ..] => {
            let script = match rest {
                ["--script", path] => PathBuf::from(path),
                [] => sys::session_dir(&env).join("energy.py"),
                _ => return Err(("Uso", USAGE.into())),
            };
            return energy::daemon(env, script).map_err(tag("MNTG energía"));
        }
        ["energy-call", action, option @ ..] if option.len() <= 1 => {
            energy::call(&env, action, option.first().unwrap_or(&"")).map_err(tag("MNTG energía"))
        }
        ["record", "status"] => {
            let path = PathBuf::from(sys::get(&env, "XDG_RUNTIME_DIR")).join(recording::STATE);
            match std::fs::read_to_string(path) {
                Ok(state) => print!("{state}"),
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                    println!("{}", recording::Recording::new(env).status())
                }
                Err(e) => return Err(("Grabación", e.to_string())),
            }
            Ok(())
        }
        ["record", command @ ..]
            if matches!(command, ["toggle" | "toggle-audio" | "toggle-region" | "stop"] | ["bar-ready", _]) =>
        {
            let limit = recording::STOP_TIMEOUT + std::time::Duration::from_secs(5);
            recording::request(&env, &command.join(" "), limit).map_err(tag("Grabación"))
        }
        ["volume", action] if actions::is_volume(action) => actions::perform(&env, action).map_err(tag("Volumen")),
        ["media", action] if actions::is_media(action) => actions::perform(&env, action).map_err(tag("Multimedia")),
        _ => return Err(("Uso", USAGE.into())),
    }
    .map(|()| 0)
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(code) => ExitCode::from(code as u8),
        Err(("Uso", message)) => {
            eprintln!("{message}");
            ExitCode::from(2)
        }
        Err((context, message)) => {
            eprintln!("{context}: {message}");
            ExitCode::from(1)
        }
    }
}
