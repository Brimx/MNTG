"""Inventario de discos y particiones sin montar nada."""
import argparse
import json
import os
import subprocess
import sys

LSBLK = "/usr/bin/lsblk"
COLUMNS = "NAME,PATH,TYPE,SIZE,FSTYPE,LABEL,UUID,MOUNTPOINTS,ROTA,MODEL,SERIAL,WWN,PARTUUID,RM,HOTPLUG,TRAN,DISK-SEQ"


def _run(argv):
    return subprocess.run(argv, check=True, capture_output=True, text=True, timeout=5)


def _mount_points(node):
    raw = node.get("mountpoints")
    if raw is None:
        raw = node.get("mountpoint")
    if raw is None:
        return []
    if isinstance(raw, str):
        raw = [raw]
    return [str(item) for item in raw if item]


def _usage(path, statvfs):
    try:
        stats = statvfs(path)
    except (OSError, ValueError):
        return None
    total = stats.f_blocks * stats.f_frsize
    free = stats.f_bfree * stats.f_frsize
    available = stats.f_bavail * stats.f_frsize
    used = max(0, total - free)
    return {
        "total_bytes": total,
        "used_bytes": used,
        "free_bytes": free,
        "available_bytes": available,
        "percent": round(used * 100 / total, 1) if total else None,
    }


def _filesystem_id(node):
    return node.get("uuid") or f"{node.get('path') or node.get('name', '?')}"


def inventory(env=None, *, usage_for=None, run=_run, statvfs=os.statvfs, lsblk=LSBLK):
    """Read all usage by default, a single path when selected, or root for an empty selection."""
    result = run([lsblk, "-J", "-b", "-o", COLUMNS])
    try:
        document = json.loads(result.stdout)
    except (AttributeError, ValueError) as error:
        raise ValueError(f"Lsblk devolvió JSON inválido: {error}") from error
    devices = document.get("blockdevices") if isinstance(document, dict) else None
    if not isinstance(devices, list):
        raise ValueError("Lsblk no devolvió blockdevices")
    disks = []
    filesystems = {}
    mounted = 0
    usage_cache = {}
    partitions = 0

    def visit(node, parent_disk=None):
        nonlocal mounted, partitions
        if not isinstance(node, dict):
            return
        node_type = node.get("type")
        name = node.get("name") or "?"
        path = node.get("path") or f"/dev/{name}"
        size = node.get("size")
        size = int(size) if isinstance(size, (int, float)) or (isinstance(size, str) and size.isdigit()) else None
        mounts = _mount_points(node)
        if node_type == "disk":
            disk = {
                "name": name,
                "path": path,
                "size_bytes": size,
                "model": node.get("model") or "",
                "serial": node.get("serial") or "",
                "id": node.get("wwn") or node.get("serial") or path,
                "sequence": node.get("disk-seq"),
                "removable": bool(node.get("rm") or node.get("hotplug") or node.get("tran") == "usb"),
                "rotational": bool(node.get("rota")),
                "partitions": [],
            }
            disks.append(disk)
            if not node.get("fstype"):
                for child in node.get("children") or []:
                    visit(child, disk)
                return
            # A filesystem can occupy a whole drive, with no partition table.
            parent_disk = disk
        if node_type not in {"disk", "part", "crypt", "lvm", "raid", "md"} and not str(node_type).startswith("raid"):
            for child in node.get("children") or []:
                visit(child, parent_disk)
            return
        fstype = node.get("fstype") or ""
        if fstype == "swap":
            if parent_disk is not None and mounts:
                parent_disk["active_swap"] = True
            return
        partitions += 1
        fs_id = _filesystem_id(node)
        usage = None
        if mounts:
            mounted += 1
        if usage_for is None or usage_for == path or (usage_for == "" and "/" in mounts):
            for mount in mounts:
                key = (fs_id, mount)
                if key not in usage_cache:
                    usage_cache[key] = _usage(mount, statvfs)
                if usage_cache[key] is not None:
                    usage = usage_cache[key]
                    break
        entry = {
            "name": name,
            "path": path,
            "size_bytes": size,
            "fstype": fstype,
            "id": node.get("partuuid") or node.get("uuid") or path,
            "logical": node_type not in ("part", "disk"),
            "label": node.get("label") or "",
            "uuid": node.get("uuid") or "",
            "mounts": mounts,
            "usage": usage,
            "filesystem_id": fs_id,
        }
        if parent_disk is not None:
            parent_disk["partitions"].append(entry)
        if mounts:
            filesystem = filesystems.get(fs_id)
            if filesystem is None:
                filesystem = {
                    "id": fs_id,
                    "fstype": entry["fstype"],
                    "uuid": entry["uuid"],
                    "usage": usage,
                    "mounts": [],
                }
                filesystems[fs_id] = filesystem
            elif filesystem["usage"] is None and usage is not None:
                filesystem["usage"] = usage
            for mount in mounts:
                filesystem["mounts"].append({
                    "path": mount,
                    "device": path,
                    "partition": name,
                })
        for child in node.get("children") or []:
            visit(child, parent_disk)

    for device in devices:
        visit(device)
    return {
        "disks": disks,
        "filesystems": list(filesystems.values()),
        "summary": {
            "disks": len(disks),
            "partitions": partitions,
            "mounted": mounted,
            "filesystems": len(filesystems),
        },
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("list")
    args = parser.parse_args(argv)
    if args.action == "list":
        try:
            print(json.dumps(inventory(), ensure_ascii=False))
            return 0
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            print(f"Almacenamiento: {error}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
