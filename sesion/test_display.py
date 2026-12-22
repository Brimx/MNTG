import json
import socket
import threading
import unittest

import display


class FakeServer(threading.Thread):
    def __init__(self, path, handler):
        super().__init__(daemon=True)
        self.path = path
        self.handler = handler
        self.requests = []
        self.server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.server.bind(str(path))
        self.server.listen(1)
        self.server.settimeout(3)
        self.ready = threading.Event()

    def run(self):
        try:
            connection, _ = self.server.accept()
        except OSError:
            return
        with connection:
            stream = connection.makefile("rwb", buffering=0)
            while True:
                line = stream.readline()
                if not line:
                    break
                request = json.loads(line)
                self.requests.append(request)
                for response in self.handler(request):
                    stream.write((json.dumps(response) + "\n").encode())

    def stop(self):
        try:
            self.server.close()
        except OSError:
            pass


class PantallasTest(unittest.TestCase):
    def setUp(self):
        import tempfile
        from pathlib import Path
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.path = self.root / "hyprmoncfgd.sock"

    def start(self, handler):
        server = FakeServer(self.path, handler)
        server.start()
        self.addCleanup(server.stop)
        return server

    def reply(self, request, result=None, error=None, version=1):
        message = {"type": "response", "protocol_version": version, "id": request["id"]}
        if error is not None:
            message["error"] = error
        else:
            message["result"] = result
        return message

    def test_status_editor_and_scale_info_framing(self):
        def handler(request):
            # Incluye un evento antes de la respuesta para probar que se ignora.
            yield {"type": "event", "protocol_version": 1, "event": "status", "data": {"x": 1}}
            if request["method"] == "status":
                yield self.reply(request, {"schema_version": 1})
            elif request["method"] == "editor_state":
                yield self.reply(request, {"profile": {}, "profiles": []})
            elif request["method"] == "scale_info":
                yield self.reply(request, {"scale": request["params"]["scale"], "sharp": True})

        server = self.start(handler)
        with display.Client(self.path) as client:
            self.assertEqual(client.status(), {"schema_version": 1})
            self.assertEqual(client.editor_state(), {"profile": {}, "profiles": []})
            info = client.scale_info(1920, 1200, 1.5)
            self.assertEqual(info["scale"], 1.5)
            self.assertEqual(server.requests[0]["type"], "request")
            self.assertEqual(server.requests[0]["protocol_version"], 1)
            self.assertNotIn("params", server.requests[0])
            self.assertEqual(server.requests[2]["params"],
                             {"width": 1920, "height": 1200, "scale": 1.5})

    def test_preview_confirm_commit_revert_params(self):
        def handler(request):
            if request["method"] == "preview":
                yield self.reply(request, {"id": "tx-1", "deadline": "2026-12-20T12:00:00Z"})
            else:
                yield self.reply(request, {})

        server = self.start(handler)
        with display.Client(self.path) as client:
            tx = client.preview(profile_name="solo-laptop", timeout_seconds=30, save_on_commit=True)
            self.assertEqual(tx["id"], "tx-1")
            client.confirm("tx-1")
            client.commit("tx-1", save=True)
            client.revert("tx-1")
            client.preview(profile={"outputs": []})
            client.delete("viejo")
            client.set_profile_auto(True)
        methods = [request["method"] for request in server.requests]
        self.assertEqual(methods, ["preview", "confirm", "commit", "revert", "preview", "delete",
                                   "set_profile_auto"])
        self.assertEqual(server.requests[0]["params"],
                         {"profile_name": "solo-laptop", "timeout_seconds": 30,
                          "save_on_commit": True})
        self.assertEqual(server.requests[1]["params"], {"transaction_id": "tx-1"})
        self.assertEqual(server.requests[2]["params"], {"transaction_id": "tx-1", "save": True})
        self.assertEqual(server.requests[4]["params"], {"profile": {"outputs": []}})
        self.assertEqual(server.requests[5]["params"], {"name": "viejo"})
        self.assertEqual(server.requests[6]["params"], {"enabled": True})
        with self.assertRaises(ValueError):
            client.preview()
        with self.assertRaises(ValueError):
            client.preview(profile_name="a", profile={})
        with self.assertRaises(ValueError):
            client.confirm("")

    def test_error_response_and_version_rejection(self):
        def handler(request):
            if request["method"] == "status":
                yield self.reply(request, error={"code": "compositor_busy",
                                                 "message": "Displays are still connecting",
                                                 "data": {"retry": True}})
            elif request["method"] == "editor_state":
                yield self.reply(request, {}, version=2)
            else:
                yield self.reply(request, {"ok": True})

        self.start(handler)
        with display.Client(self.path) as client:
            with self.assertRaises(display.PantallasError) as context:
                client.status()
            self.assertEqual(context.exception.code, "compositor_busy")
            self.assertEqual(context.exception.data, {"retry": True})
            with self.assertRaisesRegex(display.PantallasError, "Protocolo"):
                client.editor_state()
            # Tras el error de versión la conexión sigue siendo utilizable.
            self.assertEqual(client.call("ping"), {"ok": True})

    def test_reclaimable_only_for_orphan_preview(self):
        status = {"daemon": {"preview": {"transaction_id": "tx-1", "reclaimable": True}}}
        self.assertTrue(display.reclaimable(status, "tx-1"))
        self.assertFalse(display.reclaimable(status, "tx-2"))
        status["daemon"]["preview"]["reclaimable"] = False
        self.assertFalse(display.reclaimable(status, "tx-1"))
        self.assertFalse(display.reclaimable({}, "tx-1"))

    def test_missing_socket_reports_connection_error(self):
        with display.Client(self.path, timeout=0.2) as client:
            with self.assertRaises(display.PantallasError) as context:
                client.status()
            self.assertEqual(context.exception.code, "conexion")


if __name__ == "__main__":
    unittest.main()
