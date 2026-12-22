"""Modelo acotado de avisos para MNTG. No guarda nada en disco."""
from copy import deepcopy

MAX_ITEMS = 100
MAX_PER_APP = 25


class NotificationStore:
    def __init__(self, max_items=MAX_ITEMS, max_per_app=MAX_PER_APP):
        if max_items < 1 or max_per_app < 1:
            raise ValueError("Límites inválidos")
        self.max_items = max_items
        self.max_per_app = max_per_app
        self.dnd = False
        self._items = []

    def set_dnd(self, enabled):
        self.dnd = bool(enabled)
        return self.dnd

    def add(self, notification):
        if not isinstance(notification, dict):
            raise ValueError("Aviso inválido")
        identifier = notification.get("id")
        app = notification.get("app")
        summary = notification.get("summary")
        if not isinstance(identifier, (str, int)) or isinstance(identifier, bool):
            raise ValueError("ID de aviso inválido")
        if not isinstance(app, str) or not app.strip():
            raise ValueError("Aplicación de aviso inválida")
        if not isinstance(summary, str):
            raise ValueError("Resumen de aviso inválido")
        item = deepcopy(notification)
        item["app"] = app.strip()
        existing = next((index for index, entry in enumerate(self._items)
                         if entry["id"] == identifier), None)
        if existing is not None:
            self._items[existing] = item
        else:
            self._items.insert(0, item)
        self._trim_app(item["app"])
        self._items = self._items[:self.max_items]
        return not self.dnd

    def _trim_app(self, app):
        indexes = [index for index, entry in enumerate(self._items) if entry["app"] == app]
        for index in reversed(indexes[self.max_per_app:]):
            del self._items[index]

    def dismiss(self, identifier):
        for index, entry in enumerate(self._items):
            if entry["id"] == identifier:
                del self._items[index]
                return True
        return False

    def clear(self):
        self._items.clear()

    def items(self):
        return deepcopy(self._items)

    def grouped(self):
        groups = []
        by_app = {}
        for entry in self._items:
            group = by_app.get(entry["app"])
            if group is None:
                group = {"app": entry["app"], "items": []}
                by_app[entry["app"]] = group
                groups.append(group)
            group["items"].append(deepcopy(entry))
        return groups

    def __len__(self):
        return len(self._items)
