.pragma library

const CONTACT_ENTER_G = 6
const CONTACT_EXIT_G = 14
const CONTACT_MIN_W = 32
const FILLET_MAX = 12
const OPEN_MS = 240
const CLOSE_MS = 167
const REVEAL_TOP = 24
const REVEAL_BOTTOM = 18
const EPS = 1e-6

function clamp(value, low, high) {
    return Math.max(low, Math.min(high, value))
}

function snap(value, scale) {
    const s = scale > 0 ? scale : 1
    return Math.round(value * s) / s
}

function bounds(rect) {
    return {
        x: rect.x, y: rect.y,
        width: rect.width, height: rect.height,
        x0: rect.x, y0: rect.y,
        x1: rect.x + rect.width, y1: rect.y + rect.height
    }
}

function validRect(rect) {
    return !!rect && rect.width > EPS && rect.height > EPS
}

function mergeIntervals(intervals) {
    const list = intervals
        .filter(pair => pair[1] - pair[0] > EPS)
        .map(pair => [pair[0], pair[1]])
        .sort((a, b) => a[0] - b[0] || a[1] - b[1])
    const merged = []
    for (const pair of list) {
        const last = merged[merged.length - 1]
        if (last && pair[0] <= last[1] + EPS) last[1] = Math.max(last[1], pair[1])
        else merged.push(pair)
    }
    return merged
}

function sameIntervals(a, b) {
    if (a.length !== b.length) return false
    for (let i = 0; i < a.length; i++) {
        if (Math.abs(a[i][0] - b[i][0]) > EPS || Math.abs(a[i][1] - b[i][1]) > EPS) return false
    }
    return true
}

function subtractInterval(range, cover) {
    let pieces = [range.slice()]
    for (const cut of cover) {
        const next = []
        for (const piece of pieces) {
            if (cut[1] <= piece[0] + EPS || cut[0] >= piece[1] - EPS) {
                next.push(piece)
                continue
            }
            if (cut[0] > piece[0] + EPS) next.push([piece[0], cut[0]])
            if (cut[1] < piece[1] - EPS) next.push([cut[1], piece[1]])
        }
        pieces = next
    }
    return pieces
}

function overlapWidth(a0, a1, b0, b1) {
    return Math.max(0, Math.min(a1, b1) - Math.max(a0, b0))
}

function unionBands(rects) {
    const rs = rects.filter(validRect).map(bounds)
    if (!rs.length) return []
    const ys = []
    for (const r of rs) { ys.push(r.y0, r.y1) }
    ys.sort((a, b) => a - b)
    const unique = []
    for (const y of ys) {
        if (!unique.length || y - unique[unique.length - 1] > EPS) unique.push(y)
    }
    const bands = []
    for (let i = 0; i + 1 < unique.length; i++) {
        const y0 = unique[i], y1 = unique[i + 1]
        if (y1 - y0 <= EPS) continue
        const mid = (y0 + y1) / 2
        const intervals = mergeIntervals(
            rs.filter(r => r.y0 < mid && r.y1 > mid).map(r => [r.x0, r.x1])
        )
        if (!intervals.length) continue
        const last = bands[bands.length - 1]
        if (last && Math.abs(last.y1 - y0) <= EPS && sameIntervals(last.intervals, intervals)) {
            last.y1 = y1
        } else {
            bands.push({y0: y0, y1: y1, intervals: intervals})
        }
    }
    return bands
}

