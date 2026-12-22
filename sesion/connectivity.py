"""Conectividad MNTG: NetworkManager y BlueZ sin secretos en argv."""
import argparse
import ipaddress
import json
import os
import re
import subprocess
import sys

NMCLI = "/usr/bin/nmcli"
BLUETOOTHCTL = "/usr/bin/bluetoothctl"
BUSCTL = "/usr/bin/busctl"
MAC_RE = re.compile(r"^[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}$")
WIFI_ICONS = ["wifi-0", "wifi-1", "wifi-2", "wifi-3", "wifi-4"]
BT_ICON_RULES = [
    (("headset", "headphones"), "headphones"),
    (("audio",), "speaker"),
    (("phone",), "smartphone"),
    (("mouse",), "mouse"),
    (("keyboard",), "keyboard"),
]
EDIT_FIELDS = {
    "autoconnect": ("connection.autoconnect", "bool"),
    "ipv4_method": ("ipv4.method", "method"),
    "ipv4_addresses": ("ipv4.addresses", "addresses"),
    "ipv4_gateway": ("ipv4.gateway", "ipv4_optional"),
    "ipv4_dns": ("ipv4.dns", "dns"),
}
SECRET_FIELDS = {"psk", "password", "wifi_sec_psk", "wifi-sec.psk", "802_1x",
                 "802-1x", "secrets", "wifi_sec", "wifi-sec"}


def _run(argv, input_data=None, env=None):
    environment = dict(os.environ)
    environment["LC_ALL"] = "C"
    if env:
        environment.update(env)
    return subprocess.run(argv, check=True, capture_output=True, text=True,
                          input=input_data, timeout=8, env=environment)


def _split_nmcli(line):
    fields, current = [], []
    escaped = False
    for char in line:
        if escaped:
            current.append(char)
            escaped = False
        elif char == "\\":
            escaped = True
        elif char == ":":
            fields.append("".join(current))
            current = []
        else:
            current.append(char)
    if escaped:
        current.append("\\")
    fields.append("".join(current))
    return fields


def _truth(value):
    return str(value).strip().casefold() in {"1", "true", "yes", "sí", "si", "*"}


def _mac(value):
    if not isinstance(value, str) or not MAC_RE.fullmatch(value):
        raise ValueError("Dirección Bluetooth inválida")
    return value.upper()


def _safe_name(value, label="Nombre"):
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{label} inválido")
    if "\x00" in value or any(char in value for char in "\r\n") or value.startswith("-"):
        raise ValueError(f"{label} inválido")
    return value


