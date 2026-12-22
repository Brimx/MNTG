import unittest

import notifications


class NotificacionesTest(unittest.TestCase):
    def test_limits_replacement_dnd_and_grouping(self):
        store = notifications.NotificationStore(max_items=5, max_per_app=3)
        for index in range(4):
            store.add({"id": f"a{index}", "app": "Chat", "summary": f"msg {index}"})
        # Se conservan los tres más recientes de la app.
        self.assertEqual([item["id"] for item in store.items()], ["a3", "a2", "a1"])
        store.add({"id": "b0", "app": "Correo", "summary": "uno"})
        store.add({"id": "b1", "app": "Correo", "summary": "dos"})
        self.assertEqual(len(store), 5)
        # Reemplazo por ID sin duplicar y sin mover la entrada.
        self.assertTrue(store.add({"id": "b0", "app": "Correo", "summary": "actualizado"}))
        self.assertEqual(len(store), 5)
        self.assertEqual(next(item for item in store.items() if item["id"] == "b0")["summary"],
                         "actualizado")
        store.set_dnd(True)
        self.assertFalse(store.add({"id": "c0", "app": "Sistema", "summary": "nuevo"}))
        self.assertEqual(store.dnd, True)
        groups = store.grouped()
        self.assertEqual([group["app"] for group in groups], ["Sistema", "Correo", "Chat"])
        self.assertTrue(store.dismiss("c0"))
        self.assertFalse(store.dismiss("no-existe"))
        store.clear()
        self.assertEqual(len(store), 0)

    def test_invalid_and_global_limit(self):
        store = notifications.NotificationStore(max_items=3, max_per_app=10)
        for invalid in (None, {}, {"id": True, "app": "A", "summary": "x"},
                        {"id": 1, "app": "", "summary": "x"},
                        {"id": 1, "app": "A", "summary": 3}):
            with self.assertRaises(ValueError):
                store.add(invalid)
        for index in range(5):
            store.add({"id": index, "app": f"App{index}", "summary": "x"})
        self.assertEqual([item["id"] for item in store.items()], [4, 3, 2])
        with self.assertRaises(ValueError):
            notifications.NotificationStore(max_items=0)


if __name__ == "__main__":
    unittest.main()