function components(bands) {
    const parent = []
    const nodes = []
    function find(a) { while (parent[a] !== a) { parent[a] = parent[parent[a]]; a = parent[a] } return a }
    function join(a, b) {
        const ra = find(a), rb = find(b)
        if (ra !== rb) parent[rb] = ra
    }
    const byBand = []
    for (let b = 0; b < bands.length; b++) {
        const row = []
        for (const interval of bands[b].intervals) {
            const index = nodes.length
            nodes.push({band: b, x0: interval[0], x1: interval[1], y0: bands[b].y0, y1: bands[b].y1})
            parent.push(index)
            row.push(index)
        }
        byBand.push(row)
        if (b > 0) {
            for (const a of row) {
                for (const prev of byBand[b - 1]) {
                    if (overlapWidth(nodes[a].x0, nodes[a].x1, nodes[prev].x0, nodes[prev].x1) > EPS)
                        join(a, prev)
                }
            }
        }
    }
    const groups = new Map()
    for (let i = 0; i < nodes.length; i++) {
        const root = find(i)
        if (!groups.has(root)) groups.set(root, [])
        groups.get(root).push(nodes[i])
    }
    const result = []
    let id = 0
    for (const pieces of groups.values()) {
        const box = {
            x0: Math.min(...pieces.map(p => p.x0)),
            y0: Math.min(...pieces.map(p => p.y0)),
            x1: Math.max(...pieces.map(p => p.x1)),
            y1: Math.max(...pieces.map(p => p.y1))
        }
        result.push({
            id: id++,
            pieces: pieces,
            bbox: {x: box.x0, y: box.y0, width: box.x1 - box.x0, height: box.y1 - box.y0}
        })
    }
    return result
}

function mergeSegments(segments, horizontal) {
    const groups = new Map()
    for (const seg of segments) {
        const key = Math.round((horizontal ? seg.y0 : seg.x0) * 1e6) / 1e6
        if (!groups.has(key)) groups.set(key, [])
        groups.get(key).push(seg)
    }
    const out = []
    for (const list of groups.values()) {
        list.sort((a, b) => horizontal ? a.x0 - b.x0 : a.y0 - b.y0)
        let current = null
        for (const seg of list) {
            const start = horizontal ? seg.x0 : seg.y0
            const end = horizontal ? seg.x1 : seg.y1
            if (current && start <= current.end + EPS) {
                current.end = Math.max(current.end, end)
            } else {
                if (current) out.push(current)
                current = {coord: horizontal ? seg.y0 : seg.x0, start: start, end: end}
            }
        }
        if (current) out.push(current)
    }
    return out.map(seg => horizontal
        ? {x0: seg.start, y0: seg.coord, x1: seg.end, y1: seg.coord}
        : {x0: seg.coord, y0: seg.start, x1: seg.coord, y1: seg.end})
}

function traceLoops(segments) {
    const key = p => Math.round(p.x * 1e5) / 1e5 + "," + Math.round(p.y * 1e5) / 1e5
    const edges = segments.map((seg, index) => {
        const a = {x: seg.x0, y: seg.y0}, b = {x: seg.x1, y: seg.y1}
        return {index, a: a, b: b, used: false}
    })
    const at = new Map()
    function push(p, edge) {
        const k = key(p)
        if (!at.has(k)) at.set(k, [])
        at.get(k).push(edge)
    }
    for (const edge of edges) { push(edge.a, edge); push(edge.b, edge) }
    const loops = []
    for (const edge of edges) {
        if (edge.used) continue
        edge.used = true
        const loop = [edge.a, edge.b]
        let current = edge.b
        let guard = 0
        while (guard++ < edges.length + 4) {
            if (key(current) === key(loop[0])) break
            const candidates = (at.get(key(current)) || []).filter(item => !item.used)
            if (!candidates.length) break
            const next = candidates[0]
            next.used = true
            current = key(next.a) === key(current) ? next.b : next.a
            loop.push(current)
        }
        loops.push(loop)
    }
    return loops
}

