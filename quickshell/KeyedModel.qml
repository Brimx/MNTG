import QtQuick

// Equivale al ScriptModel de Quickshell (que no carga fuera de `qs`): sincroniza
// por clave para que un Repeater conserve los delegados que no cambian.
ListModel {
    id: model
    required property var items
    property var keyOf: item => String(item.id)
    property var byKey: ({})
    property var keys: []

    function sync() {
        // Lo retirado se conserva una vuelta: su delegado aún evalúa enlaces mientras muere.
        const next = {}
        for (const key of keys) next[key] = byKey[key]
        keys = items.map(keyOf)
        for (let i = count - 1; i >= 0; i--)
            if (!keys.includes(get(i).key)) remove(i)
        items.forEach((item, i) => next[keys[i]] = item)
        // Antes de insertar: los delegados nuevos ya deben encontrar su dato.
        byKey = next
        keys.forEach((key, i) => {
            let j = i
            while (j < count && get(j).key !== key) j++
            if (j === count) insert(i, {key})
            else if (j !== i) move(j, i, 1)
        })
    }
    onItemsChanged: sync()
    Component.onCompleted: sync()
}
