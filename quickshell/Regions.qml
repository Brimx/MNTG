import Quickshell

Region {
    required property Bar bar
    item: bar.leftIsland
    Region { item: parentRegion.bar.clockIsland }
    Region { item: parentRegion.bar.rightIsland }
    id: parentRegion
}
