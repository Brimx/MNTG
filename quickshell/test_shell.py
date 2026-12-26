"""Prueba Qt sin sockets del escritorio, sin GPU y sin acceso al bus de sistema."""
import json
from pathlib import Path
import subprocess
import tempfile
import time

from PIL import Image

base = Path(__file__).resolve().parent
def test_ipc():
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(HOME=tmp, XDG_CONFIG_HOME=tmp, XDG_RUNTIME_DIR=tmp, PATH=tmp,
                   QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", LANG="C.UTF-8",
                   DBUS_SYSTEM_BUS_ADDRESS="unix:path="+tmp+"/none",
                   DBUS_SESSION_BUS_ADDRESS="unix:path="+tmp+"/bus", MNTG_TEST="1")
        env["XDG_DATA_DIRS"] = tmp
        env["XDG_DATA_HOME"] = tmp
        (Path(tmp) / "applications").mkdir()
        (Path(tmp) / "applications/demo.desktop").write_text(
            "[Desktop Entry]\nType=Application\nName=Demo\nExec=/usr/bin/false\n")
        env["MNTG_LYRICS_DIR"] = tmp
        (Path(tmp) / "Daft Punk - Harder, Better, Faster, Stronger.lrc").write_text("[00:01.00]Una línea de prueba")
        walls = Path(tmp) / "Fondos de prueba"
        walls.mkdir()
        env["MNTG_WALLPAPERS"] = str(walls)
        Image.new("RGB", (128, 64), "#af6633").save(walls / "Cañón #1.png")
        env["MNTG_PICKERS"] = str(base.parent / "sesion" / "pickers.py")
        subprocess.run(["/usr/bin/python3", "-B", "-E", "-s", env["MNTG_PICKERS"], "store"],
                       input=b"entrada simulada", check=True, env=env, cwd=tmp, timeout=4)
        state = Path(tmp) / "mntg-recording.json"
        energy = Path(tmp) / "mntg-energy.json"
        energy.write_text(json.dumps({"locked": False}))
        env["MNTG_POWER"] = "simulated"
        env["MNTG_RECORDER"] = "simulated"
        state.write_text(json.dumps({"active": False}))
        cmd = ["/usr/bin/qs", "-p", str(base)]
        with subprocess.Popen(["/usr/bin/dbus-daemon", "--session", "--nofork",
                               "--address="+env["DBUS_SESSION_BUS_ADDRESS"]], env=env) as bus:
            try:
                time.sleep(.1)
                proc = subprocess.Popen(cmd, env=env, cwd=tmp)
                try:
                    time.sleep(1)
                    if proc.poll() is not None:
                        raise RuntimeError("Quickshell terminó antes de exponer IPC")
                    def call(method, target="desktop", *args):
                        return subprocess.check_output(["/usr/bin/qs","ipc","-p",str(base),"call",target,method,*args],
                                                       env=env, timeout=4, text=True).strip()
                    assert call("ready") == "true", "Falló la carga de datos o de la vista previa"
                    call("settings")
                    for _ in range(30):
                        if call("settingsPage") == "appearance":
                            break
                        time.sleep(.08)
                    else:
                        raise AssertionError("Ajustes no abrió por IPC")
                    call("settings")
                    assert call("settingsPage") == "appearance"
                    # Solo el bus de prueba. Comprobar sustitución y cierre por el emisor.
                    notify = ["/usr/bin/notify-send", "--print-id", "--app-name=MNTG"]
                    nid = subprocess.check_output(notify + ["Aviso"], env=env, text=True, timeout=3).strip()
                    assert nid.isdigit() and call("noticeCount") == "1"
                    replacement = subprocess.check_output(notify + ["-r", nid, "Actualizado"],
                                                          env=env, text=True, timeout=3).strip()
                    assert replacement == nid and call("noticeCount") == "1"
                    subprocess.run(["/usr/bin/gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications",
                                    "--object-path", "/org/freedesktop/Notifications",
                                    "--method", "org.freedesktop.Notifications.CloseNotification", nid],
                                   env=env, check=True, timeout=3, capture_output=True)
                    assert call("noticeCount") == "0"
                    assert call("rec") == "false"
                    new = state.with_suffix(".new")
                    new.write_text(json.dumps({"active": True}))
                    new.replace(state)
                    time.sleep(.25)
                    assert call("rec") == "true", "El indicador REC no respondió al cambio de archivo"
                    for method, expected in (("control","control"),("alerts","alerts"),("close","closed")):
                        call(method)
                        assert call("current") == expected
                    assert subprocess.check_output(["/usr/bin/qs","ipc","-p",str(base),"call","drawers","isOpen","launcher"],
                                                   env=env, timeout=4, text=True).strip() == "0"
                    subprocess.check_output(["/usr/bin/qs","ipc","-p",str(base),"call","drawers","toggle","launcher"],
                                            env=env, timeout=4, text=True)
                    assert subprocess.check_output(["/usr/bin/qs","ipc","-p",str(base),"call","drawers","isOpen","launcher"],
                                                   env=env, timeout=4, text=True).strip() == "1"
                    listed = subprocess.check_output(["/usr/bin/qs","ipc","-p",str(base),"call","drawers","list"],
                                                     env=env, timeout=4, text=True)
                    assert "launcher" in listed
                    for _ in range(35):
                        if call("launcherReady") == "true":
                            break
                        time.sleep(.08)
                    else:
                        raise AssertionError("Falló el catálogo del lanzador")
                    subprocess.check_output(["/usr/bin/qs","ipc","-p",str(base),"call","drawers","closeAll"],
                                            env=env, timeout=4, text=True)
                    assert subprocess.check_output(["/usr/bin/qs","ipc","-p",str(base),"call","drawers","isOpen","launcher"],
                                                   env=env, timeout=4, text=True).strip() == "0"
                    call("toggle", "drawers", "control")
                    assert call("current") == "control"
                    call("alerts")
                    assert call("isOpen", "drawers", "control") == "0"
                    assert call("isOpen", "drawers", "alerts") == "1"
                    call("toggle", "drawers", "gamebar")
                    assert call("current") == "gamebar"
                    for _ in range(20):
                        if call("gameReady") == "true":
                            break
                        time.sleep(.08)
                    else:
                        raise AssertionError("Gamebar sin respuesta por IPC")
                    call("toggle", "drawers", "clock")
                    assert call("current") == "clock"
                    call("testMusic", "desktop", "1")
                    for _ in range(20):
                        time.sleep(.08)
                        if call("testMusic", "desktop", "-1") == "ready":
                            break
                    else:
                        raise AssertionError("Falló la letra local por IPC")
                    assert call("testMusic", "desktop", "0") == "off"
                    call("closeAll", "drawers")
                    assert call("current") == "closed"
                    call("toggle", "overview")
                    assert call("current") == "overview"
                    for locked in (True, False):
                        new.write_text(json.dumps({"locked": locked}))
                        new.replace(energy)
                        time.sleep(.25)
                        assert call("current") == "closed"
                        if locked:
                            call("settings")
                            assert call("settingsPage") == "closed"
                            call("toggle", "overview")
                            assert call("current") == "closed"
                        call("alerts")
                        assert call("current") == ("closed" if locked else "alerts")
                    call("toggle", "overview")
                    assert call("current") == "overview"
                    assert call("isOpen", "drawers", "alerts") == "0"
                    call("toggle", "overview")
                    assert call("current") == "closed"
                    for kind in ("clipboard", "emoji", "clipboard"):
                        call("toggle", "drawers", kind)
                        assert call("current") == kind
                        for _ in range(20):
                            time.sleep(.08)
                            if call("pickerReady") == "true":
                                break
                        else:
                            raise AssertionError("No se cargó " + kind)
                    call("close")
                    assert call("pickerReady") == "false"
                    call("toggle", "drawers", "clipboard")
                    assert call("current") == "clipboard"
                    call("toggle", "drawers", "control")
                    assert call("current") == "control"
                    listed = call("list", "drawers")
                    assert "control" in listed and "clipboard" in listed
                    assert call("isOpen", "drawers", "clipboard") == "1"
                    call("closePage", "drawers", "control")
                    assert call("current") == "clipboard"
                    call("closePage", "drawers", "clipboard")
                    assert call("current") == "closed"
                    call("toggle", "drawers", "osd")
                    assert call("isOpen", "drawers", "osd") == "1"
                    call("toggle", "drawers", "osd")
                    assert call("isOpen", "drawers", "osd") == "0"
                    call("toggle", "drawers", "appearance")
                    assert call("current") == "appearance"
                    for _ in range(25):
                        time.sleep(.08)
                        if call("appearanceReady") == "true":
                            break
                    else:
                        raise AssertionError("No se cargó la paleta del fondo de prueba")
                    call("close")
                    assert not (Path(tmp) / "mntg/state/appearance.json").exists()
                    assert not (Path(tmp) / "mntg/generated/appearance.lua").exists()
                    print("IPC correcto")
                finally:
                    proc.terminate()
                    proc.wait(timeout=4)
            finally:
                bus.terminate()


if __name__ == "__main__":
    test_ipc()