def wifi_icon(strength, secured=False):
    try:
        strength = int(strength)
    except (TypeError, ValueError):
        strength = 0
    level = max(0, min(4, strength // 20))
    return WIFI_ICONS[level]


def bluetooth_icon(icon, uuids=(), name=""):
    text = str(icon or "").casefold()
    for needles, result in BT_ICON_RULES:
        if any(needle in text for needle in needles):
            return result
    if not text:
        lowered = str(name or "").casefold()
        if any(word in lowered for word in ("airpods", "headphone", "headset", "audífono", "auricular")):
            return "headphones"
        if any(word in lowered for word in ("speaker", "parlante", "bocina")):
            return "speaker"
        if any(word in lowered for word in ("mouse", "ratón")):
            return "mouse"
        if "keyboard" in lowered or "teclado" in lowered:
            return "keyboard"
        uuid_text = " ".join(str(item) for item in uuids).casefold()
        if "0000110b" in uuid_text or "0000110a" in uuid_text or "0000111e" in uuid_text:
            return "speaker"
        if "0000110e" in uuid_text:
            return "headphones"
    return "bluetooth"


def wifi_enabled(runner=_run):
    result = runner([NMCLI, "radio", "wifi"])
    return str(getattr(result, "stdout", result)).strip().casefold() == "enabled"


def wifi_switch(enabled, runner=_run):
    runner([NMCLI, "radio", "wifi", "on" if enabled else "off"])
    return bool(enabled)


def wifi_rescan(runner=_run):
    runner([NMCLI, "device", "wifi", "rescan"])
    return True


def saved_connections(runner=_run):
    result = runner([NMCLI, "-t", "-f", "NAME,UUID,TYPE,DEVICE,AUTOCONNECT", "connection", "show"])
    connections = []
    for line in str(getattr(result, "stdout", result)).splitlines():
        if not line.strip():
            continue
        fields = _split_nmcli(line)
        if len(fields) < 5:
            continue
        name, uuid, kind, device, autoconnect = fields[:5]
        connections.append({
            "name": name,
            "uuid": uuid,
            "type": kind,
            "device": None if device in {"", "--"} else device,
            "autoconnect": _truth(autoconnect),
            "wireless": kind in {"802-11-wireless", "wifi"},
            "active": device not in {"", "--"},
        })
    return connections


def wifi_networks(runner=_run, saved=None):
    result = runner([NMCLI, "-t", "-f", "IN-USE,SSID,SECURITY,SIGNAL,FREQ,ACTIVE",
                     "device", "wifi", "list", "--rescan", "no"])
    known = set()
    if saved is None:
        try:
            saved = [item["name"] for item in saved_connections(runner) if item["wireless"]]
        except (OSError, subprocess.SubprocessError):
            saved = []
    for item in saved:
        if item:
            known.add(item)
    networks = []
    seen = set()
    for line in str(getattr(result, "stdout", result)).splitlines():
        if not line.strip():
            continue
        fields = _split_nmcli(line)
        if len(fields) < 5:
            continue
        in_use, ssid, security, signal, freq = fields[:5]
        if not ssid:
            continue
        try:
            signal_value = max(0, min(100, int(signal)))
        except ValueError:
            signal_value = 0
        try:
            freq_value = float(freq.split()[0]) if freq else None
        except ValueError:
            freq_value = None
        secured = security.strip() not in {"", "--"}
        key = ssid.casefold()
        if key in seen:
            continue
        seen.add(key)
        networks.append({
            "ssid": ssid,
            "security": "" if not secured else security.strip(),
            "secured": secured,
            "signal": signal_value,
            "frequency": freq_value,
            "active": _truth(in_use),
            "known": ssid in known,
            "icon": wifi_icon(signal_value, secured),
        })
    networks.sort(key=lambda item: (not item["active"], not item["known"], -item["signal"], item["ssid"].casefold()))
    return networks


def wifi_connect(ssid, password=None, runner=_run):
    ssid = _safe_name(ssid, "SSID")
    if password is not None:
        raise ValueError("La contraseña Wi-Fi debe enviarse por el agente D-Bus de Quickshell, no por argv")
    runner([NMCLI, "connection", "up", "id", ssid])
    return ssid


def wifi_disconnect(name, runner=_run):
    name = _safe_name(name)
    runner([NMCLI, "connection", "down", "id", name])
    return name


def radio_status(runner=_run):
    result = runner([NMCLI, "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"])
    devices = []
    for line in str(getattr(result, "stdout", result)).splitlines():
        if not line.strip():
            continue
        fields = _split_nmcli(line)
        if len(fields) < 4:
            continue
        name, kind, state, connection = fields[:4]
        devices.append({"device": name, "type": kind, "state": state,
                        "connection": connection or None})
    return devices


def _validate_value(kind, value):
    if kind == "bool":
        if not isinstance(value, bool):
            raise ValueError("Valor booleano inválido")
        return "yes" if value else "no"
    if kind == "method":
        if not isinstance(value, str) or value not in {"auto", "manual", "disabled", "link-local", "shared"}:
            raise ValueError("Método IPv4 inválido")
        return value
    if kind == "ipv4_optional" and value == "":
        return ""
    if kind in {"ipv4", "ipv4_optional"}:
        try:
            return str(ipaddress.IPv4Address(str(value)))
        except ValueError as error:
            raise ValueError("Dirección IPv4 inválida") from error
    if kind == "addresses":
        if isinstance(value, str):
            value = [part.strip() for part in value.split(",") if part.strip()]
        if not isinstance(value, (list, tuple)):
            raise ValueError("Lista de direcciones inválida")
        clean = []
        for item in value:
            try:
                clean.append(str(ipaddress.IPv4Interface(str(item))))
            except ValueError as error:
                raise ValueError("Dirección IPv4/prefijo inválido") from error
        return ",".join(clean)
    if kind == "dns":
        if isinstance(value, str):
            value = [part.strip() for part in value.replace(",", " ").split() if part.strip()]
        if not isinstance(value, (list, tuple)):
            raise ValueError("Lista DNS inválida")
        return " ".join(_validate_value("ipv4", item) for item in value)
    raise ValueError("Campo inválido")


def edit_connection(name, changes, runner=_run):
    name = _safe_name(name)
    if not isinstance(changes, dict) or not changes:
        raise ValueError("Sin cambios")
    if any(str(key) in SECRET_FIELDS or str(key).startswith("wifi-sec") for key in changes):
        raise ValueError("Los secretos no se editan por esta interfaz")
    modifications = []
    for key, value in changes.items():
        if key not in EDIT_FIELDS:
            raise ValueError(f"Campo no permitido: {key}")
        target, kind = EDIT_FIELDS[key]
        modifications.extend([target, _validate_value(kind, value)])
    connections = saved_connections(runner)
    matched = next((item for item in connections if item["name"] == name or item["uuid"] == name), None)
    if matched is None:
        raise ValueError(f"Conexión no encontrada: {name}")
    runner([NMCLI, "connection", "modify", matched["uuid"], *modifications])
    return {"uuid": matched["uuid"], "changes": dict(changes)}


def delete_connection(name, runner=_run):
    name = _safe_name(name)
    connections = saved_connections(runner)
    matched = next((item for item in connections if item["name"] == name or item["uuid"] == name), None)
    if matched is None:
        raise ValueError(f"Conexión no encontrada: {name}")
    runner([NMCLI, "connection", "delete", matched["uuid"]])
    return matched["uuid"]


def bluetooth_power(enabled, runner=_run):
    runner([BLUETOOTHCTL, "power", "on" if enabled else "off"])
    return bool(enabled)


def bluetooth_scan(seconds=8, runner=_run):
    if not isinstance(seconds, (int, float)) or not 1 <= seconds <= 60:
        raise ValueError("Duración de escaneo inválida")
    runner([BLUETOOTHCTL, "--timeout", str(int(seconds)), "scan", "on"])
    return int(seconds)


def bluetooth_devices(runner=_run, *, paired=False):
    argv = [BLUETOOTHCTL, "devices"] + (["Paired"] if paired else [])
    result = runner(argv)
    devices = []
    for line in str(getattr(result, "stdout", result)).splitlines():
        match = re.match(r"^Device\s+([0-9A-Fa-f:]{17})\s+(.*)$", line.strip())
        if match:
            devices.append({"mac": match.group(1).upper(), "name": match.group(2).strip()})
    return devices


def bluetooth_info(mac, runner=_run):
    mac = _mac(mac)
    result = runner([BLUETOOTHCTL, "info", mac])
    text = str(getattr(result, "stdout", result))
    info = {"mac": mac, "name": "", "alias": "", "icon_raw": "", "icon": "bluetooth",
            "paired": False, "bonded": False, "trusted": False, "blocked": False,
            "connected": False, "uuids": []}
    booleans = {"Paired": "paired", "Bonded": "bonded", "Trusted": "trusted",
                "Blocked": "blocked", "Connected": "connected"}
    for line in text.splitlines():
        stripped = line.strip()
        if ":" not in stripped:
            continue
        key, value = stripped.split(":", 1)
        key, value = key.strip(), value.strip()
        if key == "Name":
            info["name"] = value
        elif key == "Alias":
            info["alias"] = value
        elif key == "Icon":
            info["icon_raw"] = value
        elif key in booleans:
            info[booleans[key]] = _truth(value)
        elif key == "UUID" and "(" in value and value.endswith(")"):
            info["uuids"].append(value.rsplit("(", 1)[1][:-1].strip())
    info["icon"] = bluetooth_icon(info["icon_raw"], info["uuids"], info["name"] or info["alias"])
    return info


def bluetooth_snapshot(runner=_run):
    adapter = _bluetooth_adapter(runner)
    paired = bluetooth_devices(runner, paired=True) if adapter["mac"] else []
    paired_macs = {item["mac"] for item in paired}
    devices = []
    for raw in (bluetooth_devices(runner) if adapter["mac"] else []):
        try:
            info = bluetooth_info(raw["mac"], runner)
        except (OSError, subprocess.SubprocessError):
            info = {"mac": raw["mac"], "name": raw["name"], "alias": raw["name"],
                    "icon_raw": "", "icon": bluetooth_icon("", (), raw["name"]),
                    "paired": False, "bonded": False, "trusted": False,
                    "blocked": False, "connected": False, "uuids": []}
        if not info["name"]:
            info["name"] = raw["name"]
        info["paired"] = bool(info["paired"] or raw["mac"] in paired_macs)
        devices.append(info)
    connected = [device for device in devices if device["connected"]]
    return {
        "adapter": adapter,
        "devices": devices,
        "paired": [device for device in devices if device["paired"]],
        "connected": connected,
        "multipoint": len(connected) > 1,
        "multipoint_note": "BlueZ admite varias conexiones simultáneas; el multipunto entre dos hosts depende del auricular",
    }


def _bluetooth_adapter(runner=_run):
    result = runner([BLUETOOTHCTL, "show"])
    text = str(getattr(result, "stdout", result))
    adapter = {"powered": False, "discovering": False, "discoverable": False,
               "pairable": False, "name": "", "alias": "", "mac": None}
    for line in text.splitlines():
        match = re.match(r"^Controller\s+([0-9A-Fa-f:]{17})", line.strip())
        if match:
            adapter["mac"] = match.group(1).upper()
            continue
        if ":" not in line:
            continue
        key, value = [part.strip() for part in line.split(":", 1)]
        if key == "Powered":
            adapter["powered"] = _truth(value)
        elif key == "Discovering":
            adapter["discovering"] = _truth(value)
        elif key == "Discoverable":
            adapter["discoverable"] = _truth(value)
        elif key == "Pairable":
            adapter["pairable"] = _truth(value)
        elif key == "Name":
            adapter["name"] = value
        elif key == "Alias":
            adapter["alias"] = value
    return adapter


def bluetooth_connect(mac, runner=_run):
    mac = _mac(mac)
    runner([BLUETOOTHCTL, "connect", mac])
    return mac


def bluetooth_disconnect(mac, runner=_run):
    mac = _mac(mac)
    runner([BLUETOOTHCTL, "disconnect", mac])
    return mac


def bluetooth_pair(mac, runner=_run):
    mac = _mac(mac)
    # El adaptador puede estar apagado o no ser emparejable tras el login;
    # BlueZ rechaza el emparejamiento sin agente y con Pairable=false.
    runner([BLUETOOTHCTL, "power", "on"])
    runner([BLUETOOTHCTL, "pairable", "on"])
    runner([BLUETOOTHCTL, "--agent", "NoInputNoOutput", "pair", mac])
    return mac


def bluetooth_trust(mac, trusted, runner=_run):
    mac = _mac(mac)
    runner([BLUETOOTHCTL, "trust" if trusted else "untrust", mac])
    return bool(trusted)


def bluetooth_block(mac, blocked, runner=_run):
    mac = _mac(mac)
    runner([BLUETOOTHCTL, "block" if blocked else "unblock", mac])
    return bool(blocked)


def bluetooth_forget(mac, runner=_run):
    mac = _mac(mac)
    runner([BLUETOOTHCTL, "remove", mac])
    return mac


def bluetooth_alias(alias, runner=_run):
    alias = _safe_name(alias, "Alias")
    runner([BLUETOOTHCTL, "system-alias", alias])
    return alias


def connection_details(uuid, runner=_run):
    uuid = _safe_name(uuid, "UUID")
    keys = [field for field in EDIT_FIELDS if field.startswith("ipv4_")]
    fields = ",".join(EDIT_FIELDS[field][0] for field in keys)
    output = runner([NMCLI, "-t", "-e", "no", "-g", fields, "connection", "show", "uuid", uuid]).stdout
    return {key: "" if value == "--" else value for key, value in zip(keys, output.splitlines())}


def set_connection_active(uuid, enabled, runner=_run):
    uuid = _safe_name(uuid, "UUID")
    runner([NMCLI, "-w", "6", "connection", "up" if enabled else "down", "uuid", uuid])


def set_device_alias(mac, alias, runner=_run):
    mac = _mac(mac)
    if alias != "":
        _safe_name(alias, "Alias")
    tree = runner([BUSCTL, "--system", "--list", "tree", "org.bluez"]).stdout
    suffix = "/dev_" + mac.replace(":", "_")
    paths = [line.strip() for line in tree.splitlines()
             if re.fullmatch(r"/org/bluez/hci[0-9]+/dev_[0-9A-F_]{17}", line.strip())
             and line.strip().endswith(suffix)]
    if len(paths) != 1:
        raise ValueError("No se pudo identificar un dispositivo Bluetooth único.")
    runner([BUSCTL, "--system", "set-property", "org.bluez", paths[0],
            "org.bluez.Device1", "Alias", "s", alias])


def snapshot(section, runner=_run):
    if section == "bluetooth":
        return bluetooth_snapshot(runner)
    if section == "network":
        return {
            "profiles": [entry for entry in saved_connections(runner)
                         if entry["wireless"] or entry["type"] in {
                             "vpn", "wireguard", "ethernet", "802-3-ethernet"}],
            "ethernet": [entry for entry in radio_status(runner)
                         if entry["type"] == "ethernet"],
        }
    raise ValueError("Sección de conectividad inválida.")


def handle(request, env=None, runner=_run):
    section = request.get("section")
    action = request.get("action")
    try:
        if action == "status":
            return {"ok": True, "state": snapshot(section, runner)}
        if section == "network":
            uuid = request.get("id")
            if action == "details":
                return {"ok": True, "details": connection_details(uuid, runner)}
            if action == "save":
                edit_connection(uuid, request.get("changes"), runner)
            elif action in {"connect", "disconnect"}:
                set_connection_active(uuid, action == "connect", runner)
            elif action == "forget" and request.get("confirm") is True:
                delete_connection(uuid, runner)
            else:
                raise ValueError("Confirma la operación sobre el perfil.")
        elif section == "bluetooth":
            mac = request.get("id")
            if action == "adapter-alias":
                bluetooth_alias(request.get("alias"), runner)
            elif action == "pair":
                bluetooth_pair(mac, runner)
            elif action == "alias":
                set_device_alias(mac, request.get("alias"), runner)
            elif action in {"connect", "disconnect"}:
                (bluetooth_connect if action == "connect" else bluetooth_disconnect)(mac, runner)
            elif action in {"trust", "untrust"}:
                bluetooth_trust(mac, action == "trust", runner)
            elif action == "unblock" or (action == "block" and request.get("confirm") is True):
                bluetooth_block(mac, action == "block", runner)
            elif action == "forget" and request.get("confirm") is True:
                bluetooth_forget(mac, runner)
            else:
                raise ValueError("Confirma la operación sobre el dispositivo.")
        else:
            raise ValueError("Sección de conectividad inválida.")
    except ValueError as error:
        return {"ok": False, "error": str(error)}
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": "La operación excedió el tiempo de espera. Actualiza el estado."}
    except OSError:
        return {"ok": False, "error": "El servicio de conectividad no está disponible."}
    except subprocess.SubprocessError:
        return {"ok": False, "error": "El servicio rechazó la operación. Revisa el estado y los permisos."}
    return {"ok": True}


def status(runner=_run):
    return {
        "wifi": {
            "enabled": wifi_enabled(runner),
            "networks": wifi_networks(runner),
            "saved": [item for item in saved_connections(runner) if item["wireless"]],
        },
        "devices": radio_status(runner),
        "bluetooth": bluetooth_snapshot(runner),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    args = parser.parse_args(argv)
    if args.action == "status":
        try:
            print(json.dumps(status(), ensure_ascii=False))
            return 0
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            print(f"Conectividad: {error}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