function contour(rects) {
    const bands = unionBands(rects)
    const groups = components(bands)
    const hSegments = []
    const vSegments = []
    for (let i = 0; i < bands.length; i++) {
        const band = bands[i]
        const above = i > 0 && Math.abs(bands[i - 1].y1 - band.y0) <= EPS ? bands[i - 1].intervals : []
        const below = i + 1 < bands.length && Math.abs(bands[i + 1].y0 - band.y1) <= EPS ? bands[i + 1].intervals : []
        for (const interval of band.intervals) {
            for (const piece of subtractInterval(interval, above)) {
                hSegments.push({x0: piece[0], y0: band.y0, x1: piece[1], y1: band.y0})
            }
            for (const piece of subtractInterval(interval, below)) {
                hSegments.push({x0: piece[0], y0: band.y1, x1: piece[1], y1: band.y1})
            }
            vSegments.push({x0: interval[0], y0: band.y0, x1: interval[0], y1: band.y1})
            vSegments.push({x0: interval[1], y0: band.y0, x1: interval[1], y1: band.y1})
        }
    }
    const segments = mergeSegments(hSegments, true).concat(mergeSegments(vSegments, false))
    let perimeter = 0
    for (const seg of segments) perimeter += Math.abs(seg.x1 - seg.x0) + Math.abs(seg.y1 - seg.y0)
    const loops = traceLoops(segments)
    let seamSegments = 0
    for (const seg of segments) {
        if (Math.abs(seg.y0 - seg.y1) < EPS) {
            for (const other of bands) {
                if (Math.abs(other.y0 - seg.y0) < EPS || Math.abs(other.y1 - seg.y0) < EPS) {
                    // Only count boundary that is actually exposed; internal seams were subtracted.
                    seamSegments++
                    break
                }
            }
        }
    }
    return {
        bands: bands,
        components: groups,
        componentCount: groups.length,
        segments: segments,
        loops: loops,
        perimeter: perimeter,
        boundarySegments: seamSegments
    }
}

function shoulderRadius(verticalEdge, horizontalEdge, maxRadius) {
    const limit = maxRadius === undefined ? FILLET_MAX : maxRadius
    return Math.min(limit, verticalEdge / 2, horizontalEdge / 2)
}

function shouldersForJoin(upper, lower, seamY, maxRadius) {
    const u = bounds(upper), l = bounds(lower)
    const limit = maxRadius === undefined ? FILLET_MAX : maxRadius
    const out = []
    if (Math.abs(u.x0 - l.x0) <= EPS && Math.abs(u.x1 - l.x1) <= EPS) return out
    // Left side
    if (l.x0 < u.x0 - EPS) {
        const r = shoulderRadius(u.height, u.x0 - l.x0, limit)
        if (r > 0.01) out.push({
            side: "left", quadrant: "top-left",
            box: {x: u.x0 - r, y: seamY - r, width: r, height: r},
            center: {x: u.x0 - r, y: seamY - r},
            corner: {x: u.x0, y: seamY}, radius: r
        })
    } else if (u.x0 < l.x0 - EPS) {
        const r = shoulderRadius(l.height, l.x0 - u.x0, limit)
        if (r > 0.01) out.push({
            side: "left", quadrant: "bottom-left",
            box: {x: l.x0 - r, y: seamY, width: r, height: r},
            center: {x: l.x0 - r, y: seamY + r},
            corner: {x: l.x0, y: seamY}, radius: r
        })
    }
    // Right side
    if (l.x1 > u.x1 + EPS) {
        const r = shoulderRadius(u.height, l.x1 - u.x1, limit)
        if (r > 0.01) out.push({
            side: "right", quadrant: "top-right",
            box: {x: u.x1, y: seamY - r, width: r, height: r},
            center: {x: u.x1 + r, y: seamY - r},
            corner: {x: u.x1, y: seamY}, radius: r
        })
    } else if (u.x1 > l.x1 + EPS) {
        const r = shoulderRadius(l.height, u.x1 - l.x1, limit)
        if (r > 0.01) out.push({
            side: "right", quadrant: "bottom-right",
            box: {x: l.x1, y: seamY, width: r, height: r},
            center: {x: l.x1 + r, y: seamY + r},
            corner: {x: l.x1, y: seamY}, radius: r
        })
    }
    return out
}

function lensInside(shoulder, x, y) {
    const b = shoulder.box
    if (x < b.x - EPS || x > b.x + b.width + EPS || y < b.y - EPS || y > b.y + b.height + EPS)
        return false
    const dx = x - shoulder.center.x, dy = y - shoulder.center.y
    return dx * dx + dy * dy >= shoulder.radius * shoulder.radius - 1e-5
}

