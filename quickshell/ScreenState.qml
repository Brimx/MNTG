import QtQuick
import "SurfaceViews.js" as SurfaceViews

QtObject {
    id: root
    property bool bar: true
    property bool barAutoHide: false
    property int barThreshold: 6
    property bool barUnified: false
    property bool barHovered: false
    property bool osdHovered: false
    readonly property var barPanels: ["control", "clock", "alerts"]
    readonly property bool hasBarPanel: activePages.some(name => barPanels.includes(name))
    readonly property bool barEffective: bar && (!barAutoHide || barHovered || hasBarPanel)
    property bool osd: false
    property bool locked: false
    property bool fullscreen: false
    readonly property bool blocked: locked || (fullscreen && !gamebar)
    property string page: ""
    property string companion: ""
    property bool clipboardDeleteMode: false
    readonly property var activePages: SurfaceViews.activePages(page, companion)
    readonly property string mainPage: SurfaceViews.mainPage(page, companion)
    readonly property string bottomPage: SurfaceViews.bottomPage(page, companion)
    readonly property string focusPage: SurfaceViews.focusPage(page, companion)
    readonly property bool session: page === "session" || companion === "session"
    readonly property bool launcher: page === "launcher" || companion === "launcher"
    readonly property bool clipboard: page === "clipboard" || companion === "clipboard"
    readonly property bool emoji: page === "emoji" || companion === "emoji"
    readonly property bool dashboard: page === "dashboard" || companion === "dashboard"
    readonly property bool utilities: page === "utilities" || companion === "utilities"
    readonly property bool sidebar: page === "sidebar" || companion === "sidebar"
    readonly property bool overview: page === "overview" || companion === "overview"
    readonly property bool gamebar: page === "gamebar" || companion === "gamebar"
    readonly property var panels: ["control", "clock", "alerts", "toast", "overview", "clipboard", "emoji", "appearance", "gamebar", "launcher"]
    readonly property var drawerNames: ["bar", "osd", "session",
        "dashboard", "utilities", "sidebar", ...panels]
    readonly property bool hasPanel: activePages.some(name => panels.includes(name))
    readonly property bool interactive: hasPanel && !blocked
        && activePages.some(name => name !== "toast")

    onBlockedChanged: if (blocked) closeAll()
    onPageChanged: {
        if (!root.isOpen("clipboard")) clipboardDeleteMode = false
        if ((locked || (fullscreen && page !== "gamebar")) && (page || companion)) closeAll()
    }
    onCompanionChanged: if (!root.isOpen("clipboard")) clipboardDeleteMode = false

    function toggle(name: string): bool {
        if (!drawerNames.includes(name) || locked || (fullscreen && name !== "gamebar" && name !== "osd"))
            return false
        if (name === "bar") bar = !bar
        else if (name === "osd") osd = !osd
        else applyPair(SurfaceViews.togglePair(page, companion, name))
        return true
    }

    function applyPair(next) {
        const tp = next.page || ""
        const tc = next.companion || ""
        if (tp === page && tc === companion) return
        const curBottom = SurfaceViews.bottomPage(page, companion)
        const targetBottom = SurfaceViews.bottomPage(tp, tc)
        if (curBottom && curBottom === targetBottom) {
            if (SurfaceViews.isBottom(page) && tc === curBottom) {
                companion = tc
                page = tp
            } else if (SurfaceViews.isBottom(companion) && tp === curBottom) {
                page = tp
                companion = tc
            } else if (SurfaceViews.isBottom(companion) && SurfaceViews.isBottom(tc) && tp !== page) {
                page = tp
                companion = tc
            } else {
                companion = tc
                page = tp
            }
        } else {
            companion = tc
            page = tp
        }
    }

    function isOpen(name: string): bool {
        if (name === "bar") return bar
        if (name === "osd") return osd
        return !!name && (page === name || companion === name)
    }

    function list(): string {
        const out = []
        for (const name of drawerNames) {
            if (!out.includes(name) && root.isOpen(name)) out.push(name)
        }
        return out.join("\n")
    }

    function closePage(name: string): void {
        if (!name) return
        applyPair(SurfaceViews.closePair(page, companion, name))
    }

    function closeAll(): void {
        osd = false
        page = ""
        companion = ""
        clipboardDeleteMode = false
    }
}
