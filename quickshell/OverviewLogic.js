.pragma library

function valid(space, specials) {
    return Number.isInteger(space) ? space > 0 :
        specials.includes(space) && /^special(:[a-zA-Z0-9_.-]+)?$/.test(space)
}

function moveCommand(address, target, specials) {
    const hex = address.replace(/^0x/, "")
    if (!valid(target, specials) || !/^[a-fA-F0-9]+$/.test(hex)) return ""
    return 'hl.dsp.window.move({window = "address:0x' + hex +
        '", workspace = "' + target + '", follow = false})'
}

function describe(win) {
    const ws = win.workspace, m = win.monitor, info = win.lastIpcObject
    if (!ws || !m || !win.address || info.mapped === false || info.hidden) return null
    const rotated = (m.lastIpcObject.transform ?? 0) % 2
    const width = Math.max(1, (rotated ? m.height : m.width) / (m.scale || 1))
    const height = Math.max(1, (rotated ? m.width : m.height) / (m.scale || 1))
    return {
        id: win.address, handle: win, monitor: m, space: ws.id > 0 ? ws.id : ws.name,
        app: info.class || win.wayland?.appId || win.title || "—",
        active: win.activated, rank: info.focusHistoryID ?? 0,
        x: ((info.at?.[0] ?? m.x) - m.x) / width,
        y: ((info.at?.[1] ?? m.y) - m.y) / height,
        w: (info.size?.[0] ?? width) / width, h: (info.size?.[1] ?? height) / height
    }
}

function resolve(entry, windows, monitors) {
    const win = windows.find(t => t === entry.handle && t.address === entry.id)
    if (!win || !win.monitor || win.monitor !== entry.monitor ||
        !monitors.includes(win.monitor) || describe(win)?.space !== entry.space) return null
    return win
}
