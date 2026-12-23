.pragma library
.import "SurfaceMath.js" as SM

const GAP = 8
const BAR_HEIGHT = 32
const DEFAULTS = {
    top: 820,
    apps: 622,
    history: 1120,
    historySplit: 0.55,
    emoji: 620,
    sidebarMin: 360,
    sidebarMax: 428,
    sidebar: 404,
    launcher: 622,
    control: 404,
    alerts: 404,
    clock: 490,
    overview: 820,
    osd: 56
}
const KIND_MIN = {
    top: 490,
    apps: 360,
    history: 560,
    emoji: 360,
    sidebar: 360,
    control: 360,
    alerts: 360,
    clock: 360,
    overview: 490
}

function widthForKind(kind) {
    if (!kind) return DEFAULTS.sidebar
    if (kind === "sidebar") return DEFAULTS.sidebar
    if (kind === "history") return DEFAULTS.history
    if (Object.prototype.hasOwnProperty.call(DEFAULTS, kind)) return DEFAULTS[kind]
    return 404
}

function record(spec) {
    const kind = spec.kind || "sidebar"
    const osd = kind === "osd"
    let desiredWidth = spec.desiredWidth !== undefined ? spec.desiredWidth : widthForKind(kind)
    if (kind === "sidebar" || kind === "control" || kind === "alerts") {
        desiredWidth = Math.max(DEFAULTS.sidebarMin,
            Math.min(DEFAULTS.sidebarMax, desiredWidth))
    }
    if (kind === "history") desiredWidth = Math.min(DEFAULTS.history, desiredWidth)
    const minWidth = spec.minWidth !== undefined
        ? spec.minWidth
        : Math.min(desiredWidth, KIND_MIN[kind] !== undefined ? KIND_MIN[kind] : 0)
    return {
        id: spec.id,
        kind: kind,
        anchor: osd ? "center" : (spec.anchor === "bottom" ? "bottom" : "top"),
        align: osd ? "left" : (spec.align === "left" || spec.align === "right" ? spec.align : "center"),
        desiredWidth: desiredWidth,
        desiredHeight: spec.desiredHeight !== undefined ? spec.desiredHeight : (osd ? 216 : 300),
        minWidth: minWidth,
        minHeight: spec.minHeight !== undefined ? spec.minHeight : 0,
        priority: spec.priority !== undefined ? spec.priority : 0,
        input: osd ? spec.input === true : spec.input !== false,
        focus: !osd && spec.focus !== undefined ? spec.focus : null,
        model: spec.model !== undefined ? spec.model : null,
        reserve: spec.reserve || 0
    }
}

function normalizeBar(bar, screen) {
    const source = bar || {}
    const visible = source.visible !== false
    const height = visible ? (source.height !== undefined ? source.height : BAR_HEIGHT) : 0
    const islands = []
    if (visible) {
        if (source.islands && source.islands.length) {
            for (const raw of source.islands) {
                if (!raw || raw.width <= 0 || raw.height <= 0) continue
                islands.push({
                    x: raw.x, y: raw.y, width: raw.width, height: raw.height,
                    x0: raw.x, x1: raw.x + raw.width
                })
            }
        } else {
            islands.push({x: 0, y: 0, width: screen.width, height: height, x0: 0, x1: screen.width})
        }
    }
    const reserve = source.reserve !== undefined ? source.reserve : height
    return {visible: visible, height: height, reserve: reserve, islands: islands}
}

function positionY(item, screen, barH, bottomH) {
    if (item.spec.anchor === "bottom") item.y = screen.height - bottomH - item.height
    else if (item.spec.anchor === "center") item.y = (screen.height - item.height) / 2
    else item.y = barH
}

function positionX(item, screen) {
    if (item.spec.align === "left") item.x = 0
    else if (item.spec.align === "right") item.x = screen.width - item.width
    else item.x = (screen.width - item.width) / 2
}

function overlaps(a, b) {
    return a.x < b.x + b.width - Number.EPSILON && a.x + a.width > b.x + Number.EPSILON
        && a.y < b.y + b.height - Number.EPSILON && a.y + a.height > b.y + Number.EPSILON
}

function itemRect(item) {
    return {x: item.x, y: item.y, width: item.width, height: item.height}
}

