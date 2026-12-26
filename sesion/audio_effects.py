"""Cliente privado de filtro PipeWire y diario de recuperación de sus rutas."""

from contextlib import contextmanager
import fcntl
import json
import math
import os
from pathlib import Path
import re
import select
import shutil
import signal
import subprocess
import sys
import sysconfig
import tempfile
import time
import uuid

FREQUENCIES = (60, 250, 1000, 4000, 12000)
FLAT = (0,) * len(FREQUENCIES)
UNITY = 65536
CHANNELS = {"front-left", "front-right"}
DEFAULT_KEY = "default.configured.audio.sink"
FILTER_MODULE = "libpipewire-module-filter-chain"
ERRORS = (OSError, ValueError, RuntimeError, subprocess.SubprocessError)
_children = {}


def _module_available(env):
    override = env.get("PIPEWIRE_MODULE_DIR")
    multiarch = sysconfig.get_config_var("MULTIARCH")
    roots = (Path(override),) if override else (
        Path("/usr/lib/pipewire-0.3"), Path("/usr/lib64/pipewire-0.3"),
        Path("/usr/lib") / (multiarch or "") / "pipewire-0.3",
    )
    return any((root / (FILTER_MODULE + ".so")).is_file() for root in roots)


def _sink_name(record):
    return "mntg_effect_" + record["id"] + "_sink"


def _output_name(record):
    return "mntg_effect_" + record["id"] + "_out"


def filter_config(record):
    graph = {"nodes": [], "links": [], "inputs": [], "outputs": []}
    nodes, links = graph["nodes"], graph["links"]

    def add(name, label, control=None):
        node = {"type": "builtin", "name": name, "label": label}
        if control is not None:
            node["control"] = control
        nodes.append(node)
        return name

    def connect(source, input_port):
        links.append({"output": source + ":Out", "input": input_port})

    for side in ("L", "R"):
        graph["inputs"].append(add("input" + side, "copy") + ":In")

    for side in ("L", "R"):
        previous = "input" + side
        if record["mono"]:
            previous = add("mix" + side, "mixer", {"Gain 1": 0.5, "Gain 2": 0.5})
            connect("inputL", previous + ":In 1")
            connect("inputR", previous + ":In 2")

        for index, (frequency, gain) in enumerate(zip(FREQUENCIES, record["bands"])):
            band = add(f"eq{side}{index}", "bq_peaking",
                       {"Freq": frequency, "Q": 1.0, "Gain": gain})
            connect(previous, band + ":In")
            previous = band
        graph["outputs"].append(previous + ":Out")

    return {
        "context.spa-libs": {"audio.convert.*": "audioconvert/libspa-audioconvert",
                             "support.*": "support/libspa-support"},
        "context.modules": [
            {"name": "libpipewire-module-protocol-native"},
            {"name": "libpipewire-module-client-node"},
            {"name": "libpipewire-module-adapter"},
            {"name": FILTER_MODULE, "args": {
                "node.description": "Efectos de MNTG", "filter.graph": graph,
                "audio.channels": 2, "audio.position": ["FL", "FR"],
                # Quickshell localiza por node.nick la salida física que gobierna el volumen.
                "capture.props": {"node.name": _sink_name(record), "node.nick": record["target"],
                                  "media.class": "Audio/Sink", "node.virtual": True,
                                  "priority.session": 0},
                "playback.props": {"node.name": _output_name(record),
                                   "target.object": record["targetSerial"],
                                   "node.passive": True, "node.dont-fallback": True,
                                   "node.dont-move": True, "node.linger": True,
                                   "stream.dont-remix": True},
            }},
        ],
    }


def _props(obj):
    return obj.get("info", {}).get("props", {})


