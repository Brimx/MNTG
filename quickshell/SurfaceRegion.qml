import QtQuick
import Quickshell

// Quickshell Region derived from interior bands of the rounded silhouette.
// Coordinates are logical integers derived conservatively from physical rows.
Region {
    id: root
    property var bands: []
    readonly property int capacity: 48
    readonly property int overflow: Math.max(0, (bands ? bands.length : 0) - capacity)

    Region { x: root.bands[0]?.x ?? -1; y: root.bands[0]?.y ?? -1; width: root.bands[0]?.width ?? 1; height: root.bands[0]?.height ?? 1 }
    Region { x: root.bands[1]?.x ?? -1; y: root.bands[1]?.y ?? -1; width: root.bands[1]?.width ?? 1; height: root.bands[1]?.height ?? 1 }
    Region { x: root.bands[2]?.x ?? -1; y: root.bands[2]?.y ?? -1; width: root.bands[2]?.width ?? 1; height: root.bands[2]?.height ?? 1 }
    Region { x: root.bands[3]?.x ?? -1; y: root.bands[3]?.y ?? -1; width: root.bands[3]?.width ?? 1; height: root.bands[3]?.height ?? 1 }
    Region { x: root.bands[4]?.x ?? -1; y: root.bands[4]?.y ?? -1; width: root.bands[4]?.width ?? 1; height: root.bands[4]?.height ?? 1 }
    Region { x: root.bands[5]?.x ?? -1; y: root.bands[5]?.y ?? -1; width: root.bands[5]?.width ?? 1; height: root.bands[5]?.height ?? 1 }
    Region { x: root.bands[6]?.x ?? -1; y: root.bands[6]?.y ?? -1; width: root.bands[6]?.width ?? 1; height: root.bands[6]?.height ?? 1 }
    Region { x: root.bands[7]?.x ?? -1; y: root.bands[7]?.y ?? -1; width: root.bands[7]?.width ?? 1; height: root.bands[7]?.height ?? 1 }
    Region { x: root.bands[8]?.x ?? -1; y: root.bands[8]?.y ?? -1; width: root.bands[8]?.width ?? 1; height: root.bands[8]?.height ?? 1 }
    Region { x: root.bands[9]?.x ?? -1; y: root.bands[9]?.y ?? -1; width: root.bands[9]?.width ?? 1; height: root.bands[9]?.height ?? 1 }
    Region { x: root.bands[10]?.x ?? -1; y: root.bands[10]?.y ?? -1; width: root.bands[10]?.width ?? 1; height: root.bands[10]?.height ?? 1 }
    Region { x: root.bands[11]?.x ?? -1; y: root.bands[11]?.y ?? -1; width: root.bands[11]?.width ?? 1; height: root.bands[11]?.height ?? 1 }
    Region { x: root.bands[12]?.x ?? -1; y: root.bands[12]?.y ?? -1; width: root.bands[12]?.width ?? 1; height: root.bands[12]?.height ?? 1 }
    Region { x: root.bands[13]?.x ?? -1; y: root.bands[13]?.y ?? -1; width: root.bands[13]?.width ?? 1; height: root.bands[13]?.height ?? 1 }
    Region { x: root.bands[14]?.x ?? -1; y: root.bands[14]?.y ?? -1; width: root.bands[14]?.width ?? 1; height: root.bands[14]?.height ?? 1 }
    Region { x: root.bands[15]?.x ?? -1; y: root.bands[15]?.y ?? -1; width: root.bands[15]?.width ?? 1; height: root.bands[15]?.height ?? 1 }
    Region { x: root.bands[16]?.x ?? -1; y: root.bands[16]?.y ?? -1; width: root.bands[16]?.width ?? 1; height: root.bands[16]?.height ?? 1 }
    Region { x: root.bands[17]?.x ?? -1; y: root.bands[17]?.y ?? -1; width: root.bands[17]?.width ?? 1; height: root.bands[17]?.height ?? 1 }
    Region { x: root.bands[18]?.x ?? -1; y: root.bands[18]?.y ?? -1; width: root.bands[18]?.width ?? 1; height: root.bands[18]?.height ?? 1 }
    Region { x: root.bands[19]?.x ?? -1; y: root.bands[19]?.y ?? -1; width: root.bands[19]?.width ?? 1; height: root.bands[19]?.height ?? 1 }
    Region { x: root.bands[20]?.x ?? -1; y: root.bands[20]?.y ?? -1; width: root.bands[20]?.width ?? 1; height: root.bands[20]?.height ?? 1 }
    Region { x: root.bands[21]?.x ?? -1; y: root.bands[21]?.y ?? -1; width: root.bands[21]?.width ?? 1; height: root.bands[21]?.height ?? 1 }
    Region { x: root.bands[22]?.x ?? -1; y: root.bands[22]?.y ?? -1; width: root.bands[22]?.width ?? 1; height: root.bands[22]?.height ?? 1 }
    Region { x: root.bands[23]?.x ?? -1; y: root.bands[23]?.y ?? -1; width: root.bands[23]?.width ?? 1; height: root.bands[23]?.height ?? 1 }
    Region { x: root.bands[24]?.x ?? -1; y: root.bands[24]?.y ?? -1; width: root.bands[24]?.width ?? 1; height: root.bands[24]?.height ?? 1 }
    Region { x: root.bands[25]?.x ?? -1; y: root.bands[25]?.y ?? -1; width: root.bands[25]?.width ?? 1; height: root.bands[25]?.height ?? 1 }
    Region { x: root.bands[26]?.x ?? -1; y: root.bands[26]?.y ?? -1; width: root.bands[26]?.width ?? 1; height: root.bands[26]?.height ?? 1 }
    Region { x: root.bands[27]?.x ?? -1; y: root.bands[27]?.y ?? -1; width: root.bands[27]?.width ?? 1; height: root.bands[27]?.height ?? 1 }
    Region { x: root.bands[28]?.x ?? -1; y: root.bands[28]?.y ?? -1; width: root.bands[28]?.width ?? 1; height: root.bands[28]?.height ?? 1 }
    Region { x: root.bands[29]?.x ?? -1; y: root.bands[29]?.y ?? -1; width: root.bands[29]?.width ?? 1; height: root.bands[29]?.height ?? 1 }
    Region { x: root.bands[30]?.x ?? -1; y: root.bands[30]?.y ?? -1; width: root.bands[30]?.width ?? 1; height: root.bands[30]?.height ?? 1 }
    Region { x: root.bands[31]?.x ?? -1; y: root.bands[31]?.y ?? -1; width: root.bands[31]?.width ?? 1; height: root.bands[31]?.height ?? 1 }
    Region { x: root.bands[32]?.x ?? -1; y: root.bands[32]?.y ?? -1; width: root.bands[32]?.width ?? 1; height: root.bands[32]?.height ?? 1 }
    Region { x: root.bands[33]?.x ?? -1; y: root.bands[33]?.y ?? -1; width: root.bands[33]?.width ?? 1; height: root.bands[33]?.height ?? 1 }
    Region { x: root.bands[34]?.x ?? -1; y: root.bands[34]?.y ?? -1; width: root.bands[34]?.width ?? 1; height: root.bands[34]?.height ?? 1 }
    Region { x: root.bands[35]?.x ?? -1; y: root.bands[35]?.y ?? -1; width: root.bands[35]?.width ?? 1; height: root.bands[35]?.height ?? 1 }
    Region { x: root.bands[36]?.x ?? -1; y: root.bands[36]?.y ?? -1; width: root.bands[36]?.width ?? 1; height: root.bands[36]?.height ?? 1 }
    Region { x: root.bands[37]?.x ?? -1; y: root.bands[37]?.y ?? -1; width: root.bands[37]?.width ?? 1; height: root.bands[37]?.height ?? 1 }
    Region { x: root.bands[38]?.x ?? -1; y: root.bands[38]?.y ?? -1; width: root.bands[38]?.width ?? 1; height: root.bands[38]?.height ?? 1 }
    Region { x: root.bands[39]?.x ?? -1; y: root.bands[39]?.y ?? -1; width: root.bands[39]?.width ?? 1; height: root.bands[39]?.height ?? 1 }
    Region { x: root.bands[40]?.x ?? -1; y: root.bands[40]?.y ?? -1; width: root.bands[40]?.width ?? 1; height: root.bands[40]?.height ?? 1 }
    Region { x: root.bands[41]?.x ?? -1; y: root.bands[41]?.y ?? -1; width: root.bands[41]?.width ?? 1; height: root.bands[41]?.height ?? 1 }
    Region { x: root.bands[42]?.x ?? -1; y: root.bands[42]?.y ?? -1; width: root.bands[42]?.width ?? 1; height: root.bands[42]?.height ?? 1 }
    Region { x: root.bands[43]?.x ?? -1; y: root.bands[43]?.y ?? -1; width: root.bands[43]?.width ?? 1; height: root.bands[43]?.height ?? 1 }
    Region { x: root.bands[44]?.x ?? -1; y: root.bands[44]?.y ?? -1; width: root.bands[44]?.width ?? 1; height: root.bands[44]?.height ?? 1 }
    Region { x: root.bands[45]?.x ?? -1; y: root.bands[45]?.y ?? -1; width: root.bands[45]?.width ?? 1; height: root.bands[45]?.height ?? 1 }
    Region { x: root.bands[46]?.x ?? -1; y: root.bands[46]?.y ?? -1; width: root.bands[46]?.width ?? 1; height: root.bands[46]?.height ?? 1 }
    Region { x: root.bands[47]?.x ?? -1; y: root.bands[47]?.y ?? -1; width: root.bands[47]?.width ?? 1; height: root.bands[47]?.height ?? 1 }
}