function suspend(item) {
    item.active = false
}

function layoutScreen(input) {
    const sourceScreen = input.screen || {}
    const screen = {
        width: Math.max(1, sourceScreen.width !== undefined ? sourceScreen.width : 1024),
        height: Math.max(1, sourceScreen.height !== undefined ? sourceScreen.height : 600),
        scale: sourceScreen.scale > 0 ? sourceScreen.scale : 1
    }
    const bar = normalizeBar(input.bar, screen)
    const bottomBarRaw = input.bottomBar || {}
    const bottomVisible = bottomBarRaw.visible === true
    const bottomH = bottomVisible
        ? (bottomBarRaw.height !== undefined ? bottomBarRaw.height : BAR_HEIGHT) : 0
    const topReserve = bar.reserve !== undefined ? bar.reserve : bar.height
    const availH = Math.max(1, screen.height - topReserve - bottomH)

    const items = (input.views || []).map((raw, index) => {
        const spec = record(raw)
        let w = spec.desiredWidth
        if (!isFinite(w) || w <= 0) w = screen.width
        w = Math.min(screen.width, Math.max(1, w))
        if (spec.minWidth > w) w = Math.min(screen.width, spec.minWidth)
        let h = spec.desiredHeight
        if (!isFinite(h) || h <= 0) h = availH
        h = Math.min(availH, Math.max(1, h))
        if (spec.minHeight > h) h = Math.min(availH, spec.minHeight)
        return {
            spec: spec, index: index, id: spec.id,
            width: w, height: h, x: 0, y: 0, active: true,
            resized: false
        }
    })

    const panels = items.filter(item => item.spec.kind !== "osd")
    const osds = items.filter(item => item.spec.kind === "osd")

    // Vertical distribution: shrink scrollable height down to protected minimum first.
    for (const item of items) positionY(item, screen, topReserve, bottomH)
    let guard = 0
    while (guard++ < items.length * 4 + 8) {
        const active = panels.filter(item => item.active)
        const tops = active.filter(item => item.spec.anchor === "top")
        const bottoms = active.filter(item => item.spec.anchor === "bottom")
        if (!tops.length || !bottoms.length) break
        const topBottom = Math.max(...tops.map(item => item.y + item.height))
        const bottomTop = Math.min(...bottoms.map(item => item.y))
        let excess = topBottom - bottomTop
        if (excess <= 0.01) break
        // Reduce slack above minHeight, lower priority first.
        const shrinkable = active
            .filter(item => item.height - item.spec.minHeight > 0.01)
            .sort((a, b) => a.spec.priority - b.spec.priority || b.index - a.index)
        for (const item of shrinkable) {
            if (excess <= 0.01) break
            const slack = item.height - item.spec.minHeight
            const cut = Math.min(slack, excess)
            if (cut > 0) {
                item.height -= cut
                item.resized = true
                excess -= cut
                positionY(item, screen, topReserve, bottomH)
            }
        }
        if (excess > 0.01) {
            // Protected minimums cannot coexist: keep the latest action, suspend the previous.
            const candidates = active.slice().sort((a, b) =>
                a.spec.priority - b.spec.priority || b.index - a.index)
            suspend(candidates[0])
            guard++
        }
    }

    // Horizontal placement.
    for (const item of items) {
        if (item.active) positionX(item, screen)
    }
    guard = 0
    while (guard++ < items.length * items.length + 8) {
        const active = panels.filter(item => item.active)
        let conflict = null
        for (let i = 0; i < active.length && !conflict; i++) {
            for (let j = i + 1; j < active.length; j++) {
                if (overlaps(itemRect(active[i]), itemRect(active[j]))) {
                    conflict = [active[i], active[j]]
                    break
                }
            }
        }
        if (!conflict) break
        const a = conflict[0], b = conflict[1]
        const center = a.spec.align === "center" ? a : (b.spec.align === "center" ? b : null)
        const side = center === a ? (b.spec.align !== "center" ? b : null)
            : (a.spec.align !== "center" ? a : null)
        let shifted = false
        if (center && side) {
            let freeStart, freeEnd
            if (side.spec.align === "right") {
                freeStart = 0
                freeEnd = side.x - GAP
            } else {
                freeStart = side.x + side.width + GAP
                freeEnd = screen.width
            }
            const freeWidth = freeEnd - freeStart
            if (freeWidth >= center.width - 0.01) {
                const candidateX = freeStart + (freeWidth - center.width) / 2
                const oldX = center.x
                center.x = candidateX
                const hitsOther = active.some(other => other !== center && overlaps(itemRect(center), itemRect(other)))
                if (hitsOther) center.x = oldX
                else shifted = true
            }
        }
        if (shifted) continue
        const loser = a.spec.priority < b.spec.priority ? a
            : b.spec.priority < a.spec.priority ? b
            : (a.index > b.index ? a : b)
        suspend(loser)
    }

    // Keep the OSD at the screen edge without moving or shrinking open panels.
    const placed = panels.filter(item => item.active)
    for (const osd of osds) {
        if (placed.some(item => overlaps(osd, item))) suspend(osd)
        else placed.push(osd)
    }

    const activeResults = []
    const suspended = []
    for (const item of items) {
        const spec = item.spec
        if (!item.active) {
            suspended.push({
                id: spec.id, kind: spec.kind, priority: spec.priority,
                model: spec.model, input: spec.input, focus: spec.focus
            })
            continue
        }
        activeResults.push({
            id: spec.id, kind: spec.kind, anchor: spec.anchor, align: spec.align,
            priority: spec.priority, input: spec.input, focus: spec.focus, model: spec.model,
            minWidth: spec.minWidth, minHeight: spec.minHeight,
            desiredWidth: spec.desiredWidth, desiredHeight: spec.desiredHeight,
            reserve: spec.reserve, origin: spec.anchor + "-" + spec.align,
            width: item.width, height: item.height, resized: item.resized,
            rect: {
                x: item.x, y: item.y, width: item.width, height: item.height,
                x1: item.x + item.width, y1: item.y + item.height
            }
        })
    }

    return {
        screen: screen,
        bar: bar,
        topReserve: topReserve,
        available: {width: screen.width, height: availH},
        views: activeResults,
        suspended: suspended,
        suspendedIds: suspended.map(item => item.id)
    }
}