class Graph:
    def __init__(self, objects):
        self.objects = objects
        self.nodes = {str(obj["id"]): _props(obj) for obj in objects
                      if obj.get("type") == "PipeWire:Interface:Node"}
        self.devices = {str(obj["id"]): _props(obj) for obj in objects
                        if obj.get("type") == "PipeWire:Interface:Device"}
        self.ports = {str(obj["id"]): _props(obj) for obj in objects
                      if obj.get("type") == "PipeWire:Interface:Port"}

    def behind(self, name, seen=()):
        """Salida física en la que desemboca un sumidero virtual (remap, loopback)."""
        if self.physical(name):
            return name
        group = next((props.get("node.link-group") for props in self.nodes.values()
                      if props.get("node.name") == name), None)
        if not group or group in seen:
            return ""
        members = {key: props for key, props in self.nodes.items()
                   if props.get("node.link-group") == group and props.get("node.name") != name}
        targets = [str(obj["info"]["input-node-id"]) for obj in self.objects
                   if obj.get("type") == "PipeWire:Interface:Link"
                   and str(obj["info"]["output-node-id"]) in members]
        names = [self.nodes.get(key, {}).get("node.name") for key in targets]
        # Sin enlaces activos todavía queda el destino declarado por el módulo.
        wanted = {str(props.get("target.object")) for props in members.values()
                  if props.get("target.object") is not None}
        names += [props.get("node.name") for props in self.nodes.values()
                  if {str(props.get("node.name")), str(props.get("object.serial"))} & wanted]
        for candidate in names:
            if found := self.behind(candidate, (*seen, group)):
                return found
        return ""

    def physical(self, name):
        for node in self.nodes.values():
            device = self.devices.get(str(node.get("device.id")), {})
            if (name and node.get("node.name") == name and node.get("media.class") == "Audio/Sink"
                    and device.get("device.api") in {"alsa", "bluez5"}):
                return str(node.get("object.serial") or "")
        return ""

    def linked(self, record):
        output = _output_name(record)
        destinations = [
            str(obj["info"]["input-node-id"]) for obj in self.objects
            if obj.get("type") == "PipeWire:Interface:Link"
            and self.nodes.get(str(obj["info"]["output-node-id"]), {}).get("node.name") == output
        ]
        if not destinations or any(
            str(self.nodes.get(node, {}).get("object.serial")) != record["targetSerial"]
            for node in destinations
        ):
            return False

        pairs = set()
        for obj in self.objects:
            if obj.get("type") != "PipeWire:Interface:Link":
                continue
            info = obj["info"]
            if (self.nodes.get(str(info["output-node-id"]), {}).get("node.name") == output
                    and info.get("state") in {"paused", "active"}):
                source = self.ports.get(str(info["output-port-id"]), {}).get("audio.channel")
                target = self.ports.get(str(info["input-port-id"]), {}).get("audio.channel")
                pairs.add((source, target))
        return pairs == {("FL", "FL"), ("FR", "FR")}

    def preferred(self):
        for obj in self.objects:
            if (obj.get("type") == "PipeWire:Interface:Metadata"
                    and obj.get("props", _props(obj)).get("metadata.name") == "default"):
                for entry in obj.get("metadata", []):
                    if entry.get("subject") == 0 and entry.get("key") == DEFAULT_KEY:
                        value = entry.get("value")
                        if isinstance(value, str):
                            value = json.loads(value)
                        if isinstance(value, dict):
                            return value.get("name") or ""
                return ""
        raise RuntimeError("PipeWire no expone los destinos preferidos")


def _state_write(path, value):
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                     delete=False) as output:
        temp = Path(output.name)
        try:
            # PipeWire necesita separación entre el cierre de args y el del módulo.
            json.dump(value, output, indent=2)
            output.flush()
            temp.replace(path)
        finally:
            temp.unlink(missing_ok=True)


def _saved_path(env):
    base = env.get("XDG_CONFIG_HOME") or (env.get("HOME") and str(Path(env["HOME"]) / ".config"))
    return Path(base) / "mntg" / "audio.json" if base and base.startswith("/") else None


def _valid_entry(value):
    return (isinstance(value, dict) and set(value) == {"mono", "bands"}
            and type(value["mono"]) is bool
            and isinstance(value["bands"], list) and len(value["bands"]) == len(FREQUENCIES)
            and all(type(gain) in (int, float) and math.isfinite(gain) and -12 <= gain <= 12
                    for gain in value["bands"]))


def saved_effects(env):
    """Efectos guardados por salida física. Un archivo ilegible o alterado cuenta como vacío."""
    path = _saved_path(env)
    if path is None:
        return {}
    try:
        with path.open("rb") as source:
            data = json.loads(source.read(65536))
        sinks = data["sinks"]
        if (set(data) != {"version", "sinks"} or data["version"] != 1 or not isinstance(sinks, dict)
                or not all(name and _valid_entry(entry) for name, entry in sinks.items())):
            raise ValueError("formato no reconocido")
        return sinks
    except FileNotFoundError:
        return {}
    except (OSError, ValueError, TypeError, KeyError, RecursionError) as error:
        print(f"Audio: se ignora {path}: {error}", file=sys.stderr)
        return {}


