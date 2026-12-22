"""Prueba manual de carga en un servidor sin hardware ni gestor de políticas."""
from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import tempfile
import time

import audio_effects


@contextmanager
def client(env, name, config):
    path = Path(env["HOME"]) / name
    audio_effects._state_write(path, config)
    with subprocess.Popen(["/usr/bin/pipewire", "-c", str(path)], env=env,
                          stdin=subprocess.DEVNULL, cwd=env["HOME"]) as proc:
        try:
            yield proc
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()


def check():
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(HOME=tmp, XDG_RUNTIME_DIR=tmp, PIPEWIRE_RUNTIME_DIR=tmp,
                   PIPEWIRE_CONFIG_DIR=tmp, PATH="/usr/bin", LANG="C.UTF-8")
        (Path(tmp) / "client.conf").write_bytes(Path("/usr/share/pipewire/client.conf").read_bytes())
        config = {"context.properties": {"core.daemon": True, "core.name": "pipewire-0"},
                  "context.spa-libs": {"support.*": "support/libspa-support",
                                       "audio.convert.*": "audioconvert/libspa-audioconvert"},
                  "context.modules": [{"name": "libpipewire-module-" + mod} for mod in
                                      ("protocol-native", "metadata", "client-node", "access",
                                       "spa-node-factory", "adapter", "link-factory")]}
        with client(env, "private.conf", config) as server:
            for _ in range(60):
                if (Path(tmp) / "pipewire-0").is_socket():
                    break
                time.sleep(.025)
            else:
                raise RuntimeError("Servidor privado no disponible")
            for mono in (False, True):
                record = dict(id="0"*32, targetSerial="999999", mono=mono, bands=[-3, 0, 1, 0, 3])
                with client(env, "filter.conf", audio_effects.filter_config(record)) as effect:
                    for _ in range(30):
                        time.sleep(.05)
                        if server.poll() is not None or effect.poll() is not None:
                            raise RuntimeError("No se cargó el filtro")
                        graph = json.loads(subprocess.check_output(
                            ["/usr/bin/pw-dump", "-N"], env=env, timeout=2))
                        names = {node["info"]["props"].get("node.name") for node in graph
                                 if node["type"] == "PipeWire:Interface:Node"}
                        if {audio_effects._sink_name(record), audio_effects._output_name(record)} <= names:
                            break
                    else:
                        raise RuntimeError("Faltan nodos del filtro")
                print("Filtro privado cargado", "mono + EQ" if mono else "EQ estéreo")


if __name__ == "__main__":
    check()
