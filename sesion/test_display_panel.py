import unittest

import display
import display_panel


class FakeClient:
    def __init__(self, results=None, error=None):
        self.results = results or {}
        self.error = error
        self.calls = []

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def _do(self, method, *args, **kwargs):
        self.calls.append((method, args, kwargs))
        if self.error:
            raise self.error
        return self.results.get(method, {"method": method})

    def status(self):
        return self._do("status")

    def editor_state(self):
        return self._do("editor_state")

    def scale_info(self, width, height, scale):
        return self._do("scale_info", width, height, scale)

    def preview(self, **kwargs):
        return self._do("preview", **kwargs)

    def confirm(self, transaction):
        return self._do("confirm", transaction)

    def commit(self, transaction, save=False):
        return self._do("commit", transaction, save=save)

    def revert(self, transaction):
        return self._do("revert", transaction)

    def save(self, profile):
        return self._do("save", profile)

    def delete(self, name):
        return self._do("delete", name)

    def set_profile_auto(self, enabled):
        return self._do("set_profile_auto", enabled)


class DisplayPanelTest(unittest.TestCase):
    def handle(self, request, client):
        return display_panel.handle(request, {}, connect=lambda _env: client)

    def test_status_and_editor_strip_private_fields(self):
        client = FakeClient({"status": {"monitors": [{"name": "eDP-1", "serial": "privado", "width": 1920}],
                                       "private": "x"},
                             "editor_state": {"profiles": [{"name": "solo", "token": "secreto"}]}})
        status = self.handle({"action": "status"}, client)
        self.assertTrue(status["connected"])
        self.assertEqual(status["status"]["monitors"][0], {"name": "eDP-1", "width": 1920})
        self.assertNotIn("private", status["status"])
        editor = self.handle({"action": "editor"}, client)
        self.assertEqual(editor["editor"]["profiles"], [{"name": "solo"}])

    def test_preview_transaction_and_validation(self):
        client = FakeClient({"preview": {"id": "tx-1"}, "scale_info": {"sharp": True}})
        self.assertEqual(self.handle({"action": "scale_info", "width": 1920, "height": 1200, "scale": 1.5}, client),
                         {"sharp": True})
        self.assertEqual(self.handle({"action": "preview", "profileName": "solo", "timeoutSeconds": 30,
                                      "saveOnCommit": True}, client), {"id": "tx-1"})
        self.assertEqual(self.handle({"action": "confirm", "transaction": "tx-1"}, client), {"method": "confirm"})
        self.assertEqual(self.handle({"action": "commit", "transaction": "tx-1", "save": True}, client),
                         {"method": "commit"})
        self.assertEqual(self.handle({"action": "revert", "transaction": "tx-1"}, client), {"method": "revert"})
        self.handle({"action": "save", "profile": {"outputs": []}}, client)
        self.handle({"action": "delete", "name": "viejo"}, client)
        self.handle({"action": "auto", "enabled": True}, client)
        methods = [call[0] for call in client.calls]
        self.assertEqual(methods, ["scale_info", "preview", "confirm", "commit", "revert", "save", "delete",
                                   "set_profile_auto"])
        self.assertEqual(client.calls[1][2], {"profile_name": "solo", "profile": None,
                                              "timeout_seconds": 30, "save_on_commit": True})
        for request in ({"action": "scale_info", "width": 0, "height": 100, "scale": 1},
                        {"action": "preview", "profileName": "a", "profile": {}},
                        {"action": "preview", "profileName": "a", "timeoutSeconds": 1},
                        {"action": "confirm", "transaction": ""},
                        {"action": "save", "profile": []},
                        {"action": "auto", "enabled": "si"},
                        {"action": "unknown"}):
            with self.assertRaises(ValueError, msg=request):
                self.handle(request, client)

    def test_connection_error_is_structured_for_status_and_raises_on_action(self):
        error = display.PantallasError("conexion", "Sin socket", {"retry": True})
        client = FakeClient(error=error)
        status = self.handle({"action": "status"}, client)
        self.assertFalse(status["connected"])
        self.assertEqual(status["error"]["code"], "conexion")
        self.assertEqual(status["error"]["data"], {"retry": True})
        with self.assertRaisesRegex(ValueError, "conexion"):
            self.handle({"action": "confirm", "transaction": "tx"}, client)


if __name__ == "__main__":
    unittest.main()
