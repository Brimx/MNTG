import QtQuick

// Mantiene a la vista el control que recibe el foco de teclado.
QtObject {
    id: root
    required property Flickable view
    readonly property Item focused: view?.Window.activeFocusItem ?? null
    onFocusedChanged: {
        let parent = focused
        while (parent && parent !== view.contentItem) parent = parent.parent
        if (!parent) return
        const y = focused.mapToItem(view.contentItem, 0, 0).y
        if (y < view.contentY) view.contentY = Math.max(0, y - 8)
        else if (y + focused.height > view.contentY + view.height)
            view.contentY = y + focused.height - view.height + 8
    }
}
