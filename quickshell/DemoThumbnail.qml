import QtQuick
import "."

// Only loaded by Preview. No desktop images are read or persisted.
Canvas {
    readonly property string app: parent.entry.app
    onPaint: {
        const g = getContext("2d")
        function block(x, y, w, h, color) {
            g.fillStyle = color
            g.fillRect(x, y, w, h)
        }
        const w = width, h = height
        const palette = ["#7eabff", "#daccae", "#e08771", "#a2bfaa"]
        block(0, 0, w, h, "#15191f")
        block(0, 0, w, 6, "#333943")
        block(4, 2, w * .25, 2, "#758192")
        if (app === "Firefox") {
            block(0, 6, w, h - 6, "#e6decf")
            block(0, 6, w, 6, "#c3bdaf")
            block(w * .2, 7, w * .6, 3, "#fffcf1")
            block(w * .12, 18, w * .76, h * .31, "#2a4d85")
            block(w * .16, 25, w * .3, 3, "#f0e6d3")
            for (let i=0;i<3;i++) {
                block(w * (.12 + i * .26), h * .62, w * .235, 13, ["#a44d41","#464745","#6e837f"][i])
                block(w * (.12 + i * .26), h * .62 + 16, w * .18, 2, "#757162")
            }
        } else if (app === "Música" || app === "Visor") {
            const r = Math.min(w * .32, h * .58)
            block(8, 13, r, r, "#b55c44")
            g.fillStyle = "#eaddbc"
            g.beginPath()
            g.arc(8 + r / 2, 13 + r / 2, r * .31, 0, 2 * Math.PI)
            g.fill()
            for (let i=0;i<6;i++) block(r + 14, 15 + i * 7, w - r - 24, 2, i ? "#474f5b" : "#eaddbc")
            block(8, h - 11, w - 16, 2, "#687486")
            block(8, h - 11, w * .36, 2, "#86adf5")
        } else if (app === "Thunar" || app === "Steam") {
            block(0, 6, w * .24, h, "#292f37")
            for (let i=0;i<8;i++) block(3, 12 + 6*i, w * .16, 2, "#718098")
            for (let i=0;i<9;i++) {
                const x = w * (.29 + i % 3 * .23), y = 12 + Math.floor(i / 3) * h * .27
                block(x,y,w * .18,h * .17,app === "Steam" ? ["#395e88","#9f5b40","#506b66","#82534b"][i%4] : "#6889b9")
                block(x,y+h*.17+2,w*.13,1,"#b1b8c1")
            }
        } else if (app === "btop") {
            for (let i=0;i<74;i++) {
                const v = 6 + 18 * Math.pow(Math.sin(i * .23), 4)
                block(i*w/74, 40-v, w/74, v, palette[i%3])
            }
            for (let i=0;i<7;i++) block(6,47+i*4,(i*37)%(w*.6)+24,2,"#657789")
        } else {
            const indent = app === "Zed" ? w * .25 : 0
            if (indent) block(0,6,indent,h,"#212832")
            for (let i=0;i<12;i++) {
                const x = 4 + indent + (i % 5) * 2
                block(x, 12 + i*5, w*.1, 2, palette[i%4])
                block(x+w*.1+3,12+i*5, w*(.1+(i*7%10)/32), 2, "#8894a1")
            }
        }
    }
}