def _stream_serial(row):
    serial = (row.get("properties") or {}).get("object.serial")
    return str(serial) if serial is not None else ""


def _eligible(row, owned_outputs):
    props = row.get("properties") or {}
    layout = row.get("channel_map") or ",".join(row.get("volume", {}))
    audio_format = row.get("format")
    return (_stream_serial(row)
            and props.get("node.name") not in owned_outputs
            and set(layout.split(",")) in ({"mono"}, CHANNELS)
            and isinstance(audio_format, str) and audio_format.split(",", 1)[0] == "pcm")


class Effects:
    def __init__(self, env, runner, info, list_rows, read_json):
        self.env = env
        self.run = runner
        self.info = info
        self.list = list_rows
        self.read_json = read_json
        runtime = env.get("XDG_RUNTIME_DIR", "")
        self.root = Path(runtime) / "mntg-audio" if runtime.startswith("/") else None
        self.state = {"active": None, "pending": None}

    @contextmanager
    def locked(self, *, create=True):
        if self.root is None or (not create and not self.root.exists()):
            yield
            return
        self.root.mkdir(mode=0o700, exist_ok=True)
        stat = self.root.lstat()
        if (not self.root.is_dir() or self.root.is_symlink()
                or stat.st_uid != os.getuid() or stat.st_mode & 0o077):
            raise RuntimeError("Runtime de audio inseguro")
        fd = os.open(self.root / "lock", os.O_CREAT | os.O_NOFOLLOW | os.O_RDWR, 0o600)
        with os.fdopen(fd, "r+") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            path = self.root / "state.json"
            if path.exists():
                self.state = json.loads(path.read_text(encoding="utf-8"))
                for record in self.records:
                    if not re.fullmatch(r"[a-f0-9]{32}", record["id"]):
                        raise ValueError("Diario de audio inválido")
            try:
                yield
            finally:
                fcntl.flock(lock, fcntl.LOCK_UN)

    @property
    def records(self):
        return [record for record in self.state.values() if record is not None]

    def _save(self):
        _state_write(self.root / "state.json", self.state)

    def graph(self):
        return Graph(self.read_json(["pw-dump", "-N"]))

    def _supported(self, info):
        env = self.env
        return (self.root is not None and self.root.parent.is_dir()
                and "PipeWire" in (info.get("server_name") or "")
                and all(shutil.which(exe, path=env.get("PATH", os.defpath))
                        for exe in ("pipewire", "pw-dump"))
                and _module_available(env))

    def _path(self, record):
        return self.root / record["id"]

    def _launch(self, record):
        folder = self._path(record)
        folder.mkdir(mode=0o700)
        config = folder / "filter.conf"
        _state_write(config, filter_config(record))
        with (folder / "filter.log").open("wb") as log:
            proc = subprocess.Popen(["pipewire", "-c", str(config)], start_new_session=True,
                                    env=dict(self.env, PIPEWIRE_CONFIG_DIR=str(folder)),
                                    stdin=subprocess.DEVNULL, stdout=log, stderr=log)
        _children[proc.pid] = proc
        record["pid"] = proc.pid
        self._save()

    def _pids(self, record):
        pid = record.get("pid")
        if isinstance(pid, int) and pid > 0:
            return [pid]
        # Recupera el intervalo en que terminó el helper antes de escribir el PID.
        return [int(entry.name) for entry in Path("/proc").iterdir() if entry.name.isdecimal()]

    def _stop(self, record):
        path = self._path(record)
        config = os.fsencode(path / "filter.conf")
        for pid in self._pids(record):
            try:
                fd = os.pidfd_open(pid)
            except (FileNotFoundError, ProcessLookupError, PermissionError):
                continue
            try:
                cmdline = (Path("/proc") / str(pid) / "cmdline").read_bytes().split(b"\0")
                if cmdline[1:3] != [b"-c", config] or Path(os.fsdecode(cmdline[0])).name != "pipewire":
                    continue
                signal.pidfd_send_signal(fd, signal.SIGTERM)
                poll = select.poll()
                poll.register(fd, select.POLLIN)
                if not poll.poll(1000):
                    signal.pidfd_send_signal(fd, signal.SIGKILL)
                    if not poll.poll(1000):
                        raise RuntimeError("No se pudo terminar el filtro de MNTG")
            except (FileNotFoundError, ProcessLookupError, PermissionError):
                pass
            finally:
                os.close(fd)
                if (proc := _children.pop(pid, None)) is not None:
                    proc.poll()
        if path.exists():
            shutil.rmtree(path)

    def _ready(self, record):
        deadline = time.monotonic() + 3
        proc = _children[record["pid"]]
        while time.monotonic() < deadline:
            if proc.poll() is not None:
                detail = (self._path(record) / "filter.log").read_text(errors="replace").strip()
                raise RuntimeError("PipeWire no inició el filtro privado" + (f": {detail[-500:]}" if detail else ""))
            if self._pactl_sink(_sink_name(record)) and self.graph().linked(record):
                return
            time.sleep(.05)
        raise RuntimeError("El filtro no obtuvo los dos enlaces con la salida física")

    def _pactl_sink(self, name):
        return next((row for row in self.list("sinks") if row.get("name") == name), None)

    def is_private(self, name):
        return any(_sink_name(record) == name for record in self.records)

    def fold_volume(self):
        """Pasa a la salida física lo que otra aplicación cambie en el volumen del filtro.

        El filtro mezcla a mono después de su propio volumen: un balance puesto ahí se
        perdería, y todo se perdería al recrearlo.
        """
        active = self.state["active"]
        if not active:
            return
        sinks = {row.get("name"): row for row in self.list("sinks")}
        source, target = sinks.get(_sink_name(active)), sinks.get(active["target"])
        if not source or not target:
            return
        mine, theirs = ({channel: value.get("value") for channel, value in (row.get("volume") or {}).items()}
                        for row in (source, target))
        if set(mine) != CHANNELS or set(theirs) != CHANNELS:
            return
        if any(value != UNITY for value in mine.values()):
            channels = target["channel_map"].split(",") if target.get("channel_map") else list(theirs)
            self.run(["pactl", "set-sink-volume", target["name"],
                      *(str(min(UNITY, round(theirs[channel] * mine[channel] / UNITY))) for channel in channels)])
            self.run(["pactl", "set-sink-volume", source["name"], "100%"])
        if source.get("mute"):
            self.run(["pactl", "set-sink-mute", target["name"], "1"])
            self.run(["pactl", "set-sink-mute", source["name"], "0"])

    def route_for(self, name, row):
        active = self.state["active"]
        if (active and name == active["target"] and self.graph().linked(active)
                and _eligible(row, {_output_name(active)})):
            return _sink_name(active)
        return name

    def select_output(self, name):
        active = self.state["active"]
        if not active:
            self._default(name)
        elif name != active["target"] or self.info().get("default_sink_name") != _sink_name(active):
            self._restore(active, destination=name)
            self.state["active"] = None
            self._save()

    def move(self, row, destination):
        return self._move(row, row.get("sink"), destination["index"])

    def _default(self, name):
        self.run(["pactl", "set-default-sink", name])
        if name == "@NONE@":
            return
        deadline = time.monotonic() + 1
        while time.monotonic() < deadline:
            if self.info().get("default_sink_name") == name:
                return
            time.sleep(.05)
        raise RuntimeError("PipeWire no confirmó el destino preferido")

    def _move(self, initial, source, destination):
        index = initial["index"]
        serial = _stream_serial(initial)
        if not serial:
            return False
        before = next((row for row in self.list("sink-inputs") if row["index"] == index), None)
        if before is None or _stream_serial(before) != serial or before.get("sink") != source:
            return False
        self.run(["pactl", "move-sink-input", str(index), str(destination)])
        after = next((row for row in self.list("sink-inputs") if row["index"] == index), None)
        if after and _stream_serial(after) == serial and after.get("sink") != destination:
            raise RuntimeError("PipeWire no confirmó el destino del flujo")
        return True

    def _restore(self, record, fallback=None, *, closing=False, destination=None):
        if not record.get("routed"):
            self._stop(record)
            return
        name = _sink_name(record)
        current = self._pactl_sink(name)
        graph = self.graph()
        previous = self._pactl_sink(_sink_name(fallback)) if fallback else None
        physical = graph.physical(record["target"]) == record["targetSerial"]
        if not previous and physical:
            previous = self._pactl_sink(record["target"])
        if destination:
            previous = self._pactl_sink(destination)
            if not previous:
                raise RuntimeError("El destino de audio desapareció")
            self._default(destination)
        elif graph.preferred() == name:
            if fallback and previous and previous["name"] == _sink_name(fallback):
                self._default(previous["name"])
            elif previous or closing or not current:
                preferred = record["preferred"]
                self._default(preferred if preferred and self._pactl_sink(preferred) else "@NONE@")
        if current and previous:
            for row in self.list("sink-inputs"):
                if row.get("sink") == current["index"]:
                    self._move(row, current["index"], previous["index"])
        if current and not previous and not closing:
            raise RuntimeError("La salida física desapareció. El filtro queda suspendido")
        self._stop(record)

    def recover(self):
        if pending := self.state["pending"]:
            self._restore(pending, self.state["active"])
            self.state["pending"] = None
            self._save()

    def disable(self, *, closing=False):
        failure = None
        for key in ("pending", "active"):
            if not (record := self.state[key]):
                continue
            fallback = self.state["active"] if key == "pending" else None
            try:
                self._restore(record, fallback, closing=closing)
            except ERRORS as error:
                if not closing:
                    raise
                # El cierre debe retirar el cliente incluso si el servidor ya no responde.
                self._stop(record)
                failure = failure or error
            self.state[key] = None
            self._save()
        if failure:
            raise failure

    def apply(self, mono, bands, expected_target=None):
        previous = self.state["active"]
        info = self.info()
        current_default = info.get("default_sink_name")
        actual = previous["target"] if previous and current_default == _sink_name(previous) else current_default
        if expected_target is not None and expected_target != actual:
            raise RuntimeError("La salida cambió antes de aplicar los efectos")
        if not mono and bands == list(FLAT):
            self.disable()
            self._remember(actual, mono, bands)
            return
        if previous and current_default != _sink_name(previous):
            self.disable()
            previous = None
        if not self._supported(info):
            raise RuntimeError("Los efectos requieren PipeWire y el módulo filter-chain")
        target = previous["target"] if previous else current_default
        graph = self.graph()
        serial = graph.physical(target)
        sink = self._pactl_sink(target)
        if not serial or not sink or set(sink.get("volume", {})) != CHANNELS:
            raise RuntimeError("Los efectos requieren una salida física estéreo")
        if previous and (serial != previous["targetSerial"] or not graph.linked(previous)):
            raise RuntimeError("El filtro perdió su enlace con la salida física")
        if previous and previous["mono"] == mono and previous["bands"] == bands:
            self._remember(target, mono, bands)
            return

        source = self._pactl_sink(current_default)
        record = {"id": uuid.uuid4().hex, "target": target, "targetSerial": serial,
                  "mono": mono, "bands": bands,
                  "preferred": previous["preferred"] if previous else graph.preferred()}
        self.state["pending"] = record
        self._save()
        try:
            self._launch(record)
            self._ready(record)
            if self.info().get("default_sink_name") != current_default:
                raise RuntimeError("El destino preferido cambió durante la preparación")
            out = {_output_name(record)}
            if previous:
                out.add(_output_name(previous))
            if not source:
                raise RuntimeError("La salida original desapareció durante la preparación")
            streams = [row for row in self.list("sink-inputs") if row.get("sink") == source["index"]]
            destination = self._pactl_sink(_sink_name(record))
            if not destination:
                raise RuntimeError("PipeWire retiró el filtro antes de cambiar el destino")
            # Neutro: el volumen y el balance siguen en la salida física.
            self.run(["pactl", "set-sink-volume", destination["name"], "100%"])
            record["routed"] = True
            self._save()
            self._default(destination["name"])
            for row in streams:
                # El flujo de un módulo conserva su destino; moverlo lo dejaría recordado.
                if _eligible(row, out) and not (row.get("properties") or {}).get("node.link-group"):
                    self._move(row, source["index"], destination["index"])
            ineligible = {_stream_serial(row) for row in streams if not _eligible(row, out)}
            if any(row.get("sink") == destination["index"] and _stream_serial(row) in ineligible
                   for row in self.list("sink-inputs")):
                raise RuntimeError("WirePlumber redirigió un flujo no compatible con los efectos")
        except ERRORS:
            self.recover()
            raise
        if previous:
            self._stop(previous)
        self.state["active"], self.state["pending"] = record, None
        self._save()
        self._remember(target, mono, bands)

    def _remember(self, name, mono, bands):
        path = _saved_path(self.env)
        if path is None or not name:
            return
        sinks = saved_effects(self.env)
        if mono or list(bands) != list(FLAT):
            sinks[name] = {"mono": mono, "bands": list(bands)}
        elif sinks.pop(name, None) is None:
            return
        try:
            path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            # NamedTemporaryFile crea con 0600 y el reemplazo es atómico.
            _state_write(path, {"version": 1, "sinks": sinks})
        except OSError as error:
            # El audio ya quedó como se pidió; solo se pierde la memoria para el próximo inicio.
            print(f"Audio: no se guardaron los efectos: {error}", file=sys.stderr)

    def restore_saved(self, name):
        """Reaplica lo guardado para una salida física estéreo; en otra no hace nada."""
        entry = saved_effects(self.env).get(name)
        if not entry:
            return False
        sink = self._pactl_sink(name)
        if (not sink or set(sink.get("volume", {})) != CHANNELS
                or not self._supported(self.info()) or not self.graph().physical(name)):
            return False
        try:
            self.apply(entry["mono"], list(entry["bands"]), name)
        except ERRORS as error:
            raise RuntimeError(f"Efectos no restaurados: {error}") from error
        return True

    def restore_session(self):
        """Un intento de restauración; False pide volver a probar más tarde."""
        saved = saved_effects(self.env)
        default = self.info().get("default_sink_name") or ""
        active = self.state["active"]
        if active and default == _sink_name(active):
            default = active["target"]
        if default in saved:
            return self.restore_saved(default)
        if not default or default in ("@DEFAULT_SINK@", "auto_null"):
            return False
        # Mientras falte la salida preferida o alguna guardada, la predeterminada es provisional.
        preferred = self.graph().preferred()
        return preferred in ("", default) and all(self._pactl_sink(name) for name in saved)

    def describe(self, data, info):
        default = data["default_sink"]
        known = {_sink_name(record): record for record in self.records}
        record = known.get(default)
        target = record["target"] if record else default
        available, linked, reason, physical = False, False, "", ""
        rows = {row["name"]: row for row in data["sinks"]}
        row = rows.get(target)
        if not self._supported(info):
            reason = "Los efectos requieren PipeWire con filter-chain"
        elif not row:
            reason = "No hay una salida de audio"
        else:
            try:
                graph = self.graph()
                graph.preferred()
                real = bool(graph.physical(target))
                available = real and set(row["channels"]) == CHANNELS
                linked = available and record is not None and graph.linked(record)
                if not real:
                    reason = f"«{row.get('label') or target}» es una salida virtual"
                    behind = graph.behind(target)
                    if set(rows.get(behind, {}).get("channels", ())) == CHANNELS:
                        physical = behind
                elif len(row["channels"]) == 1:
                    reason = "Salida de un solo canal: no hay nada que mezclar"
                elif not available:
                    reason = "Los efectos solo admiten salidas estéreo"
            except ERRORS:
                available, reason = False, "No se pudo leer PipeWire"
        output = {_output_name(item) for item in self.records}
        partial = sum(row["target_name"] == target and row["node"] not in output
                      for row in data["streams"]) if linked else 0
        data["effects"] = {
            "available": available, "target": target,
            "mono": bool(linked and record["mono"]),
            "bands": list(record["bands"] if linked else FLAT),
            "partial": partial, "reason": reason, "physical": physical,
        }
        if record and not linked:
            data.setdefault("error", "El filtro está suspendido porque perdió su enlace físico")
        data["default_sink"] = target
        data["sinks"] = [row for row in data["sinks"] if row["name"] not in known]
        data["sources"] = [row for row in data["sources"]
                           if row["name"].removesuffix(".monitor") not in known]
        index = {row["name"]: row["index"] for row in data["sinks"]}
        for row in data["sinks"]:
            row["default"] = row["name"] == target
        data["streams"] = [row for row in data["streams"] if row["node"] not in output]
        apps = {}
        for stream in data["streams"]:
            if stream["target_name"] in known:
                stream["target_name"] = known[stream["target_name"]]["target"]
                stream["target"] = index.get(stream["target_name"])
            entry = apps.setdefault(stream["app"], {"app": stream["app"], "streams": []})
            entry["streams"].append(stream)
        data["apps"] = list(apps.values())
        return data
