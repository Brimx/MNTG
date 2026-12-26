import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import "."

Item {
    id: root
    visible: false

    property bool active: false

    // Preferencia manual persistente por nombre de bus; si desaparece,
    // vuelve a elegir el reproductor que está sonando o el primero.
    PersistentProperties {
        id: props
        property string preferredDbusName: ""
        property string preferredIdentity: ""
        reloadableId: "mntg-players"
    }

    // Los metadatos del plugin MPRIS omiten las propiedades de ObjectModel.
    readonly property var playerModel: Mpris.players
    readonly property var players: root.playerModel.values
    readonly property MprisPlayer selected: {
        const list = root.players;
        if (props.preferredDbusName) {
            const preferred = list.find(entry => (entry as MprisPlayer).dbusName === props.preferredDbusName);
            if (preferred)
                return preferred as MprisPlayer;
        }
        if (props.preferredIdentity) {
            const preferred = list.find(entry => (entry as MprisPlayer).identity === props.preferredIdentity);
            if (preferred)
                return preferred as MprisPlayer;
        }
        for (const entry of list) {
            const candidate = entry as MprisPlayer;
            if (candidate.isPlaying)
                return candidate;
        }
        return list.length ? list[0] as MprisPlayer : null;
    }
    readonly property bool available: root.selected !== null
    readonly property bool playing: root.available && root.selected.isPlaying
    readonly property string player: root.available ? root.selected.identity : ""
    readonly property string dbusName: root.available ? root.selected.dbusName : ""
    readonly property string title: root.available ? root.selected.trackTitle : ""
    readonly property string artist: root.available ? root.selected.trackArtist : ""
    readonly property string album: root.available ? root.selected.trackAlbum : ""
    // Con el binario nativo, Letras busca también en línea.
    readonly property Component lyricsService: Quickshell.env("MNTG_DAEMON") ? lyricsProcess : null
    Component { id: lyricsProcess; LyricsProcess {} }
    readonly property string cover: {
        const url = root.available ? root.selected.trackArtUrl : ""
        return /^(file:\/\/\/[^/\\]|https?:\/\/)/i.test(url) ? url : ""
    }
    readonly property real position: root.available && root.selected.positionSupported
                                    ? Math.max(0, root.selected.position) : 0
    readonly property real duration: root.available && root.selected.lengthSupported
                                    ? Math.max(0, root.selected.length) : 0
    readonly property string trackUrl: available ? String(selected.metadata?.["xesam:url"] ?? "") : ""
    readonly property bool canSeek: available && selected.canSeek && selected.positionSupported && duration > 0
    function jump(seconds: real): void {
        if (canSeek && Number.isFinite(seconds)) selected.position = Math.max(0, Math.min(duration, seconds))
    }
    readonly property bool canNext: root.available && root.selected.canGoNext
    readonly property bool canPrevious: root.available && root.selected.canGoPrevious
    readonly property bool canToggle: root.available && root.selected.canTogglePlaying

    readonly property bool canShuffle: available && selected.canControl && selected.shuffleSupported
    readonly property bool canRepeat: available && selected.canControl && selected.loopSupported
    readonly property bool shuffled: canShuffle && selected.shuffle
    readonly property string loopMode: !canRepeat ? "off" : selected.loopState === MprisLoopState.Track
                                       ? "track" : selected.loopState === MprisLoopState.Playlist ? "list" : "off"

    function selectPlayer(dbusName: string): bool {
        const found = root.players.find(entry => (entry as MprisPlayer).dbusName === dbusName);
        if (!found)
            return false;
        const candidate = found as MprisPlayer;
        props.preferredDbusName = candidate.dbusName;
        props.preferredIdentity = candidate.identity;
        return true;
    }

    function selectNext(): bool {
        if (root.players.length < 2)
            return false;
        const current = root.available ? root.players.findIndex(entry => (entry as MprisPlayer).dbusName === root.dbusName) : -1;
        const next = (current + 1) % root.players.length;
        return root.selectPlayer((root.players[next] as MprisPlayer).dbusName);
    }

    function clearPreference(): void {
        props.preferredDbusName = "";
        props.preferredIdentity = "";
    }

    function toggleShuffle(): void {
        if (canShuffle) selected.shuffle = !selected.shuffle
    }
    function cycleRepeat(): void {
        if (canRepeat) selected.loopState = loopMode === "off" ? MprisLoopState.Playlist
                                         : loopMode === "list" ? MprisLoopState.Track : MprisLoopState.None
    }

    function next(): void {
        if (root.canNext)
            root.selected.next()
    }

    function previous(): void {
        if (root.canPrevious)
            root.selected.previous()
    }

    function toggle(): void {
        if (root.canToggle)
            root.selected.togglePlaying()
    }

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.active && root.playing && root.selected.positionSupported
        onTriggered: root.selected.positionChanged()
    }
}
