import QtQuick
import "."

Rectangle {
    id: art
    required property var entry
    property bool large: false
    color: Ink.ink
    clip: true
    Image {
        id: artImage
        anchors.fill: parent
        asynchronous: true
        mipmap: false
        retainWhileLoading: art.large
        sourceSize: art.large ? Qt.size(960,520) : Qt.size(320,180)
        fillMode: Image.PreserveAspectCrop
        autoTransform: true
        source: (art.large ? art.entry?.url : art.entry?.thumbnail) ?? ""
    }
    // Solo la simulación sin archivos aporta un tono en vez de una URI.
    Loader {
        anchors.fill: parent
        active: !!art.entry?.tone && !art.entry?.url && !art.entry?.thumbnail
        sourceComponent: Canvas {
            anchors.fill: parent
            readonly property string tone: art.entry?.tone ?? ""
            onToneChanged: requestPaint()
            onPaint: {
                if (!tone) return
                const g = getContext("2d"), w = width, h = height
                const tint = "#" + tone
                const sky = g.createLinearGradient(0,0,0,h)
                sky.addColorStop(0, Qt.darker(tint, 1.55))
                sky.addColorStop(.64, "#f3d9b8")
                g.fillStyle = sky
                g.fillRect(0,0,w,h)
                const seed = parseInt(tone.slice(0,2),16) / 42
                g.fillStyle = "#fff0cb"
                g.beginPath()
                g.arc(w * (.5 + .26 * Math.sin(seed)),h*.33,h*.14,0,Math.PI*2)
                g.fill()
                for (let j=0;j<6;j++) {
                    g.fillStyle = Qt.darker(tint, 1.25 + j*.52)
                    g.beginPath()
                    g.moveTo(0,h)
                    for (let i=0;i<=160;i++) {
                        const x=i/160
                        g.lineTo(w*x,h*(.45 + j*.086 + .1*Math.sin(x*6+seed+j*.72) + .04*Math.cos(14*x+j)))
                    }
                    g.lineTo(w,h)
                    g.fill()
                }
            }
        }
    }
}
