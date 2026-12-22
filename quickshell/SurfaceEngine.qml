import QtQuick
import "SurfaceLayout.js" as Layout
import "SurfaceMath.js" as Math

QtObject {
    id: root
    property real screenWidth: 1024
    property real screenHeight: 600
    property real screenScale: 1
    property bool barVisible: true
    property real barHeight: 32
    property real barReserve: 32
    property var barIslands: []
    property var sensors: []
    property var bottomBar: ({visible: false})
    property var views: []
    property var joinedMap: ({})
    property var progressMap: ({})
    property bool reducedMotion: false
    property bool autoSolve: true
    property var result: ({})
    property int revision: 0

    onScreenWidthChanged: if (autoSolve) solve()
    onScreenHeightChanged: if (autoSolve) solve()
    onScreenScaleChanged: if (autoSolve) solve()
    onBarVisibleChanged: if (autoSolve) solve()
    onBarHeightChanged: if (autoSolve) solve()
    onBarReserveChanged: if (autoSolve) solve()
    onBarIslandsChanged: if (autoSolve) solve()
    onSensorsChanged: if (autoSolve) solve()
    onBottomBarChanged: if (autoSolve) solve()
    onViewsChanged: if (autoSolve) solve()
    onProgressMapChanged: if (autoSolve) solve()
    Component.onCompleted: solve()

    function cloneMap(map) {
        const out = {}
        if (map) for (const key in map) out[key] = map[key]
        return out
    }

    function setView(spec) {
        const next = views.filter(item => item.id !== spec.id)
        next.push(spec)
        views = next
        if (autoSolve) solve()
    }

    function updateView(id, patch) {
        let found = false
        const next = views.map(item => {
            if (item.id !== id) return item
            found = true
            const merged = cloneMap(item)
            for (const key in patch) merged[key] = patch[key]
            return merged
        })
        if (!found) return
        views = next
        if (autoSolve) solve()
    }

    function removeView(id) {
        const next = views.filter(item => item.id !== id)
        if (next.length === views.length) return
        views = next
        const joined = cloneMap(joinedMap)
        delete joined[id]
        joinedMap = joined
        const progress = cloneMap(progressMap)
        delete progress[id]
        progressMap = progress
        if (autoSolve) solve()
    }

    function clearViews() {
        views = []
        joinedMap = ({})
        progressMap = ({})
        if (autoSolve) solve()
    }

    function setProgress(id, value) {
        const next = cloneMap(progressMap)
        next[id] = value
        progressMap = next
        if (autoSolve) solve()
    }

    function setJoined(id, value) {
        const next = cloneMap(joinedMap)
        next[id] = !!value
        joinedMap = next
        if (autoSolve) solve()
    }

    function solve() {
        const res = Layout.resolve({
            screen: {width: screenWidth, height: screenHeight, scale: screenScale},
            bar: {visible: barVisible, height: barHeight, reserve: barReserve, islands: barIslands},
            sensors: sensors,
            bottomBar: bottomBar,
            views: views,
            joined: joinedMap,
            progress: progressMap
        })
        result = res
        const nextJoined = {}
        for (const view of res.views) nextJoined[view.id] = !!view.joined
        joinedMap = nextJoined
        revision++
        return res
    }

    function view(id) {
        if (!result || !result.views) return null
        return result.views.find(item => item.id === id) || null
    }

    function inputBands() {
        return result && result.regionBands ? result.regionBands : []
    }

    function focusTarget() {
        if (!result || !result.views) return null
        const search = result.views.find(item => item.focus === "search")
        if (search) return search.focus
        const view = result.views.find(item => item.focus)
        return view ? view.focus : null
    }

    function focusView() {
        if (!result || !result.views) return null
        return result.views.find(item => item.focus === "search")
            || result.views.find(item => item.focus) || null
    }
}
