"""Lectura y acciones básicas de audio sobre el servidor Pulse/PipeWire."""
import argparse
import json
from functools import partial
import os
from pathlib import Path
import subprocess
import sys
import time

import audio_effects

MONO_INPUT = "mntg_mono_input"
MONO_OUTPUT = "mntg_mono_output"
MAX_VOLUME = 100
# 30 s bastan para que PipeWire y WirePlumber expongan las salidas al iniciar sesión.
RESTORE_ATTEMPTS = 30


def _run(argv, env=None):
    return subprocess.run(argv, env=env, check=True, capture_output=True, text=True, timeout=5)


def _json(argv, runner):
    result = runner(argv)
    stdout = getattr(result, "stdout", result)
    try:
        return json.loads(stdout)
    except (TypeError, ValueError) as error:
        raise ValueError(f"Pactl devolvió JSON inválido: {error}") from error


def _list(kind, runner):
    data = _json(["pactl", "-f", "json", "list", kind], runner)
    if not isinstance(data, list):
        raise ValueError(f"Pactl list {kind} no devolvió una lista")
    return data


def _info(runner):
    data = _json(["pactl", "-f", "json", "info"], runner)
    if not isinstance(data, dict):
        raise ValueError("Pactl info no devolvió un objeto")
    return data


def _target(value):
    if isinstance(value, int) and not isinstance(value, bool) and value >= 0:
        return str(value)
    if isinstance(value, str) and value and not value.startswith("-") and "\x00" not in value:
        return value
    raise ValueError("Destino de audio inválido")


def _index(value):
    if not isinstance(value, int) or isinstance(value, bool) or value <= 0:
        raise ValueError("Índice de flujo inválido")
    return value


