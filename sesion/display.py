"""Cliente IPC de hyprmoncfg (protocolo 1) para MNTG."""
import argparse
import json
import os
from pathlib import Path
import socket
import sys

PROTOCOL_VERSION = 1


class PantallasError(RuntimeError):
    def __init__(self, code, message, data=None):
        super().__init__(f"{code}: {message}")
        self.code = code
        self.message = message
        self.data = data or {}


def socket_path(env=None):
    env = os.environ if env is None else env
    root = env.get("XDG_RUNTIME_DIR")
    if not root:
        raise PantallasError("sin_runtime", "Falta XDG_RUNTIME_DIR")
    return Path(root) / "hyprmoncfgd.sock"


class Client:
    def __init__(self, path=None, *, timeout=5.0, env=None):
        self.path = Path(path) if path is not None else socket_path(env)
        self.timeout = timeout
        self._socket = None
        self._file = None
        self._next_id = 0

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        self.close()

    def close(self):
        if self._file is not None:
            try:
                self._file.close()
            except OSError:
                pass
            self._file = None
        if self._socket is not None:
            try:
                self._socket.close()
            except OSError:
                pass
            self._socket = None

    def _connect(self):
        if self._socket is not None:
            return
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(self.timeout)
        try:
            sock.connect(str(self.path))
        except OSError as error:
            sock.close()
            raise PantallasError("conexion", str(error)) from error
        self._socket = sock
        self._file = sock.makefile("rwb", buffering=0)

    def call(self, method, params=None, *, timeout=None):
        if not isinstance(method, str) or not method:
            raise ValueError("Método IPC inválido")
        self._connect()
        if timeout is not None:
            self._socket.settimeout(timeout)
        self._next_id += 1
        request_id = str(self._next_id)
        message = {
            "type": "request",
            "protocol_version": PROTOCOL_VERSION,
            "id": request_id,
            "method": method,
        }
        if params is not None:
            message["params"] = params
        payload = (json.dumps(message, ensure_ascii=False, separators=(",", ":")) + "\n").encode()
        try:
            self._socket.sendall(payload)
            while True:
                line = self._file.readline()
                if not line:
                    raise PantallasError("desconectado", "El daemon cerró la conexión")
                try:
                    response = json.loads(line)
                except ValueError as error:
                    raise PantallasError("respuesta_invalida", f"JSON inválido: {error}") from error
                if not isinstance(response, dict):
                    raise PantallasError("respuesta_invalida", "La respuesta no es un objeto")
                if response.get("type") == "event":
                    continue
                if response.get("id") != request_id:
                    continue
                version = response.get("protocol_version")
                if isinstance(version, int) and version > PROTOCOL_VERSION:
                    raise PantallasError("version", f"Protocolo no soportado: {version}")
                if response.get("error") is not None:
                    error = response["error"] if isinstance(response["error"], dict) else {}
                    raise PantallasError(error.get("code") or "error",
                                         error.get("message") or "Error del daemon",
                                         error.get("data"))
                return response.get("result")
        except socket.timeout as error:
            self.close()
            raise PantallasError("timeout", "El daemon no respondió a tiempo") from error
        except OSError as error:
            self.close()
            raise PantallasError("conexion", str(error)) from error
        finally:
            if timeout is not None and self._socket is not None:
                self._socket.settimeout(self.timeout)

    def status(self):
        return self.call("status")

    def editor_state(self):
        return self.call("editor_state")

    def scale_info(self, width, height, scale):
        if not all(isinstance(value, int) and not isinstance(value, bool) and value > 0
                   for value in (width, height)):
            raise ValueError("Modo inválido")
        if isinstance(scale, bool) or not isinstance(scale, (int, float)):
            raise ValueError("Escala inválida")
        return self.call("scale_info", {"width": width, "height": height, "scale": float(scale)})

    def preview(self, *, profile_name=None, profile=None, timeout_seconds=None, save_on_commit=None):
        if (profile_name is None) == (profile is None):
            raise ValueError("Indica profile_name o profile, no ambos")
        params = {}
        if profile_name is not None:
            params["profile_name"] = profile_name
        else:
            params["profile"] = profile
        if timeout_seconds is not None:
            params["timeout_seconds"] = timeout_seconds
        if save_on_commit is not None:
            params["save_on_commit"] = bool(save_on_commit)
        return self.call("preview", params)

    def confirm(self, transaction_id):
        return self.call("confirm", {"transaction_id": _transaction_id(transaction_id)})

    def commit(self, transaction_id, save=False):
        return self.call("commit", {"transaction_id": _transaction_id(transaction_id),
                                    "save": bool(save)})

    def revert(self, transaction_id):
        return self.call("revert", {"transaction_id": _transaction_id(transaction_id)})

    def save(self, profile):
        if not isinstance(profile, dict):
            raise ValueError("Perfil inválido")
        return self.call("save", {"profile": profile})

    def delete(self, name):
        if not isinstance(name, str) or not name:
            raise ValueError("Nombre de perfil inválido")
        return self.call("delete", {"name": name})

    def set_profile_auto(self, enabled):
        return self.call("set_profile_auto", {"enabled": bool(enabled)})


def _transaction_id(value):
    if not isinstance(value, str) or not value:
        raise ValueError("Transacción inválida")
    return value


def reclaimable(status, transaction_id):
    """Solo un preview huérfano de otra conexión se puede reclamar."""
    if not isinstance(status, dict) or not isinstance(transaction_id, str) or not transaction_id:
        return False
    daemon = status.get("daemon")
    preview = daemon.get("preview") if isinstance(daemon, dict) else None
    if not isinstance(preview, dict):
        return False
    return preview.get("transaction_id") == transaction_id and preview.get("reclaimable") is True


def status_cli(runner):
    result = runner(["/usr/bin/hyprmoncfg", "status", "--json"])
    stdout = getattr(result, "stdout", result)
    try:
        data = json.loads(stdout)
    except (TypeError, ValueError) as error:
        raise PantallasError("respuesta_invalida", f"JSON inválido: {error}") from error
    if not isinstance(data, dict):
        raise PantallasError("respuesta_invalida", "El estado no es un objeto")
    return data


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    sub.add_parser("editor")
    preview = sub.add_parser("preview")
    preview.add_argument("--name", required=True)
    preview.add_argument("--timeout", type=int)
    preview.add_argument("--save-on-commit", action="store_true")
    confirm = sub.add_parser("confirm")
    confirm.add_argument("transaction")
    commit = sub.add_parser("commit")
    commit.add_argument("transaction")
    commit.add_argument("--save", action="store_true")
    revert = sub.add_parser("revert")
    revert.add_argument("transaction")
    scale = sub.add_parser("scale-info")
    scale.add_argument("width", type=int)
    scale.add_argument("height", type=int)
    scale.add_argument("scale", type=float)
    args = parser.parse_args(argv)
    try:
        with Client() as client:
            if args.action == "status":
                result = client.status()
            elif args.action == "editor":
                result = client.editor_state()
            elif args.action == "preview":
                result = client.preview(profile_name=args.name, timeout_seconds=args.timeout,
                                        save_on_commit=args.save_on_commit or None)
            elif args.action == "confirm":
                result = client.confirm(args.transaction)
            elif args.action == "commit":
                result = client.commit(args.transaction, args.save)
            elif args.action == "revert":
                result = client.revert(args.transaction)
            else:
                result = client.scale_info(args.width, args.height, args.scale)
        print(json.dumps(result, ensure_ascii=False))
        return 0
    except (PantallasError, OSError, ValueError) as error:
        print(f"Pantallas: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
