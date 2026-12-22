pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "."

Rectangle {
    id: surface
    width: 1920
    height: 1080
    color: Ink.ink

    property var demoInstance: null
    property bool compactMode: false

    Component {
        id: demoFactory
        DemoDisplay {
            Component.onCompleted: surface.demoInstance = this
        }
    }

    QtObject {
        id: fakeDesktop
        readonly property Component displayService: demoFactory
    }

    Loader {
        id: host
        anchors.fill: parent
        anchors.margins: 20
        sourceComponent: SettingsDisplays {
            desktop: fakeDesktop
            compact: surface.compactMode
        }
    }

    Preview {
        id: fullPreview
        visible: false
    }

    TestCase {
        name: "Displays"
        when: windowShown

        function pane() { return host.item }

        function control(name) {
            const item = findChild(pane(), name)
            verify(!!item, name)
            return item
        }

        function click(name) {
            wait(30)
            const item = control(name)
            verify(item.visible && item.enabled, name)
            mouseClick(item)
        }

        function reload(compact) {
            surface.demoInstance = null
            host.active = false
            surface.compactMode = compact
            host.active = true
            tryVerify(() => !!pane() && !!surface.demoInstance && pane().connected && !!pane().editor && !pane().pending)
        }

        function test_1_editorDispositionScaleAndCapture() {
            reload(false)
            compare(pane().outputs.length, 2)
            verify(!!control("displayMap"))
            verify(!!control("display-tile-eDP-1"))
            verify(!!control("display-tile-DP-1"))

            const img = grabImage(surface)
            compare(img.width, surface.width)
            img.save("settings-displays.png")

            // Select external output, move it, and test sharp-scale snapping
            pane().selectedKey = "external"
            compare(pane().selected.name, "DP-1")
            pane().moveOutput(pane().selected, 48, 12)
            tryVerify(() => !!pane().draft && !pane().pending)
            compare(pane().selected.x, 1328)
            compare(pane().selected.y, 12)

            pane().scale(1.33)
            tryVerify(() => pane().scaleDetails !== null && !pane().pending)
            compare(pane().scaleDetails.sharp, false)
            compare(pane().selected.scale, 1.5)

            // Discard restores clean state
            pane().clearDraft()
            compare(pane().draft, null)
            compare(pane().selected.x, 1280)
        }

        function test_2_previewRevertAndAutoTimeout() {
            reload(false)
            const originalMode = surface.demoInstance.active.outputs[1].mode

            // Edit external mode and preview, then manually revert
            pane().selectedKey = "external"
            pane().edit({mode: "1920x1080@60.00"})
            tryVerify(() => !!pane().draft && !pane().pending)
            click("displayTry")
            tryVerify(() => !!pane().transaction && !pane().pending)
            verify(control("displayRevert").visible)
            verify(pane().seconds > 0)

            click("displayRevert")
            tryVerify(() => !pane().transaction && !pane().pending)
            compare(pane().draft, null)
            compare(pane().message, "Configuración anterior restaurada.")
            compare(surface.demoInstance.active.outputs[1].mode, originalMode)

            // Automatic timeout reversion when countdown reaches 0
            surface.demoInstance.previewMs = 350
            pane().edit({mode: "1280x720@60.00"})
            tryVerify(() => !!pane().draft && !pane().pending)
            click("displayTry")
            tryVerify(() => !!pane().transaction && !pane().pending)
            tryVerify(() => !pane().transaction && !pane().pending, 2500)
            compare(pane().message, "Configuración anterior restaurada.")
            compare(surface.demoInstance.active.outputs[1].mode, originalMode)
        }

        function test_3_confirmCommitAndProfiles() {
            reload(false)
            pane().selectedKey = "external"
            pane().edit({mode: "1280x720@60.00"})
            tryVerify(() => !!pane().draft && !pane().pending)
            click("displayTry")
            tryVerify(() => !!pane().transaction && !pane().pending)
            click("displayConfirm")
            tryVerify(() => !pane().transaction && !pane().pending)
            compare(surface.demoInstance.active.outputs[1].mode, "1280x720@60.00")
            compare(pane().status.daemon.profile_override, "Portátil y monitor")

            // Return to automatic profile selection
            pane().send("auto", {enabled: true})
            tryVerify(() => !pane().pending && pane().status.daemon.profile_override === "")

            // Save copy and verify two-step delete + back() disarm
            const copy = JSON.parse(JSON.stringify(pane().editor.profile))
            copy.name = "Escritorio HDMI"
            pane().send("save", {profile: copy})
            tryVerify(() => !pane().pending && pane().profiles.length === 2)

            pane().deleteArmed = true
            verify(pane().back())
            compare(pane().deleteArmed, false)
            compare(pane().profiles.length, 2)

            pane().send("delete", {name: "Escritorio HDMI"})
            tryVerify(() => !pane().pending && pane().profiles.length === 1)
        }

        function test_4_projectCompactModeAndGuard() {
            reload(true)
            for (const mode of ["internal", "mirror", "extend", "external"]) {
                const btn = control("project-" + mode)
                verify(btn.visible && btn.enabled, mode)
            }

            // Capture Proyectar inside the full Preview desktop (real Control sidebar + bar + wallpaper)
            fullPreview.visible = true
            fullPreview.currentPage = "control"
            tryVerify(() => !!fullPreview.controls && fullPreview.controls.visible)
            fullPreview.controls.detail = "Proyectar"
            tryVerify(() => {
                const btn = findChild(fullPreview.controls, "project-mirror")
                return !!btn && btn.visible
            }, 3000)
            wait(80)
            const img = grabImage(fullPreview.view)
            compare(img.width, fullPreview.width)
            img.save("control-project.png")
            fullPreview.currentPage = ""
            fullPreview.visible = false

            // Trigger mirror projection and revert via back()
            verify(control("project-mirror").x < control("project-internal").x)
            click("project-mirror")
            tryVerify(() => !!pane().transaction && !pane().pending)
            compare(surface.demoInstance.preview.profile.outputs[1].mirror_of, "internal")
            verify(pane().back())
            tryVerify(() => !pane().transaction && !pane().pending)
            compare(surface.demoInstance.active.outputs[1].mirror_of ?? "", "")

            // Disconnected service degrades cleanly
            surface.demoInstance.connected = false
            pane().refresh()
            tryVerify(() => !pane().pending && !pane().connected)
            verify(pane().failed)
        }
    }
}
