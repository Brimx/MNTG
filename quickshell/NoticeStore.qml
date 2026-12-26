import QtQuick

QtObject {
    id: store
    property var items: []
    readonly property int count: items.length
    // notify-send -i llega como image://icon/…, que pinta un damero si el tema no lo tiene.
    function iconOf(notice): string {
        const image = notice?.image ?? ""
        return notice?.appIcon || (image.startsWith("image://icon/") ? image.slice(13).split("?")[0] : "")
    }
    readonly property var groups: {
        const groups = []
        const byApp = new Map()
        for (const entry of items) {
            const app = entry.notice?.appName?.trim() || qsTr("Sistema")
            const icon = store.iconOf(entry.notice)
            if (!byApp.has(app)) {
                const group = {app, icon, entries:[]}
                groups.push(group)
                byApp.set(app, group)
            } else if (!byApp.get(app).icon && icon) {
                byApp.get(app).icon = icon
            }
            byApp.get(app).entries.push(entry)
        }
        return groups
    }
    function remove(id) {
        items = items.filter(entry => entry.id !== id)
    }
    function receive(notice, time = new Date()) {
        const id = notice.id
        const updated = items.slice()
        const index = updated.findIndex(item => item.id === id)
        if (index < 0 || updated[index].notice !== notice) {
            notice.closed.connect(() => {
                if (store.items.some(item => item.id === id && item.notice === notice)) store.remove(id)
            })
        }
        const entry = {id, notice, time}
        if (index < 0) updated.unshift(entry)
        else updated[index] = entry
        const counts = new Map(), excess = []
        items = updated.filter((item,i) => {
            const app = item.notice?.appName?.trim() ?? ""
            const n = (counts.get(app) ?? 0) + 1
            counts.set(app, n)
            if (n <= 25 && i < 100) return true
            excess.push(item)
            return false
        })
        for (const item of excess) item.notice?.expire()
    }
    function clear(app) {
        const targets = app === undefined ? items.slice() : groups.find(g => g.app === app)?.entries ?? []
        const ids = new Set(targets.map(e => e.id))
        items = items.filter(e => !ids.has(e.id))
        for (const entry of targets) entry.notice?.dismiss()
    }
}
