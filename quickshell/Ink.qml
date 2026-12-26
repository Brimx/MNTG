pragma Singleton
import QtQuick
QtObject {
    property bool clipboardPreview: true
    property bool emojiPreview: false
    property bool reduceMotion: false
    property string lyricsProvider: "auto"
    readonly property int motion: reduceMotion || Qt.application.arguments.includes("--reduced-motion") ? 0 : 150
    property var committed: ({})
    property var wallpaperPreview: null
    readonly property var applied: wallpaperPreview ?? committed
    readonly property var tokens: applied.tokens ?? ({})
    readonly property string wallpaper: applied.url ?? ""
    function rgba(token, fallback) {
        const hex = token?.slice(5,-1) ?? ""
        return hex.length === 8 ? "#" + hex.slice(6) + hex.slice(0,6) : fallback
    }
    readonly property color activeBorder: rgba(tokens.active_border, accent)
    readonly property color inactiveBorder: rgba(tokens.inactive_border, line)
    readonly property color groupActive: rgba(tokens.groupbar_active, stock)
    readonly property color groupInactive: rgba(tokens.groupbar_inactive, tile)
    readonly property color shadow: rgba(tokens.shadow, blue)
    readonly property color selection: tokens.selection ? "#" + tokens.selection : stamp
    readonly property color focusColor: tokens.focus ? "#" + tokens.focus : blue
    readonly property color ink: "#0b0c0e"
    readonly property color stock: "#e9e2d0"
    readonly property color tile: "#202226"
    readonly property color stamp: "#b33625"
    readonly property color panel: tokens.surface ? "#" + tokens.surface : "#121316"
    // Joined panels and inverse arcs share a uniform wash, including at the seam.
    property real glassOpacity: 0.78
    readonly property color joinedPanel: Qt.tint(panel, Qt.rgba(0.85, 0.90, 1, 0.065))
    readonly property color glassPanel: Qt.rgba(joinedPanel.r, joinedPanel.g, joinedPanel.b, Math.max(0.4, Math.min(1, glassOpacity)))
    readonly property color paper: "#f2ede4"
    readonly property color muted: tokens.surface ? "#" + applied.theme.onSurfaceVariant : "#aab1c0"
    readonly property color line: "#343840"
    readonly property color lineControl: "#5a6478"
    readonly property color accent: tokens.focus ? "#" + tokens.focus : "#77a5ff"
    readonly property color blue: "#3268d7"
    readonly property color alert: "#ff766b"
    readonly property color hover: "#1e2026"
    readonly property color rowDivider: "#252530"
    readonly property color accentHalo: Qt.rgba(accent.r, accent.g, accent.b, 0.24)
    readonly property color shadowInk: Qt.rgba(ink.r, ink.g, ink.b, 0.72)
    readonly property color shadowInk2: Qt.rgba(ink.r, ink.g, ink.b, 0.38)
    readonly property color paperCanto: "#c9c0ad"
    readonly property int radiusSharp: 3
    readonly property int radiusSmall: 6
    readonly property int radiusPill: 999
    readonly property int paperLift: 3
    readonly property int paperLiftSmall: 2
    readonly property int paperCantoWidth: 2
    readonly property int focusRingWidth: 2
    readonly property int focusRingOffset: 2
    readonly property int selectionBarWidth: 2
    readonly property real rowDividerWidth: 1.5
    readonly property int motionPress: 90
    readonly property int motionHover: 120
    readonly property int motionExit: 167
    readonly property int motionEnter: 200
    readonly property int motionPanel: 300
    property string textureIntensity: "normal"
    readonly property real textureOpacity: textureIntensity === "subtle" ? 0.18
        : textureIntensity === "vivid" ? 0.52 : 0.34
    // Fuentes incluidas en assets/fonts (Stack Sans e IBM Plex con OFL;
    // Phosphor con MIT). shell.qml fija fontRoot con Quickshell.shellPath;
    // las pruebas offscreen usan la ruta resuelta relativa al repo.
    property string fontRoot: Qt.resolvedUrl("../assets/fonts/")
    function fontSource(file) {
        // Bajo `qs` la ruta relativa no existe hasta que shell.qml fija fontRoot.
        return String(fontRoot).startsWith("qrc:/qs-blackhole") ? "" : fontRoot + file
    }
    readonly property FontLoader _regular: FontLoader { source: Ink.fontSource("StackSansText-Regular.ttf") }
    readonly property FontLoader _bold: FontLoader { source: Ink.fontSource("StackSansHeadline-Bold.ttf") }
    readonly property FontLoader _notch: FontLoader { source: Ink.fontSource("StackSansNotch-Medium.ttf") }
    readonly property FontLoader _monoFallback: FontLoader { source: Ink.fontSource("IBMPlexMono-Regular.ttf") }
    readonly property FontLoader _icons: FontLoader { source: Ink.fontSource("Phosphor.ttf") }
    readonly property QtObject regular: QtObject {
        readonly property string name: Ink._regular.status === FontLoader.Ready && Ink._regular.name
            ? Ink._regular.name : (Qt.fontFamilies().includes("Noto Sans") ? "Noto Sans" : "sans-serif")
    }
    readonly property QtObject bold: QtObject {
        readonly property string name: Ink._bold.status === FontLoader.Ready && Ink._bold.name
            ? Ink._bold.name : (Qt.fontFamilies().includes("Noto Sans") ? "Noto Sans" : "sans-serif")
    }
    readonly property QtObject notch: QtObject {
        readonly property string name: Ink._notch.status === FontLoader.Ready && Ink._notch.name
            ? Ink._notch.name : (Qt.fontFamilies().includes("Noto Sans") ? "Noto Sans" : "sans-serif")
    }
    readonly property QtObject mono: QtObject {
        readonly property string name: Qt.fontFamilies().includes("JetBrainsMono Nerd Font Mono")
            ? "JetBrainsMono Nerd Font Mono"
            : (Ink._monoFallback.status === FontLoader.Ready && Ink._monoFallback.name
                ? Ink._monoFallback.name : "monospace")
    }
    readonly property QtObject icons: QtObject {
        readonly property string name: Ink._icons.status === FontLoader.Ready && Ink._icons.name
            ? Ink._icons.name : "monospace"
    }
}
