import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root
    required property ScreenState state

    IpcHandler {
        target: "overview"
        function toggle(): void { root.state.toggle("overview") }
    }

    IpcHandler {
        target: "drawers"

        function toggle(drawer: string): void {
            root.state.toggle(drawer);
        }

        function list(): string {
            return root.state.list();
        }

        function isOpen(drawer: string): string {
            if (!root.state.drawerNames.includes(drawer))
                return "unknown";
            return root.state.isOpen(drawer) ? "1" : "0";
        }

        function closePage(drawer: string): void {
            root.state.closePage(drawer);
        }

        function closeAll(): void {
            root.state.closeAll();
        }
    }
}
