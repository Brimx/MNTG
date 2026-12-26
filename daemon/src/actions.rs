//! Acciones de teclas y gestos: los mismos argumentos que `sesion/actions.py`.

use std::path::Path;
use std::time::Duration;

use crate::json;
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

const FILTER: &str = "mntg_effect_";
const UNITY: f64 = 65536.0;
const SILENCE: f64 = 300.0;

/// Salida cuyo volumen manda: con el filtro de MNTG activo, la física que hay detrás.
fn volume_sink(default: &str, state: &str) -> Option<String> {
    let Some(id) = default.strip_prefix(FILTER).and_then(|rest| rest.strip_suffix("_sink")) else {
        return Some(default.to_string());
    };
    let state = json::parse(state).ok()?;
    ["active", "pending"].iter().filter_map(|key| state.get(key)).find_map(|record| {
        let same = record.get("id").and_then(|v| v.as_str()) == Some(id);
        same.then(|| record.get("target")?.as_str().map(String::from)).flatten()
    })
}

/// Sube o baja sin alterar la proporción entre canales, que es el balance.
fn scaled(levels: &[f64], step: f64) -> Vec<String> {
    let peak = levels.iter().copied().fold(0.0, f64::max);
    // Con balance no se llega al cero exacto: ahí se olvidaría. 300 de 65536 es inaudible.
    let uneven = levels.iter().any(|level| *level != peak);
    let next = (peak + step * UNITY).clamp(if uneven { SILENCE } else { 0.0 }, UNITY);
    let factor = |level: f64| if peak > 0.0 { level / peak } else { 1.0 };
    levels.iter().map(|level| (next * factor(*level)).round().to_string()).collect()
}

fn volume(env: &Env, action: &str) -> Result<(), String> {
    let default = output(env, &["pactl", "get-default-sink"], 2)?;
    let state = Path::new(sys::get(env, "XDG_RUNTIME_DIR")).join("mntg-audio/state.json");
    let state = std::fs::read_to_string(state).unwrap_or_default();
    let sink = volume_sink(default.trim(), &state).ok_or("No se encontró la salida física")?;
    if action == "mute" {
        return output(env, &["pactl", "set-sink-mute", &sink, "toggle"], 2).map(drop);
    }
    let rows = json::parse(&output(env, &["pactl", "-f", "json", "list", "sinks"], 2)?)?;
    let row = rows
        .as_array()
        .and_then(|rows| rows.iter().find(|row| row.get("name").and_then(|v| v.as_str()) == Some(&sink)))
        .ok_or("La salida ya no existe")?;
    let map = row.get("channel_map").and_then(|v| v.as_str()).ok_or("Salida sin canales")?;
    let level = |channel: &str| match row.get("volume")?.get(channel)?.get("value")? {
        json::Value::Number(value) => Some(*value),
        _ => None,
    };
    let levels: Option<Vec<f64>> = map.split(',').map(level).collect();
    let levels = scaled(&levels.ok_or("Volumen ilegible")?, if action == "volume-up" { 0.05 } else { -0.05 });
    let mut args = vec!["pactl", "set-sink-volume", &sink];
    args.extend(levels.iter().map(String::as_str));
    output(env, &args, 2).map(drop)
}

pub fn is_volume(action: &str) -> bool {
    matches!(action, "volume-up" | "volume-down" | "mute")
}

pub fn perform(env: &Env, action: &str) -> Result<(), String> {
    // Si pactl no responde, wpctl sobre la salida predeterminada.
    if is_volume(action) && volume(env, action).is_ok() {
        return Ok(());
    }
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn volume_acts_on_the_physical_output() {
        let state = r#"{"active":{"id":"abc","target":"alsa"},"pending":null}"#;
        assert_eq!(volume_sink("bluez", "").as_deref(), Some("bluez"));
        assert_eq!(volume_sink("mntg_effect_abc_sink", state).as_deref(), Some("alsa"));
        assert_eq!(volume_sink("mntg_effect_otro_sink", state), None);
        assert_eq!(volume_sink("mntg_effect_abc_sink", "roto"), None);
    }

    #[test]
    fn volume_steps_keep_the_balance() {
        assert_eq!(scaled(&[46530.0, 25592.0], 0.05), ["49807", "27394"]);
        assert_eq!(scaled(&[65000.0, 32500.0], 0.05), ["65536", "32768"]);
        assert_eq!(scaled(&[1000.0, 500.0], -0.05), ["300", "150"]);
        assert_eq!(scaled(&[1000.0, 1000.0], -0.05), ["0", "0"]);
        assert_eq!(scaled(&[0.0, 0.0], 0.05), ["3277", "3277"]);
    }
}
