"""Acciones explícitas de montaje y expulsión con udisksctl."""
import os
from pathlib import Path
import re
import shutil
import subprocess

import storage

EXTERNAL_MOUNT_ROOTS = ("/run/media/", "/media/", "/mnt/")
NON_FILESYSTEMS = {"", "swap", "crypto_luks", "lvm2_member", "linux_raid_member",
                   "zfs_member", "bcache", "bitlocker", "ddf_raid_member"}
DEVICE_RE = re.compile(r"^/dev/[A-Za-z0-9._:+-]{1,120}$")


def _tool(env, which=None):
    if which is not None:
        return which("udisksctl", path=env.get("PATH"))
    return shutil.which("udisksctl", path=env.get("PATH")) or (
        "/usr/bin/udisksctl" if Path("/usr/bin/udisksctl").is_file() else None)


def _run(argv, env):
    return subprocess.run(argv, env=env, capture_output=True, text=True, timeout=15, check=True)


def _device(value):
    if not isinstance(value, str) or not DEVICE_RE.fullmatch(value):
        raise ValueError("Dispositivo inválido")
    if ".." in Path(value).parts or Path(value).parent != Path("/dev"):
        raise ValueError("Dispositivo inválido")
    return value


def _entries(inventory):
    disks = {}
    partitions = {}
    for disk in inventory.get("disks") or []:
        if not isinstance(disk, dict):
            continue
        path = disk.get("path")
        if isinstance(path, str):
            disks[path] = disk
        for part in disk.get("partitions") or []:
            if isinstance(part, dict) and isinstance(part.get("path"), str):
                partitions[part["path"]] = (disk, part)
    return disks, partitions


def _mounted(disk):
    return any(part.get("mounts") for part in disk.get("partitions") or [])


def _unmountable(part):
    mounts = part.get("mounts") or []
    return bool(mounts) and all(mount.startswith(EXTERNAL_MOUNT_ROOTS) for mount in mounts)


def _mountable(part):
    return part.get("fstype", "").lower() not in NON_FILESYSTEMS and not part.get("logical")


def _status(inventory, tool, env):
    for disk in inventory["disks"]:
        disk["can_eject"] = bool(tool and disk.get("removable") and not disk.get("active_swap") and not _mounted(disk))
        for part in disk["partitions"]:
            part["can_mount"] = bool(tool and not part.get("mounts") and _mountable(part))
            part["can_unmount"] = bool(tool and _unmountable(part) and not part.get("logical"))
    return {"available": bool(tool), "inventory": inventory,
            "monitor": tool if tool and not env.get("MNTG_TEST") else None}


def handle(request, env=None, *, runner=None, inventory_fn=None, which=None):
    env = os.environ if env is None else env
    action = request.get("action")
    tool = _tool(env, which)

    def inventory(usage_for):
        return inventory_fn(env) if inventory_fn else storage.inventory(env, usage_for=usage_for)

    if action == "status":
        try:
            selected = request.get("device", "")
            return _status(inventory(_device(selected) if selected else ""), tool, env)
        except (OSError, ValueError, subprocess.SubprocessError):
            return {"available": False, "inventory": None, "error": "No se pudo leer el almacenamiento"}
    if action not in ("mount", "unmount", "eject"):
        raise ValueError("Operación de almacenamiento inválida")
    if env.get("MNTG_TEST") and runner is None:
        raise ValueError("Solo en la sesión MNTG")
    if not tool:
        raise ValueError("udisksctl no está disponible")
    if request.get("confirm") is not True:
        raise ValueError("Confirma la operación de almacenamiento")
    device = _device(request.get("device"))
    try:
        current = inventory(usage_for=False)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        raise ValueError("No se pudo leer el almacenamiento") from error
    disks, partitions = _entries(current)
    if action == "eject":
        if device not in disks:
            raise ValueError("Expulsar requiere la unidad completa")
        disk = disks[device]
        target = disk
    else:
        if device not in partitions:
            raise ValueError("La partición no existe en el inventario")
        disk, target = partitions[device]

    if (request.get("id") != (target.get("id") or device)
            or request.get("disk_id") != (disk.get("id") or disk["path"])
            or request.get("sequence") != disk.get("sequence")):
        raise ValueError("El dispositivo cambió. Selecciónalo de nuevo")

    if action == "eject":
        if _mounted(disk):
            raise ValueError("Hay volúmenes montados en la unidad")
        if not disk.get("removable") or disk.get("active_swap"):
            raise ValueError("La unidad no se puede expulsar")
        command = "power-off"
    elif action == "mount":
        if target.get("mounts"):
            return {"ok": True, "action": action, "device": device, "already": True, "mounts": target["mounts"]}
        if not _mountable(target):
            raise ValueError("El sistema de archivos no se puede montar desde Ajustes")
        command = "mount"
    else:
        if not target.get("mounts"):
            raise ValueError("El dispositivo no está montado")
        if not _unmountable(target) or target.get("logical"):
            raise ValueError("El punto de montaje está protegido")
        command = "unmount"

    execute = runner or _run
    try:
        result = execute([tool, command, "-b", device, "--no-user-interaction"], env)
        if result.returncode:
            raise subprocess.CalledProcessError(result.returncode, command, stderr=result.stderr)
    except subprocess.CalledProcessError as error:
        if "busy" in (error.stderr or "").lower():
            raise ValueError("El dispositivo está ocupado. Cierra los archivos y vuelve a intentarlo") from error
        raise ValueError("UDisks rechazó la operación de almacenamiento") from error
    except (OSError, subprocess.SubprocessError) as error:
        raise ValueError("No se pudo completar la operación de almacenamiento") from error
    return {"ok": True, "action": action, "device": device, "already": False}