function lensIntervalAt(shoulder, y) {
    const b = shoulder.box, c = shoulder.center, r = shoulder.radius
    if (y < b.y - EPS || y > b.y + b.height + EPS) return null
    const dy = y - c.y
    if (Math.abs(dy) > r + EPS) return null
    const dx = Math.sqrt(Math.max(0, r * r - dy * dy))
    const cornerX = shoulder.corner.x
    const towardCorner = cornerX >= c.x ? 1 : -1
    const arc = c.x + towardCorner * dx
    const lo = Math.min(cornerX, arc), hi = Math.max(cornerX, arc)
    if (hi - lo <= EPS) return null
    return [lo, hi]
}

function containsPoint(rects, shoulders, x, y) {
    for (const r of rects) {
        const b = bounds(r)
        if (x >= b.x0 - EPS && x <= b.x1 + EPS && y >= b.y0 - EPS && y <= b.y1 + EPS) return true
    }
    for (const shoulder of shoulders || []) {
        if (lensInside(shoulder, x, y)) return true
    }
    return false
}

function physicalBands(rects, shoulders, scale, curveBands) {
    const s = scale > 0 ? scale : 1
    const count = Math.max(2, curveBands || 8)
    const out = []
    const rs = rects.filter(validRect).map(r => {
        const b = bounds(r)
        const x0 = Math.ceil(b.x0 * s - EPS)
        const x1 = Math.floor(b.x1 * s + EPS)
        const y0 = Math.ceil(b.y0 * s - EPS)
        const y1 = Math.floor(b.y1 * s + EPS)
        if (x1 - x0 <= 0 || y1 - y0 <= 0) return null
        return {x: x0, y: y0, width: x1 - x0, height: y1 - y0}
    }).filter(Boolean)
    for (const band of unionBands(rs)) {
        for (let x = 0; x < band.intervals.length; x++) {
            const interval = band.intervals[x]
            out.push({
                x: Math.round(interval[0]),
                y: Math.round(band.y0),
                width: Math.max(1, Math.round(interval[1]) - Math.round(interval[0])),
                height: Math.max(1, Math.round(band.y1) - Math.round(band.y0))
            })
        }
    }
    for (const shoulder of shoulders || []) {
        const box = shoulder.box
        const physical = {
            box: {x: box.x * s, y: box.y * s, width: box.width * s, height: box.height * s},
            center: {x: shoulder.center.x * s, y: shoulder.center.y * s},
            corner: {x: shoulder.corner.x * s, y: shoulder.corner.y * s},
            radius: shoulder.radius * s
        }
        const topQuadrant = shoulder.quadrant === "top-left" || shoulder.quadrant === "top-right"
        const h = physical.box.height
        for (let i = 0; i < count; i++) {
            const yTop = physical.box.y + h * i / count
            const yBottom = physical.box.y + h * (i + 1) / count
            // Far edge from the seam is the tightest point of the curve.
            const sampleY = topQuadrant ? yTop : yBottom
            const interval = lensIntervalAt(physical, sampleY)
            if (!interval) continue
            const x0 = Math.max(Math.ceil(physical.box.x - EPS), Math.ceil(interval[0] - EPS))
            const x1 = Math.min(Math.floor(physical.box.x + physical.box.width + EPS), Math.floor(interval[1] + EPS))
            const py0 = Math.ceil(yTop - EPS)
            const py1 = Math.floor(yBottom + EPS)
            if (x1 - x0 > 0 && py1 - py0 > 0) {
                out.push({x: x0, y: py0, width: x1 - x0, height: py1 - py0})
            }
        }
    }
    return out
}

