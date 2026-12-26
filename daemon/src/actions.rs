//! Acciones de teclas y gestos: los mismos argumentos que `sesion/actions.py`.

use std::time::Duration;

use crate::sys::{self, Env};

const SINK: &str = "@DEFAULT_AUDIO_SINK@";

fn media(action: &str) -> Option<&'static [&'static str]> {
    Some(match action {
        "next" => &["next"],
        "previous" => &["previous"],
        "play-pause" => &["play-pause"],
        "stop" => &["stop"],
        "seek-forward" => &["position", "5+"],
        "seek-backward" => &["position", "5-"],
        _ => return None,
    })
}

pub fn direct(action: &str) -> Option<&'static [&'static str]> {
    Some(match action {
        "volume-up" => &["wpctl", "set-volume", "-l", "1.0", SINK, "5%+"],
        "volume-down" => &["wpctl", "set-volume", SINK, "5%-"],
        "mute" => &["wpctl", "set-mute", SINK, "toggle"],
        "mic-mute" => &["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"],
        "brightness-up" => &["brightnessctl", "-c", "backlight", "set", "+5%"],
        "brightness-down" => &["brightnessctl", "-c", "backlight", "--min-value=1", "set", "5%-"],
        _ => return None,
    })
}

fn output(env: &Env, args: &[&str], seconds: u64) -> Result<String, String> {
    sys::run(sys::command(env, args[0]).args(&args[1..]), Duration::from_secs(seconds))
}

fn player(env: &Env) -> Result<Option<String>, String> {
    let names = output(env, &["playerctl", "-l"], 6)?;
    let playing = names.lines().find(|name| {
        output(env, &["playerctl", "-p", name, "status"], 1).is_ok_and(|state| state.trim() == "Playing")
    });
    Ok(playing.or_else(|| names.lines().next()).map(String::from))
}

pub fn perform(env: &Env, action: &str) -> Result<(), String> {
    if let Some(words) = media(action) {
        let Some(selected) = player(env)? else {
            return Ok(());
        };
        let mut args = vec!["playerctl", "-p", &selected];
        args.extend_from_slice(words);
        return output(env, &args, 5).map(drop);
    }
    if action == "overview" {
        let shell = sys::get(env, "MNTG_SHELL");
        if shell.is_empty() {
            return Ok(());
        }
        return output(env, &["qs", "ipc", "-p", shell, "call", "overview", "toggle"], 5).map(drop);
    }
    let args = direct(action).ok_or_else(|| format!("Acción desconocida: {action}"))?;
    output(env, args, 5).map(drop)
}

pub fn is_media(action: &str) -> bool {
    media(action).is_some()
}