def _percent(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError("Volumen inválido")
    if not 0 <= value <= MAX_VOLUME:
        raise ValueError(f"El volumen debe estar entre 0 y {MAX_VOLUME}")
    return int(round(value))


def volume_percent(row):
    volume = row.get("volume") if isinstance(row, dict) else None
    if not isinstance(volume, dict) or not volume:
        return None
    values = []
    for channel in volume.values():
        if isinstance(channel, dict) and isinstance(channel.get("value"), (int, float)):
            values.append(channel["value"])
    if not values:
        return None
    return round(100 * sum(values) / (len(values) * 65536), 1)


def _channels(row):
    layout = row.get("channel_map")
    if isinstance(layout, str) and layout and layout != "n/a":
        return layout.split(",")
    volume = row.get("volume")
    return list(volume) if isinstance(volume, dict) else []


def _channel_levels(row):
    levels = []
    for channel in _channels(row):
        level = row.get("volume", {}).get(channel, {}).get("value")
        if not isinstance(level, int) or level < 0:
            return []
        levels.append(level)
    return levels


def _balance(row):
    channels = _channels(row)
    levels = _channel_levels(row)
    if set(channels) != audio_effects.CHANNELS or not levels or not max(levels):
        return 0.0
    left, right = (levels[channels.index(channel)] for channel in ("front-left", "front-right"))
    return round((right - left) / max(levels), 4)


def _serial(properties):
    value = properties.get("object.serial")
    return str(value) if value is not None else ""


def _properties(row):
    value = row.get("properties")
    return value if isinstance(value, dict) else {}


def _active_port(row):
    ports = row.get("ports") or []
    return next((port for port in ports if port.get("name") == row.get("active_port")),
                ports[0] if ports else {})


def _external(row):
    """Bluetooth y USB se reconocen por el nombre del aparato, no por el puerto."""
    props = _properties(row)
    return (props.get("device.api") == "bluez5" or props.get("device.bus") in ("usb", "bluetooth")
            or str(row.get("name", "")).startswith("bluez_"))


def _virtual(row):
    props = _properties(row)
    return props.get("node.virtual") == "true" or props.get("device.class") == "filter"


def _rank(row):
    if _virtual(row):
        return 3
    if _external(row):
        return 1
    return 2 if _active_port(row).get("type") == "HDMI" else 0


def _label(row, *, output):
    props, port = _properties(row), _active_port(row)
    fallback = row.get("description") or row.get("name") or ""
    if _virtual(row):
        return fallback
    if _external(row):
        return props.get("device.description") or fallback
    kind = port.get("type")
    hint = f"{port.get('description', '')} {port.get('availability_group', '')}".lower()
    if kind == "HDMI":
        nick = props.get("node.nick") or ""
        return nick if nick.startswith(("HDMI", "DisplayPort")) else "HDMI"
    if output:
        return {"Speaker": "Altavoces", "Headphones": "Auriculares",
                "Headset": "Auriculares"}.get(kind, fallback)
    if kind in ("Mic", "Headset", "Headphones"):
        if kind != "Mic" or "headset" in hint or "headphone" in hint:
            return "Micrófono de auriculares"
        return "Micrófono interno" if "digital" in hint or "internal" in hint else "Micrófono"
    return fallback


def _ports_unavailable(row):
    ports = row.get("ports") or []
    return bool(ports) and all(port.get("availability") == "not available" for port in ports)


def _distinguish(entries):
    """Dos etiquetas iguales reciben lo primero que de verdad las separe."""
    groups = {}
    for entry, row in entries:
        groups.setdefault(entry["label"], []).append((entry, row))
    for group in groups.values():
        if len(group) == 1:
            continue
        options = ([_properties(row).get("node.nick") for _, row in group],
                   [_properties(row).get("device.description") for _, row in group],
                   [_active_port(row).get("description") for _, row in group])
        extras = next((values for values in options
                       if all(values) and len(set(values)) == len(values)),
                      [str(number) for number in range(1, len(group) + 1)])
        for (entry, _), extra in zip(group, extras):
            entry["label"] += f" · {extra}"


def _internal(row):
    """Flujos que un módulo (remap, loopback, combine) crea para sí mismo, no una aplicación."""
    props = _properties(row)
    return bool(props.get("node.link-group")
                and not (props.get("application.name") or props.get("application.process.id"))
                and (props.get("node.virtual") == "true" or props.get("pulse.module.id")))


def _stream(row, sinks, sources, *, output=True):
    properties = row.get("properties") if isinstance(row.get("properties"), dict) else {}
    target = row.get("sink" if output else "source")
    names = sinks if output else sources
    app = properties.get("application.name") or properties.get("media.name") or "Desconocido"
    return {
        "index": row.get("index"),
        "app": app,
        "binary": properties.get("application.process.binary") or "",
        "pid": properties.get("application.process.id") or "",
        "name": properties.get("media.name") or properties.get("node.name") or "",
        "node": properties.get("node.name") or "",
        "target": target,
        "target_name": names.get(target, ""),
        "serial": _serial(properties),
        "nodeId": properties.get("object.id"),
        "mute": bool(row.get("mute")),
        "volume": volume_percent(row),
        "balance": row.get("balance", 0),
        "channels": _channels(row),
    }


def snapshot(runner=_run, *, info=None):
    info = _info(runner) if info is None else info
    sinks_raw = _list("sinks", runner)
    sources_raw = _list("sources", runner)
    sink_inputs_raw = _list("sink-inputs", runner)
    source_outputs_raw = _list("source-outputs", runner)
    default_sink = info.get("default_sink_name") or ""
    default_source = info.get("default_source_name") or ""
    sinks, sink_names = [], {}
    for row in sorted(sinks_raw, key=lambda item: (_rank(item), item.get("index") or 0)):
        name = row.get("name") or ""
        sink_names[row.get("index")] = name
        levels = _channel_levels(row)
        sinks.append({
            "index": row.get("index"),
            "name": name,
            "description": row.get("description") or "",
            "label": _label(row, output=True),
            "unavailable": _ports_unavailable(row),
            "state": row.get("state") or "",
            "mute": bool(row.get("mute")),
            "volume": round(100 * max(levels) / 65536, 1) if levels else volume_percent(row),
            "balance": _balance(row),
            "channels": _channels(row),
            "default": name == default_sink,
        })
    sources, source_names = [], {}
    for row in sorted(sources_raw, key=lambda item: (str(item.get("name")).endswith(".monitor"),
                                                    _rank(item), item.get("index") or 0)):
        name = row.get("name") or ""
        source_names[row.get("index")] = name
        sources.append({
            "index": row.get("index"),
            "name": name,
            "description": row.get("description") or "",
            "label": _label(row, output=False),
            "unavailable": _ports_unavailable(row),
            "state": row.get("state") or "",
            "mute": bool(row.get("mute")),
            "volume": volume_percent(row),
            "channels": _channels(row),
            "default": name == default_source,
            "monitor": name.endswith(".monitor"),
        })
    by_index = {row.get("index"): row for row in sinks_raw}
    _distinguish([(entry, by_index[entry["index"]]) for entry in sinks])
    by_index = {row.get("index"): row for row in sources_raw}
    _distinguish([(entry, by_index[entry["index"]]) for entry in sources if not entry["monitor"]])
    # Una salida desenchufada con audio interno dirigido a ella sigue a la vista.
    busy = {row.get("sink") for row in sink_inputs_raw}
    recording = {row.get("source") for row in source_outputs_raw}
    for entries, used in ((sinks, busy), (sources, recording)):
        for entry in entries:
            entry["unavailable"] = entry["unavailable"] and entry["index"] not in used
    streams = [_stream(row, sink_names, source_names, output=True)
               for row in sink_inputs_raw if not _internal(row)]
    capture = [_stream(row, sink_names, source_names, output=False)
               for row in source_outputs_raw if not _internal(row)]
    apps = {}
    for stream in streams:
        entry = apps.setdefault(stream["app"], {"app": stream["app"], "streams": []})
        entry["streams"].append(stream)
    mono_sink = next((item for item in sinks if item["name"] == MONO_INPUT), None)
    foreign_mono = [item["name"] for item in sinks
                    if item["description"] == "Mono" and item["name"] != MONO_INPUT]
    return {
        "default_sink": default_sink,
        "default_source": default_source,
        "sinks": sinks,
        "sources": sources,
        "streams": streams,
        "capture": capture,
        "apps": list(apps.values()),
        "mono": {
            "active": mono_sink is not None,
            "sink": MONO_INPUT if mono_sink else None,
            "default": default_sink == MONO_INPUT,
            "foreign": foreign_mono,
        },
    }


def present(data):
    """Retira lo desenchufado, salvo la predeterminada; reaparece en la siguiente lectura."""
    for key, default in (("sinks", data["default_sink"]), ("sources", data["default_source"])):
        data[key] = [row for row in data[key]
                     if not row.pop("unavailable", False) or row["name"] == default]
    return data


def set_default_sink(name, runner=_run):
    name = _target(name)
    runner(["pactl", "set-default-sink", name])
    return name


def set_default_source(name, runner=_run):
    name = _target(name)
    runner(["pactl", "set-default-source", name])
    return name


def set_sink_volume(target, percent, runner=_run):
    target = _target(target)
    percent = _percent(percent)
    runner(["pactl", "set-sink-volume", target, f"{percent}%"])
    return percent


def set_sink_mute(target, muted, runner=_run):
    target = _target(target)
    runner(["pactl", "set-sink-mute", target, "1" if muted else "0"])
    return bool(muted)


def set_source_volume(target, percent, runner=_run):
    target = _target(target)
    percent = _percent(percent)
    runner(["pactl", "set-source-volume", target, f"{percent}%"])
    return percent


def set_source_mute(target, muted, runner=_run):
    target = _target(target)
    runner(["pactl", "set-source-mute", target, "1" if muted else "0"])
    return bool(muted)


def set_stream_volume(index, percent, runner=_run):
    index = _index(index)
    percent = _percent(percent)
    runner(["pactl", "set-sink-input-volume", str(index), f"{percent}%"])
    return percent


def set_stream_mute(index, muted, runner=_run):
    index = _index(index)
    runner(["pactl", "set-sink-input-mute", str(index), "1" if muted else "0"])
    return bool(muted)


def move_stream(index, sink, runner=_run):
    index = _index(index)
    sink = _target(sink)
    sinks = _list("sinks", runner)
    destination = next((row for row in sinks
                        if row.get("name") == sink or str(row.get("index")) == sink), None)
    if destination is None:
        raise ValueError(f"Destino no encontrado: {sink}")
    streams = _list("sink-inputs", runner)
    if not any(row.get("index") == index for row in streams):
        raise ValueError(f"Flujo no encontrado: {index}")
    runner(["pactl", "move-sink-input", str(index), str(destination["index"])])
    after = _list("sink-inputs", runner)
    moved = next((row for row in after if row.get("index") == index), None)
    if moved is None or moved.get("sink") != destination["index"]:
        raise RuntimeError("El flujo no quedó en el destino solicitado")
    return {"index": index, "sink_index": destination["index"],
            "sink_name": destination.get("name") or ""}


def _device(kind, target, runner):
    target = _target(target)
    row = next((item for item in _list(kind, runner)
                if item.get("name") == target or str(item.get("index")) == target), None)
    if row is None:
        raise ValueError(f"Destino no encontrado: {target}")
    return row


def _float(value, low, high, field):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not low <= value <= high:
        raise ValueError(f"{field} fuera del rango {low} a {high}")
    return float(value)


def _set_balance(row, value, runner):
    value = _float(value, -1, 1, "Balance")
    channels = _channels(row)
    levels = _channel_levels(row)
    if set(channels) != audio_effects.CHANNELS or not levels:
        raise ValueError("El balance requiere una salida estéreo FL/FR")
    peak = max(levels)
    scale = {"front-left": 1 - max(0, value), "front-right": 1 + min(0, value)}
    runner(["pactl", "set-sink-volume", row["name"],
            *(str(round(peak * scale[channel])) for channel in channels)])


def _scale_sink_volume(row, value, runner):
    percent = _percent(value)
    levels = _channel_levels(row)
    peak = max(levels, default=0)
    if not peak:
        return set_sink_volume(row["name"], percent, runner)
    volume = percent * 65536 / 100
    if len(set(levels)) > 1:
        # En el cero exacto se olvidaría el balance; 300 de 65536 es inaudible.
        volume = max(volume, 300)
    runner(["pactl", "set-sink-volume", row["name"],
            *(str(round(volume * level / peak)) for level in levels)])


def _boolean(value):
    if type(value) is not bool:
        raise ValueError("Se esperaba un booleano")
    return value


def _stream_action(req, runner, effects):
    action = req["action"]
    index = _index(req.get("index"))
    serial = req.get("serial")
    if serial is not None and (not isinstance(serial, str) or not serial.isdecimal()):
        raise ValueError("Serial de flujo inválido")
    row = next((item for item in _list("sink-inputs", runner) if item.get("index") == index), None)
    if row is None:
        raise ValueError(f"Flujo no encontrado: {index}")
    properties = row.get("properties") or {}
    observed = _serial(properties)
    if serial is not None and observed != serial:
        raise ValueError("El índice ya corresponde a otro flujo")
    if any(properties.get("node.name") == audio_effects._output_name(record)
           for record in effects.records):
        raise ValueError("El enlace privado del filtro no es un flujo de aplicación")
    if action == "streamVolume":
        set_stream_volume(index, req.get("value"), runner)
    elif action == "streamMute":
        set_stream_mute(index, _boolean(req.get("value")), runner)
    else:
        target = _device("sinks", req.get("target"), runner)
        name = effects.route_for(target["name"], row)
        destination = _device("sinks", name, runner) if name != target["name"] else target
        if observed:
            if row.get("sink") != destination["index"] and not effects.move(row, destination):
                raise RuntimeError("El flujo cambió antes de moverlo")
        else:
            move_stream(index, destination["name"], runner)


def _perform(req, runner, effects):
    action = req.get("action") if isinstance(req, dict) else None
    if action == "status":
        return
    if action == "effects":
        mono = _boolean(req.get("mono"))
        bands = req.get("bands")
        if not isinstance(bands, list) or len(bands) != len(audio_effects.FLAT):
            raise ValueError("El ecualizador requiere cinco bandas")
        effects.apply(mono, [_float(value, -12, 12, "Ganancia") for value in bands], req.get("target"))
    elif action in ("streamVolume", "streamMute", "move"):
        _stream_action(req, runner, effects)
    elif action in ("defaultSink", "sinkVolume", "sinkMute", "balance"):
        row = _device("sinks", req.get("target"), runner)
        if effects.is_private(row["name"]):
            raise ValueError("El sumidero privado no es una salida seleccionable")
        if action == "defaultSink":
            effects.select_output(row["name"])
            effects.restore_saved(row["name"])
        elif action == "sinkVolume":
            _scale_sink_volume(row, req.get("value"), runner)
        elif action == "sinkMute":
            set_sink_mute(row["name"], _boolean(req.get("value")), runner)
        else:
            _set_balance(row, req.get("value"), runner)
    elif action in ("defaultSource", "sourceVolume", "sourceMute"):
        row = _device("sources", req.get("target"), runner)
        if effects.is_private(row["name"].removesuffix(".monitor")):
            raise ValueError("El monitor privado no es una entrada seleccionable")
        if action == "defaultSource":
            set_default_source(row["name"], runner)
        elif action == "sourceVolume":
            set_source_volume(row["name"], req.get("value"), runner)
        else:
            set_source_mute(row["name"], _boolean(req.get("value")), runner)
    else:
        raise ValueError("Acción de audio desconocida")


def _effects(env):
    runner = partial(_run, env=env)
    return audio_effects.Effects(env, runner, partial(_info, runner), lambda kind: _list(kind, runner),
                                 lambda argv: _json(argv, runner))


def _error_text(error):
    if isinstance(error, subprocess.CalledProcessError) and error.stderr:
        return error.stderr.strip()
    return str(error)


def handle(req, env=None):
    env = os.environ if env is None else env
    effects = _effects(env)
    runner = effects.run
    error = ""
    try:
        with effects.locked():
            try:
                effects.recover()
                effects.fold_volume()
                _perform(req, runner, effects)
            except audio_effects.ERRORS as exc:
                error = _error_text(exc)
            info = effects.info()
            response = present(effects.describe(snapshot(runner, info=info), info))
            if error:
                response["error"] = error
            return response
    except audio_effects.ERRORS as exc:
        return {"default_sink": "", "default_source": "", "sinks": [], "sources": [],
                "streams": [], "capture": [], "apps": [], "error": error or _error_text(exc),
                "effects": {"available": False, "target": "", "mono": False,
                            "bands": list(audio_effects.FLAT), "partial": 0,
                            "reason": "Sin conexión con PipeWire", "physical": ""}}


def cleanup(env=None):
    effects = _effects(os.environ if env is None else env)
    with effects.locked(create=False):
        effects.disable(closing=True)


def restore(env=None, *, attempts=RESTORE_ATTEMPTS, delay=1, sleep=time.sleep):
    """Reaplica al iniciar sesión los efectos guardados, con reintentos acotados."""
    env = os.environ if env is None else env
    if not audio_effects.saved_effects(env):
        return True
    failure = ""
    for attempt in range(attempts):
        if attempt:
            sleep(delay)
        effects = _effects(env)
        try:
            with effects.locked():
                effects.recover()
                if effects.restore_session():
                    return True
            failure = ""
        except audio_effects.ERRORS as error:
            failure = _error_text(error)
    if failure:
        print(f"Audio: efectos no restaurados: {failure}", file=sys.stderr)
    return not failure


def mono_config():
    return """context.modules = [
    { name = libpipewire-module-filter-chain
        args = {
            node.description = "MNTG Mono"
            media.name       = "MNTG Mono"
            filter.graph = {
                nodes = [
                    { type = builtin name = copyFL label = copy }
                    { type = builtin name = copyFR label = copy }
                    {
                        name = mixL
                        type = builtin
                        label = mixer
                        control = { "Gain 1" = 0.5 "Gain 2" = 0.5 }
                    }
                    {
                        name = mixR
                        type = builtin
                        label = mixer
                        control = { "Gain 1" = 0.5 "Gain 2" = 0.5 }
                    }
                ]
                links = [
                    { output = "copyFL:Out" input = "mixL:In 1" }
                    { output = "copyFR:Out" input = "mixL:In 2" }
                    { output = "copyFL:Out" input = "mixR:In 1" }
                    { output = "copyFR:Out" input = "mixR:In 2" }
                ]
                inputs  = [ "copyFL:In" "copyFR:In" ]
                outputs = [ "mixL:Out" "mixR:Out" ]
            }
            capture.props = {
                node.name         = "mntg_mono_input"
                media.class       = "Audio/Sink"
                audio.position    = [ FL FR ]
            }
            playback.props = {
                node.name         = "mntg_mono_output"
                audio.position    = [ FL FR ]
                stream.dont-remix = true
                node.passive      = true
            }
        }
    }
]
"""


def config_path(env=None):
    env = os.environ if env is None else env
    base = env.get("XDG_CONFIG_HOME")
    root = Path(base) if base else (Path(env.get("HOME") or str(Path.home())) / ".config")
    return root / "mntg" / "audio" / "mono.conf"


def write_mono_config(env=None):
    path = config_path(env)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as output:
            output.write(mono_config())
        tmp.replace(path)
    except BaseException:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass
        raise
    return path


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    sub.add_parser("mono-config")
    sub.add_parser("restore")
    args = parser.parse_args(argv)
    try:
        if args.action == "status":
            print(json.dumps(present(snapshot()), ensure_ascii=False))
        elif args.action == "mono-config":
            path = write_mono_config()
            print(json.dumps({"config": str(path)}, ensure_ascii=False))
        elif args.action == "restore":
            return 0 if restore() else 1
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Audio: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
