pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

Column {
    id: mixer
    objectName: "mixer"
    required property var sound
    spacing: 6
    component Route: ComboBox {
        id: route
        required property string target
        required property string purpose
        required property var choices
        signal choose(string name)
        height: 32
        enabled: count > 0 && !mixer.sound.writing
        model: choices
        textRole: "description"
        Accessible.name: purpose
        currentIndex: choices.findIndex(item => item.name === target)
        onActivated: i => choose(choices[i].name)
        background: Rectangle { color: Ink.tile; border.color: route.visualFocus ? Ink.accent : Ink.line }
        contentItem: LabelText {
            leftPadding: 8; rightPadding: 24; font.pixelSize: 13
            text: route.currentIndex < 0 ? qsTr("Sin destino") : mixer.sound.title(route.choices[route.currentIndex]) || route.target
        }
        readonly property string detail: choices[currentIndex]?.description ?? ""
        Accessible.description: detail
        ToolTip.visible: hovered && !popup.visible && !!detail
        ToolTip.delay: 650
        ToolTip.text: detail
        indicator: LabelText { x: route.width-18; height: route.height; text: "⌄"; color: Ink.accent }
        delegate: ItemDelegate {
            id: option
            required property var modelData
            required property int index
            width: route.width; height: 36
            background: Rectangle { color: option.hovered || option.index === route.highlightedIndex ? Ink.tile : Ink.ink }
            contentItem: LabelText { text: mixer.sound.title(option.modelData); font.pixelSize: 13 }
            Accessible.description: option.modelData.description ?? ""
            ToolTip.visible: hovered && !!option.modelData.description
            ToolTip.delay: 650
            ToolTip.text: option.modelData.description ?? ""
        }
        popup: Popup {
            y: route.height; width: route.width; padding: 1
            implicitHeight: Math.min(154, choicesList.contentHeight + 2)
            background: Rectangle { color: Ink.ink; border.color: Ink.line }
            contentItem: ListView {
                id: choicesList; clip: true; model: route.popup.visible ? route.delegateModel : null
                currentIndex: route.highlightedIndex
            }
        }
    }
    component Volume: Row {
        id: volume
        required property var device
        required property string kind
        readonly property var params: kind === "stream" ? {index:device.index,serial:device.serial || undefined} : {target:device?.name}
        enabled: !!device && !mixer.sound.writing
        spacing: 6
        Tap {
            compact: true; selected: !!volume.device?.mute
            objectName: "mute-" + volume.kind + "-" + (volume.device?.index ?? "")
            symbol: volume.kind === "source" ? (selected ? "\ue328" : "\ue326") : (selected ? "\ue45a" : "\ue44a")
            hint: qsTr("Silencio · ") + (volume.device?.app || mixer.sound.title(volume.device))
            onClicked: mixer.sound.send(volume.kind+"Mute", Object.assign({},volume.params,{value:!volume.device.mute}))
        }
        AudioSlider {
            width: volume.width - 100; height: 32
            level: volume.device?.volume ?? 0; enabled: volume.device?.volume != null
            Accessible.name: qsTr("Volumen · ") + (volume.device?.app || mixer.sound.title(volume.device))
            onCommit: amount => mixer.sound.send(volume.kind+"Volume",Object.assign({},volume.params,{value:Math.round(amount)}))
        }
        LabelText {
            width: 50; height: 32; horizontalAlignment: Text.AlignRight; font.family: Ink.mono.name; font.pixelSize: 12
            text: volume.device?.volume == null ? "—" : Math.round(volume.device.volume)+"%"
        }
    }
    Row {
        spacing: 6
        Route {
            objectName: "outputRoute"; width: mixer.width-108; purpose: qsTr("Salida"); choices: mixer.sound.sinks
            target: mixer.sound.sink?.name ?? ""
            onChoose: name => mixer.sound.send("defaultSink", {target:name})
        }
        Toggle {
            objectName: "mono"; width: 102; height: 32
            text: qsTr("Mono")
            accessibleName: qsTr("Mono: mezclar ambos canales en %1").arg(mixer.sound.title(mixer.sound.sink))
            active: !!mixer.sound.effects.mono
            enabled: !!mixer.sound.effects.available && !mixer.sound.writing
            onClicked: mixer.sound.send("effects", {mono:!active,bands:mixer.sound.effects.bands})
        }
    }
    Row {
        visible: !!mixer.sound.effects.reason
        spacing: 6
        LabelText {
            objectName: "effectsReason"
            width: mixer.width - (usePhysical.visible ? usePhysical.width + 6 : 0); height: 32
            text: mixer.sound.effects.reason ?? ""; color: Ink.muted; font.pixelSize: 12
            wrapMode: Text.WordWrap; maximumLineCount: 2
        }
        Tap {
            id: usePhysical
            objectName: "usePhysical"; compact: true; outlined: true
            visible: !!mixer.sound.physical
            text: qsTr("Usar %1").arg(mixer.sound.title(mixer.sound.physical))
            enabled: !mixer.sound.writing
            onClicked: mixer.sound.send("defaultSink", {target:mixer.sound.physical.name})
        }
    }
    Volume { width: parent.width; device: mixer.sound.sink; kind: "sink" }
    PeakBar { sound: mixer.sound; width: parent.width; height: 8; monitoring: !!mixer.sound.sink }
    Row {
        spacing: 6
        LabelText { width: 70; height: 30; text: qsTr("Balance"); color: Ink.muted }
        LabelText { height: 30; text: "I" }
        AudioSlider {
            objectName: "balance"
            width: mixer.width-120; from: -100; to: 100
            level: Math.round((mixer.sound.sink?.balance ?? 0)*100)
            enabled: !!mixer.sound.sink && (mixer.sound.sink.channels?.length ?? 0) === 2
                && mixer.sound.sink.channels.includes("front-left")
                && mixer.sound.sink.channels.includes("front-right")
                && !mixer.sound.writing
            Accessible.name: qsTr("Balance de salida")
            onCommit: amount => mixer.sound.send("balance",{target:mixer.sound.sink.name,value:amount/100})
        }
        LabelText { height: 30; text: "D" }
    }
    Rectangle { width: parent.width; height: 1; color: Ink.line }
    ListView {
        id: apps
        width: parent.width; height: Math.max(38,Math.min(154,contentHeight))
        clip: true; spacing: 6; model: mixer.sound.streams
        ScrollBar.vertical: ScrollBar {}
        LabelText { anchors.centerIn: parent; visible: !apps.count; color: Ink.muted; text: mixer.sound.busy ? qsTr("Consultando…") : qsTr("Sin aplicaciones reproduciendo") }
        delegate: Column {
            id: stream
            required property var modelData
            width: apps.width - 5; height: 74
            Row {
                width: parent.width; spacing: 6
                LabelText { width: parent.width * .43; height: 32; text: stream.modelData.app; font.family: Ink.bold.name }
                Route {
                    objectName: "route-" + stream.modelData.index; width: parent.width * .57 - 6; choices: mixer.sound.sinks
                    target: stream.modelData.target_name; purpose: qsTr("Destino de ") + stream.modelData.app
                    onChoose: name => mixer.sound.send("move",{index:stream.modelData.index,serial:stream.modelData.serial || undefined,target:name})
                }
            }
            Volume { width: parent.width; device: stream.modelData; kind: "stream" }
            PeakBar { width: parent.width; height: 8; sound: mixer.sound; stream: stream.modelData; monitoring: stream.y + stream.height > apps.contentY && stream.y < apps.contentY + apps.height }
        }
    }
    Rectangle { width: parent.width; height: 1; color: Ink.line }
    Route {
        width: parent.width; purpose: qsTr("Entrada"); choices: mixer.sound.sources
        target: mixer.sound.source?.name ?? ""
        onChoose: name => mixer.sound.send("defaultSource", {target:name})
    }
    Volume { width: parent.width; device: mixer.sound.source; kind: "source" }
    LabelText {
        width: parent.width; visible: !!text; font.pixelSize: 12; color: Ink.alert
        text: mixer.sound.error || (mixer.sound.effects.partial ? qsTr("Hay flujos sin procesar en esta salida.") : "")
        ToolTip.visible: hint.hovered
        ToolTip.text: text
        HoverHandler { id: hint }
    }
}
