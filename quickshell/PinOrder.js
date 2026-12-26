.pragma library

function app(id) {
    return { type: "app", id }
}

function copy(order) {
    return order.map(pin => pin.type === "app" ? app(pin.id) :
        { type: "folder", name: pin.name, apps: pin.apps.slice() })
}

function items(order, folder) {
    return folder < 0 ? order : order[folder].apps
}

function move(order, folder, from, to) {
    const next = copy(order)
    const list = items(next, folder)
    list.splice(to, 0, list.splice(from, 1)[0])
    return next
}

function remove(order, folder, index) {
    const next = copy(order)
    items(next, folder).splice(index, 1)
    if (folder >= 0 && !next[folder].apps.length)
        next.splice(folder, 1)
    return next
}

function createFolder(order, index, name, other = -1) {
    const next = copy(order)
    const ids = [next[index].id]
    if (other >= 0)
        ids.unshift(next[other].id)
    next[index] = { type: "folder", name, apps: ids }
    if (other >= 0)
        next.splice(other, 1)
    return next
}

function renameFolder(order, index, name) {
    const next = copy(order)
    next[index].name = name
    return next
}

function dissolveFolder(order, index) {
    const next = copy(order)
    next.splice(index, 1, ...next[index].apps.map(app))
    return next
}

function moveInto(order, index, target) {
    const next = copy(order)
    next[target].apps.push(next[index].id)
    next.splice(index, 1)
    return next
}

function moveOut(order, folder, index) {
    const next = copy(order)
    const id = next[folder].apps.splice(index, 1)[0]
    next.splice(folder + 1, 0, app(id))
    if (!next[folder].apps.length)
        next.splice(folder, 1)
    return next
}
