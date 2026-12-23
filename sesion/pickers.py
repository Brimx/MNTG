"""Interfaz privada para Quickshell. Una solicitud JSON por stdin o socket Unix."""
import asyncio
import json
import os
from pathlib import Path
import signal
import subprocess
import sys


def socket_path(env=None):
    env = os.environ if env is None else env
    runtime = env.get("XDG_RUNTIME_DIR")
    return Path(runtime) / "mntg-pickers.sock" if runtime else None


def store(env=None):
    import clipboard
    env = os.environ if env is None else env
    if env.get("CLIPBOARD_STATE", "data") != "data" or not clipboard.preferences(env)["enabled"]:
        return
    db = clipboard.db_path(env)
    db.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.execv(clipboard.CLIPHIST, [clipboard.CLIPHIST, "-config-path", "/dev/null",
                                 "-db-path", str(db), "-max-items", str(clipboard.CLIPHIST_MAX_ITEMS), "store"])


def respond(line, env=None):
    try:
        request = json.loads(line)
        if not isinstance(request, dict):
            raise ValueError()
        if request["kind"] == "lyrics":
            import lyrics as module
        elif request["kind"] == "power":
            if os.environ.get("MNTG_TEST"):
                return {"ok": False}
            from adapters import power_status as module
        elif request["kind"] == "audio":
            if env is None and os.environ.get("MNTG_TEST"):
                return {"ok": False}
            import audio as module
        elif request["kind"] == "appearance":
            import appearance_panel as module
        elif request["kind"] == "gamebar":
            import gamebar as module
        elif request["kind"] == "session-services":
            import services_panel as module
        elif request["kind"] == "settings":
            import settings_info as module
        elif request["kind"] == "launcher":
            import launcher_panel as module
        elif request["kind"] == "app_theme":
            import app_theme as module
        elif request["kind"] == "display":
            import display_panel as module
            if env is None and os.environ.get("MNTG_TEST"):
                return {"ok": False}
            try:
                data = module.handle(request, env)
                return {"ok": True, "data": {"ok": True} if data is None else data}
            except ValueError as error:
                return {"ok": True, "data": {"ok": False, "error": {"message": str(error)}}}
        elif request["kind"] == "desktop":
            import desktop_panel as module
        elif request["kind"] == "weather":
            import weather as module
        elif request["kind"] == "connectivity":
            import connectivity as module
        elif request["kind"] == "storage":
            import storage_panel as module
            try:
                return {"ok": True, "data": module.handle(request, env)}
            except ValueError as error:
                return {"ok": True, "data": {"ok": False, "error": str(error)}}
        elif request["kind"] == "rgb":
            from adapters import rgb as module
        elif request["kind"] == "clipboard":
            import clipboard as module
        elif request["kind"] == "emoji":
            import emoji as module
        else:
            raise KeyError(request["kind"])
        return {"ok": True, "data": module.handle(request, env)}
    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError):
        # No enviar contenido del historial, búsquedas ni mensajes de subprocesos a los logs.
        return {"ok": False}


async def serve(env=None):
    path = socket_path(env)
    if path is None:
        raise RuntimeError("XDG_RUNTIME_DIR requerido para pickers serve")
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if os.path.lexists(path):
        path.unlink()

    async def handle_client(reader, writer):
        try:
            line = await asyncio.wait_for(reader.readline(), timeout=5.0)
            if line:
                if len(line) > 65536:
                    reply = {"ok": False}
                else:
                    # Isolate heavy native libs (PIL / materialyoucolor) out of the resident worker.
                    isolated = False
                    try:
                        parsed = json.loads(line)
                        isolated = isinstance(parsed, dict) and parsed.get("kind") == "appearance"
                    except ValueError:
                        pass
                    if isolated:
                        proc = await asyncio.create_subprocess_exec(
                            sys.executable, "-B", "-E", "-s", str(Path(__file__).resolve()),
                            stdin=asyncio.subprocess.PIPE,
                            stdout=asyncio.subprocess.PIPE,
                            stderr=asyncio.subprocess.DEVNULL,
                            env=env,
                        )
                        out, _ = await asyncio.wait_for(proc.communicate(line), timeout=30.0)
                        try:
                            reply = json.loads(out) if out else {"ok": False}
                        except ValueError:
                            reply = {"ok": False}
                    else:
                        reply = await asyncio.to_thread(respond, line, env)
                writer.write(json.dumps(reply, ensure_ascii=True).encode("ascii") + b"\n")
                await writer.drain()
        except (asyncio.TimeoutError, OSError):
            pass
        finally:
            writer.close()
            try:
                await writer.wait_closed()
            except OSError:
                pass

    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        try:
            loop.add_signal_handler(sig, stop.set)
        except NotImplementedError:
            pass

    server = await asyncio.start_unix_server(handle_client, path=str(path), limit=65536)
    os.chmod(path, 0o600)
    try:
        async with server:
            await stop.wait()
    finally:
        if os.path.lexists(path):
            try:
                path.unlink()
            except OSError:
                pass


if __name__ == "__main__":
    if sys.argv[1:] == ["store"]:
        os.umask(0o077)
        store()
    elif sys.argv[1:] == ["serve"]:
        os.umask(0o077)
        asyncio.run(serve())
    else:
        print(json.dumps(respond(sys.stdin.buffer.readline(65536)), ensure_ascii=True))
