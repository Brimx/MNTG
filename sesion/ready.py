"""Notifica la instancia que acaba de arrancar, sin exportar todo su entorno."""
import json
import os
import socket

if __name__ == "__main__":
    data = {k: os.environ[k] for k in ("HYPRLAND_INSTANCE_SIGNATURE", "WAYLAND_DISPLAY")}
    with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as channel:
        channel.sendto(json.dumps(data).encode(), os.path.join(os.environ["XDG_RUNTIME_DIR"], "mntg.sock"))
