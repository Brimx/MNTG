.pragma library

function fold(value) {
    return String(value).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
}

function initial(name) {
    const c = fold(name).charAt(0).toUpperCase()
    return /[A-Z]/.test(c) ? c : "#"
}

function catalog(entries) {
    return entries.map(e => {
        const label = fold(e.name)
        const terms = fold([e.name, e.id, e.comment, e.alias, ...(e.categories || []), ...(e.keywords || [])].join(" "))
        return Object.assign({}, e, {label, terms, initial:initial(e.name)})
    }).sort((a,b) => (a.initial === "#") !== (b.initial === "#") ? (a.initial === "#" ? -1 : 1)
          : a.name.localeCompare(b.name) || a.id.localeCompare(b.id))
}

function search(entries, text) {
    const query = fold(text.trim())
    const words = query.split(/\s+/)
    const groups = [[], [], [], []]
    for (const e of entries) {
        if (!words.every(w => e.terms.includes(w))) continue
        groups[e.label === query ? 0 : e.label.startsWith(query) ? 1 : e.label.includes(query) ? 2 : 3].push(e)
    }
    return groups[0].concat(groups[1], groups[2], groups[3])
}

function without(order, id) {
    return order.map(item => item.type === "app" ? item :
        Object.assign({}, item, {apps:item.apps.filter(x => x !== id)}))
        .filter(item => item.type === "app" ? item.id !== id : item.apps.length)
}

function contains(order, id) {
    return order.some(item => item.type === "app" ? item.id === id : item.apps.includes(id))
}