function inputBands(rects, shoulders, scale, curveBands) {
    const s = scale > 0 ? scale : 1
    const physical = physicalBands(rects, shoulders, s, curveBands || 6)
    const logical = []
    for (const band of physical) {
        const x0 = Math.ceil(band.x / s - EPS)
        const x1 = Math.floor((band.x + band.width) / s + EPS)
        const y0 = Math.ceil(band.y / s - EPS)
        const y1 = Math.floor((band.y + band.height) / s + EPS)
        if (x1 - x0 > 0 && y1 - y0 > 0)
            logical.push({x: x0, y: y0, width: x1 - x0, height: y1 - y0})
    }
    return logical
}

function measureContact(barIslands, panelRect, barEdge, panelEdge) {
    let w = 0
    const panel = bounds(panelRect)
    for (const island of barIslands || []) {
        const b = bounds(island)
        w = Math.max(w, overlapWidth(b.x0, b.x1, panel.x0, panel.x1))
    }
    const g = panelEdge - barEdge
    return {g: g, w: w}
}

function stepContact(previous, g, w, sameScreen) {
    if (sameScreen === false) return false
    if (w < CONTACT_MIN_W - EPS) return false
    if (previous) return g <= CONTACT_EXIT_G + EPS
    return g <= CONTACT_ENTER_G + EPS
}

function motionOffset(progress, anchor) {
    const p = clamp(progress === undefined ? 1 : progress, 0, 1)
    const reveal = anchor === "bottom" ? REVEAL_BOTTOM : REVEAL_TOP
    return (1 - p) * reveal
}

function motionSpec(opening, progress, reducedMotion) {
    const from = clamp(progress === undefined ? (opening ? 0 : 1) : progress, 0, 1)
    const to = opening ? 1 : 0
    if (reducedMotion) return {from: to, to: to, duration: 0}
    return {from: from, to: to, duration: opening ? OPEN_MS : CLOSE_MS}
}

function splitHistory(width) {
    const total = Math.max(0, width)
    return {list: total * 0.55, detail: total * 0.45}
}

function snapSeam(barEdge, panelEdge, scale) {
    const s = scale > 0 ? scale : 1
    const seam = snap(panelEdge, s)
    return {barEdge: seam, panelEdge: seam, aligned: Math.abs(seam * s - Math.round(seam * s)) <= EPS}
}

// The rim belongs to the visual contour only. Each exposed interval gets
// two inward curves, including the gaps between adjacent bar islands.
function screenFrame(screen, islands, views) {
    const s = screen.scale || 1
    const w = screen.width, h = screen.height
    const t = 0
    const corners = []
    if (w <= 0 || h <= 0) return {thickness: 0, corners}
    function edge(vertical, far) {
        const length = vertical ? h : w
        const depth = vertical ? w : h
        const line = far ? depth - t : t
        const cover = []
        function project(rect, material) {
            const a = vertical ? rect.x : rect.y
            const b = a + (vertical ? rect.width : rect.height)
            if (far ? (b < line - EPS || a >= line - EPS) : (a > EPS || b <= EPS)) return
            const start = vertical ? rect.y : rect.x
            cover.push([start, start + (vertical ? rect.height : rect.width), material])
        }
        for (const island of islands) project(island, "ink")
        for (const view of views) project(view.rect, "panel")
        for (const [lo, hi] of subtractInterval([t, length-t], mergeIntervals(cover))) {
            const radius = Math.floor(Math.min(FILLET_MAX, (hi-lo)/2, (depth-2*t)/2)*s)/s
            if (radius < 1) continue
            for (const end of [false,true]) {
                const u = end ? hi : lo
                // Only a real contact can generate a fillet. Screen corners stay clear.
                if (u <= EPS || u >= length-EPS) continue
                const x = vertical ? line : u, y = vertical ? u : line
                const owner = cover.find(span => Math.abs(span[end ? 0 : 1] - u) <= EPS)
                if (!owner) continue
                corners.push({material: owner[2], x:snap(x,s), y:snap(y,s), radius,
                    right:vertical ? far : end, bottom:vertical ? end : far})
            }
        }
    }
    edge(false,false)
    edge(false,true)
    edge(true,false)
    edge(true,true)
    return {thickness:t, corners}
}
