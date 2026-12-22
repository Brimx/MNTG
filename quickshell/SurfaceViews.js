.pragma library

// Bottom selectors can coexist with a top companion panel. Everything else
// keeps the exclusive drawer behaviour used by the IPC tests.
const BOTTOM_PAGES = ["clipboard", "emoji", "launcher"]
const TOP_COMPANIONS = ["control", "alerts", "clock"]

function isBottom(name) {
    return BOTTOM_PAGES.includes(name)
}

function isTopCompanion(name) {
    return TOP_COMPANIONS.includes(name)
}

function activePages(page, companion) {
    const out = []
    if (page) out.push(page)
    if (companion && companion !== page) out.push(companion)
    return out
}

function togglePair(page, companion, name) {
    if (name === page) {
        return {page: companion || "", companion: ""}
    }
    if (name === companion) {
        return {page: page || "", companion: ""}
    }
    if (isBottom(name)) {
        if (isBottom(page)) return {page: name, companion: ""}
        if (isBottom(companion)) return {page: page || "", companion: name}
        if (isTopCompanion(page)) return {page: page, companion: name}
        return {page: name, companion: ""}
    }
    if (isTopCompanion(name)) {
        if (isTopCompanion(page)) {
            return {page: name, companion: isBottom(companion) ? companion : ""}
        }
        if (isBottom(page)) return {page: name, companion: page}
        return {page: name, companion: isBottom(companion) ? companion : ""}
    }
    return {page: name, companion: ""}
}

function closePair(page, companion, name) {
    if (name === page) return {page: companion || "", companion: ""}
    if (name === companion) return {page: page || "", companion: ""}
    return {page: page || "", companion: companion || ""}
}

function focusPage(page, companion) {
    const pages = activePages(page, companion)
    return pages.find(name => isBottom(name)) || pages[0] || ""
}

function bottomPage(page, companion) {
    const pages = activePages(page, companion)
    return pages.find(name => isBottom(name)) || ""
}

function mainPage(page, companion) {
    const pages = activePages(page, companion)
    return pages.find(name => !isBottom(name)) || ""
}