function normalizeSensors(sensors, screen) {
    const out = []
    for (const raw of sensors || []) {
        if (!raw || raw.width <= 0 || raw.height <= 0) continue
        let x = Math.max(0, Math.min(screen.width, raw.x))
        let y = Math.max(0, Math.min(screen.height, raw.y))
        let width = Math.max(0, Math.min(raw.width, screen.width - x))
        let height = Math.max(0, Math.min(raw.height, screen.height - y))
        if (width <= 0 || height <= 0) continue
        // Sensors are thin 2 px strips; clamp the cross axis to the declared zone.
        if (width >= height) height = Math.min(height, 2)
        else width = Math.min(width, 2)
        out.push({x: x, y: y, width: width, height: height})
    }
    return out
}

function resolve(input) {
    const screen = {
        width: Math.max(1, input.screen && input.screen.width !== undefined ? input.screen.width : 1024),
        height: Math.max(1, input.screen && input.screen.height !== undefined ? input.screen.height : 600),
        scale: input.screen && input.screen.scale > 0 ? input.screen.scale : 1
    }
    const layout = layoutScreen({
        screen: screen,
        bar: input.bar,
        bottomBar: input.bottomBar,
        views: input.views
    })
    const scale = screen.scale
    const bar = layout.bar
    const bottomBar = input.bottomBar || {}
    const bottomVisible = bottomBar.visible === true
    const bottomH = bottomVisible
        ? (bottomBar.height !== undefined ? bottomBar.height : BAR_HEIGHT) : 0
    const topReserve = layout.topReserve !== undefined ? layout.topReserve : bar.height
    const seamY = SM.snap(bar.height, scale)
    const bottomSeam = SM.snap(screen.height - bottomH, scale)
    const progress = input.progress || {}
    const joinedIn = input.joined || {}
    const barIslands = bar.islands.map(island => ({
        x: island.x, y: 0, width: island.width, height: seamY
    }))

    const contacts = []
    const shouldersAll = []
    const shouldersInput = []
    const views = []

    for (const item of layout.views) {
        const rect = {
            x: item.rect.x, y: item.rect.y, width: item.rect.width, height: item.rect.height
        }
        const p = progress[item.id] !== undefined ? SM.clamp(progress[item.id], 0, 1) : 1
        const offset = item.kind === "osd" ? (p - 1) * rect.width : SM.motionOffset(p, item.anchor)
        let joined = false
        let gap = 0
        let overlap = 0
        const viewShoulders = []

        if (item.kind === "osd") {
            rect.x += offset
            const r = Math.min(SM.FILLET_MAX, Math.floor(rect.height / 4))
            if (r > 0 && p > 0.05) {
                const edgeX = Math.max(0, rect.x)
                if (rect.y >= r) {
                    viewShoulders.push({
                        corner: {x: edgeX, y: rect.y},
                        center: {x: edgeX + r, y: rect.y - r},
                        box: {x: edgeX, y: rect.y - r, width: r, height: r},
                        radius: r,
                        quadrant: "left-top"
                    })
                }
                if (rect.y + rect.height <= screen.height - r) {
                    viewShoulders.push({
                        corner: {x: edgeX, y: rect.y + rect.height},
                        center: {x: edgeX + r, y: rect.y + rect.height + r},
                        box: {x: edgeX, y: rect.y + rect.height, width: r, height: r},
                        radius: r,
                        quadrant: "left-bottom"
                    })
                }
            }
        } else if (item.anchor === "top" && bar.visible) {
            const panelEdge = rect.y + offset
            const contact = SM.measureContact(barIslands, rect, seamY, panelEdge)
            gap = contact.g
            overlap = contact.w
            joined = SM.stepContact(!!joinedIn[item.id], gap, overlap, true)
            if (joined) {
                rect.y = seamY
                for (const island of barIslands) {
                    const w = SM.overlapWidth(island.x, island.x + island.width, rect.x, rect.x + rect.width)
                    if (w >= SM.CONTACT_MIN_W - SM.EPS) {
                        contacts.push({x: Math.max(island.x, rect.x), y: seamY, width: w, progress: p})
                        const shoulders = SM.shouldersForJoin(island, rect, seamY, SM.FILLET_MAX)
                        for (const sh of shoulders) viewShoulders.push(sh)
                    }
                }
            } else {
                rect.y = Math.min(panelEdge, Math.max(topReserve, screen.height - rect.height))
            }
        } else if (item.anchor === "bottom" && bottomVisible) {
            const panelBottom = rect.y + rect.height + offset
            const islands = (bottomBar.islands || []).map(island => ({
                x: island.x, y: bottomSeam, width: island.width, height: island.height || bottomH
            }))
            const contact = {g: bottomSeam - panelBottom, w: 0}
            for (const island of islands) {
                contact.w = Math.max(contact.w, SM.overlapWidth(
                    island.x, island.x + island.width, rect.x, rect.x + rect.width))
            }
            gap = contact.g
            overlap = contact.w
            joined = SM.stepContact(!!joinedIn[item.id], gap, overlap, true)
            if (joined) {
                rect.y = bottomSeam - rect.height
                for (const island of islands) {
                    const w = SM.overlapWidth(island.x, island.x + island.width, rect.x, rect.x + rect.width)
                    if (w >= SM.CONTACT_MIN_W - SM.EPS) {
                        contacts.push({x: Math.max(island.x, rect.x), y: bottomSeam, width: w, progress: p})
                        const shoulders = SM.shouldersForJoin(rect, island, bottomSeam, SM.FILLET_MAX)
                        for (const sh of shoulders) viewShoulders.push(sh)
                    }
                }
            } else {
                rect.y = rect.y + offset
                if (rect.y < topReserve) rect.y = topReserve
            }
        } else {
            rect.y = rect.y + offset
            if (item.anchor === "top") {
                rect.y = Math.min(rect.y, Math.max(topReserve, screen.height - rect.height))
            } else if (item.anchor === "bottom") {
                const r = Math.min(SM.FILLET_MAX, Math.floor(rect.width / 4))
                if (r > 0 && p > 0.05) {
                    const edgeY = screen.height
                    if (rect.x >= r) {
                        viewShoulders.push({
                            corner: {x: rect.x, y: edgeY},
                            center: {x: rect.x - r, y: edgeY - r},
                            box: {x: rect.x - r, y: edgeY - r, width: r, height: r},
                            radius: r,
                            quadrant: "bottom-left"
                        })
                    }
                    if (rect.x + rect.width <= screen.width - r) {
                        viewShoulders.push({
                            corner: {x: rect.x + rect.width, y: edgeY},
                            center: {x: rect.x + rect.width + r, y: edgeY - r},
                            box: {x: rect.x + rect.width, y: edgeY - r, width: r, height: r},
                            radius: r,
                            quadrant: "bottom-right"
                        })
                    }
                }
            }
        }

        for (const sh of viewShoulders) {
            shouldersAll.push(sh)
            if (item.input !== false) shouldersInput.push(sh)
        }
        views.push({
            id: item.id, kind: item.kind, anchor: item.anchor, align: item.align,
            priority: item.priority, input: item.input, focus: item.focus, model: item.model,
            minWidth: item.minWidth, minHeight: item.minHeight,
            desiredWidth: item.desiredWidth, desiredHeight: item.desiredHeight,
            reserve: item.reserve, origin: item.origin,
            inputZone: item.input ? {x: rect.x, y: rect.y, width: rect.width, height: rect.height} : null,
            resized: item.resized, progress: p, offset: offset, joined: joined,
            gap: gap, overlap: overlap, shoulders: viewShoulders,
            rect: {
                x: rect.x, y: rect.y, width: rect.width, height: rect.height,
                x1: rect.x + rect.width, y1: rect.y + rect.height
            }
        })
    }

    // Dos paneles pueden compartir un borde tras repartir el alto disponible.
    for (const top of views) {
        if (top.anchor !== "top") continue
        for (const bottom of views) {
            if (bottom.anchor !== "bottom" || SM.snap(top.rect.y1,scale) !== SM.snap(bottom.rect.y,scale)) continue
            const w = SM.overlapWidth(top.rect.x, top.rect.x1, bottom.rect.x, bottom.rect.x1)
            if (w >= SM.CONTACT_MIN_W - SM.EPS)
                contacts.push({x: Math.max(top.rect.x,bottom.rect.x), y: SM.snap(bottom.rect.y,scale),
                               width: w, progress: Math.min(top.progress,bottom.progress)})
        }
    }

    const shapeRects = []
    if (bar.visible) {
        for (const island of barIslands) shapeRects.push(island)
    }
    for (const view of views) shapeRects.push(view.rect)

    const shape = SM.contour(shapeRects)
    const inputRects = []
    if (bar.visible) {
        for (const island of barIslands) inputRects.push(island)
    }
    for (const view of views) {
        if (view.input !== false) inputRects.push(view.rect)
    }
    const sensors = normalizeSensors(input.sensors, screen)
    for (const sensor of sensors) inputRects.push(sensor)
    const regionPhysical = SM.physicalBands(inputRects, shouldersInput, scale)
    const regionBands = SM.inputBands(inputRects, shouldersInput, scale)

    let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity
    for (const rect of shapeRects) {
        minX = Math.min(minX, rect.x)
        minY = Math.min(minY, rect.y)
        maxX = Math.max(maxX, rect.x + rect.width)
        maxY = Math.max(maxY, rect.y + rect.height)
    }
    if (!shapeRects.length) { minX = 0; minY = 0; maxX = screen.width; maxY = bar.height }

    return {
        screen: screen,
        bar: {
            visible: bar.visible, height: bar.height, reserve: topReserve, edge: seamY,
            islands: barIslands
        },
        available: layout.available,
        views: views,
        suspended: layout.suspended,
        suspendedIds: layout.suspendedIds,
        frame: SM.screenFrame(screen, bar.visible ? barIslands : [], views),
        contacts: contacts,
        shoulders: shouldersAll,
        sensors: sensors,
        shape: shape,
        regionPhysical: regionPhysical,
        regionBands: regionBands,
        bounds: {
            x: minX, y: minY, width: maxX - minX, height: maxY - minY,
            right: maxX, bottom: maxY
        }
    }
}

function splitForView(view) {
    if (!view || view.kind !== "history") return null
    return SM.splitHistory(view.rect.width)
}
