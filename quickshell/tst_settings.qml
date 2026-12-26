import QtQuick
import QtTest
import "."

TestCase {
    name: "Settings"
    when: windowShown
    Preview { id: demo; onSettingsRequested: name => win.present(name) }
    SettingsWindow {
        id: win
        session: demo.sampleData; desktop: demo.sampleData; locked: false
    }
    readonly property var view: win.view
    function capture(name) {
        wait(180)
        grabImage(view).save(name+".png")
    }
    function init() {
        win.locked = false
        win.present("appearance")
        win.width = 1920
        win.height = 1080
        tryVerify(() => !!view && win.visible)
        mouseMove(view,500,15)
        wait(230)
    }
    function cleanup() { win.finish(); wait(50) }
    function test_allPages() {
        compare(view.pages.length,18)
        verify(!view.dirty)
        for (const page of view.pages) {
            view.go(page[0])
            compare(view.page,page[0])
            verify(!!view.content,page[0])
            wait(150)
            if (page[0] !== "displays")
                grabImage(view).save("settings-"+page[0]+".png")
            compare(demo.audioSource.settingsActive,page[0] === "audio")
        }
    }
    function test_gestureGuide() {
        view.go("shortcuts")
        const content = view.content
        verify(!content.matches.some(row => row.gesture))
        wait(180)
        mouseClick(findChild(content,"shortcutGestures"))
        tryVerify(() => content.gestures)
        wait(100)
        const guide = findChild(content,"gestureGuide")
        verify(guide && guide.visible)
        compare(content.matches.length,6)
        for (const zone of [1,2,3,4,0]) {
            mouseClick(findChild(guide,"gestureZone-"+zone))
            compare(guide.selected,zone)
        }
        capture("settings-gestures")
        mouseClick(findChild(content,"shortcutKeys"))
        verify(!content.gestures)
        verify(content.matches.some(row => row.default))
        view.go("shortcuts","gestos")
        verify(content.gestures)
    }
    function test_backNavigation() {
        const back = findChild(view,"settingsBack")
        view.go("audio")
        view.go("network","vpn")
        tryVerify(() => !!view.content.savedNetworks)
        mouseClick(back)
        compare(view.page,"network")
        verify(!view.content.savedNetworks)
        mouseClick(back)
        compare(view.page,"audio")
        view.go("energy")
        view.content.batteryPane.draft = 60
        mouseClick(back)
        compare(view.pending,"audio")
        view.cancelPrompt()
        verify(view.dirty)
        mouseClick(back)
        view.discard()
        compare(view.page,"audio")
        keyClick(Qt.Key_Left, Qt.AltModifier)
        compare(view.page,"appearance")
    }
    function test_keyboard() {
        win.requestActivate()
        tryVerify(() => win.active)
        view.searchField.forceActiveFocus()
        view.searchField.text = "microfono"
        compare(view.filtered.length,1)
        keyClick(Qt.Key_Return)
        compare(view.page,"audio")
        win.width = 450
        wait(50)
        verify(!view.indexVisible)
        view.back()
        verify(view.indexVisible)
        view.go("privacy")
        verify(!view.indexVisible)
        verify(view.content.privacy.enabled)
        view.content.toggleHistory()
        verify(!view.content.privacy.enabled)
    }
    function test_lyricsProvider() {
        view.go("privacy")
        tryVerify(() => !!findChild(view.content,"lyrics-local"))
        verify(findChild(view.content,"lyrics-auto").selected)
        wait(180)
        mouseClick(findChild(view.content,"lyrics-local"))
        compare(Ink.lyricsProvider,"local")
        verify(findChild(view.content,"lyrics-local").selected)
        mouseClick(findChild(view.content,"lyrics-auto"))
        compare(Ink.lyricsProvider,"auto")
    }
    function test_serviceAndStartupPages() {
        view.go("services")
        tryVerify(() => !!findChild(view.content,"service-action-mpris"))
        capture("settings-services")
        findChild(view.content,"service-action-mpris").clicked()
        tryVerify(() => findChild(view.content,"service-action-mpris").text === "Iniciar")
        view.go("apps")
        tryVerify(() => !!findChild(view.content,"service-autostart-mpris"))
        capture("settings-startup")
        verify(findChild(view.content,"service-autostart-mpris").active)
        findChild(view.content,"service-autostart-mpris").clicked()
        tryVerify(() => !findChild(view.content,"service-autostart-mpris").active)
        view.go("services")
        tryVerify(() => findChild(view.content,"service-action-mpris")?.text === "Iniciar")
        findChild(view.content,"service-action-mpris").clicked()
        view.go("apps")
        tryVerify(() => !!findChild(view.content,"service-autostart-mpris"))
        verify(!findChild(view.content,"service-autostart-mpris").active)
        findChild(view.content,"service-autostart-mpris").clicked()
    }
    function test_rgbTextureAndShortcut() {
        win.requestActivate()
        tryVerify(() => win.active)
        view.go("keyboard")
        tryVerify(() => view.content.lighting?.available)
        compare(findChild(view.content,"rgbBrightness").value,64)
        view.content.sendRgb("brightness",{percent:72})
        compare(view.content.lighting.brightness,72)
        capture("settings-keyboard")
        view.go("appearance","textura")
        view.content.setTexture("vivid")
        compare(Ink.textureIntensity,"vivid")
        capture("settings-texture")
        view.content.setTexture("normal")
        view.go("shortcuts")
        const settings = view.content.rows.find(row => row.default === "SUPER + I")
        view.content.beginShortcut(settings)
        keyClick(Qt.Key_Y,Qt.ControlModifier | Qt.AltModifier)
        const combination = findChild(view.content,"shortcutCombination")
        compare(combination.text,"CTRL + ALT + Y")
        verify(!view.content.capturing)
        combination.text = "SUPER + Q"
        view.content.saveShortcut(false)
        verify(view.content.shortcutError.includes("Cerrar ventana"))
        capture("settings-shortcut-conflict")
        combination.text = "CTRL + ALT + Y"
        view.content.saveShortcut(false)
        verify(!view.content.editing)
        const edited = view.content.rows.find(row => row.default === "SUPER + I")
        compare(edited.title,"CTRL + ALT + Y")
        verify(edited.customized)
        view.content.beginShortcut(edited)
        view.content.saveShortcut(true)
        compare(view.content.rows.find(row => row.default === "SUPER + I").title,"SUPER + I")
    }
    function test_dirty() {
        view.go("panels","lanzador")
        tryVerify(() => !!view.content.launcherEditor)
        view.content.launcherEditor.set("min_rows",2)
        verify(view.dirty)
        view.go("audio")
        compare(view.page,"panels")
        compare(view.pending,"audio")
        view.cancelPrompt()
        verify(view.dirty)
        win.close()
        compare(view.pending,"close")
        view.discard()
        verify(!win.visible)
    }
    function test_lock() {
        view.go("network")
        win.locked = true
        verify(!win.visible)
        verify(!win.view)
        win.present("privacy")
        verify(!win.visible)
    }
    function test_controlRoute() {
        win.finish()
        demo.currentPage = "control"
        demo.controls.detail = "Wi-Fi"
        wait(190)
        mouseClick(findChild(demo.controls,"detailSettings"))
        tryCompare(win,"currentPage","network")
        compare(demo.currentPage,"")
        win.finish()
        demo.currentPage = "control"
        wait(190)
        mouseClick(findChild(demo.controls,"settingsButton"))
        tryCompare(win,"currentPage","appearance")
    }
    function test_controlOpensGamebar() {
        win.finish()
        demo.currentPage = "control"
        const tile = findChild(demo.controls, "gamebarTile")
        tryVerify(() => tile.visible)
        mouseClick(tile)
        compare(demo.currentPage, "gamebar")
        tryVerify(() => !!demo.gameSource.config && !demo.gameSource.busy)
        compare(demo.gameSource.config.game_mode, false)
        demo.currentPage = ""
    }
    function test_controlSessionActions() {
        win.finish()
        demo.currentPage = "control"
        demo.controls.detail = "Sesión"
        const shutdown = findChild(demo.controls, "session-shutdown")
        tryVerify(() => shutdown.visible && demo.controls.width === 204)
        const symbols = new Set()
        for (const action of ["lock","suspend","logout","restart","shutdown"]) {
            const button = findChild(demo.controls,"session-"+action)
            verify(button.symbol.length && button.hint.length)
            verify(button.text.length)
            symbols.add(button.symbol)
        }
        compare(symbols.size,5)
        wait(190)
        mouseClick(shutdown)
        compare(demo.currentPage, "")
    }
    function test_profilesAndChargeDraft() {
        view.go("network","vpn")
        tryVerify(() => !!view.content.savedNetworks)
        view.back()
        verify(!view.content.savedNetworks)
        view.go("energy")
        view.content.batteryPane.draft = 60
        verify(view.dirty)
        view.go("privacy")
        compare(view.pending,"privacy")
        view.discard()
        compare(view.page,"privacy")
        compare(demo.sampleData.charge.limit,80)
    }
    function test_appearanceDraft() {
        const editor = findChild(view,"appearance")
        tryVerify(() => editor.ready)
        editor.selectIndex(1)
        verify(view.dirty)
        view.go("diagnostics")
        compare(view.pending,"diagnostics")
        view.cancelPrompt()
        verify(view.dirty)
        view.go("services")
        view.discard()
        compare(view.page,"services")
    }
    function test_quiet() {
        view.go("notifications")
        wait(80)
        verify(findChild(view,"quiet").visible)
        mouseClick(findChild(view,"quiet"))
        verify(demo.sampleData.dnd)
        mouseClick(findChild(view,"quiet"))
        verify(!demo.sampleData.dnd)
    }
    function test_quietExceptions() {
        const session = demo.sampleData
        session.quiet(0)
        const app = {appName: "Chat"}
        verify(session.notices.shows(app))
        view.go("notifications")
        session.quiet(15)
        verify(session.quietUntil > Date.now())
        verify(!session.notices.shows(app))
        const allow = findChild(view, "allow-Chat")
        tryVerify(() => allow.visible)
        allow.clicked()
        verify(session.notices.shows(app))
        // Reinicio de la shell: se respeta la hora de fin y una vencida se apaga.
        const saved = JSON.parse(JSON.stringify(session.notices.state()))
        session.quiet(0)
        session.notices.restore(saved)
        verify(session.dnd)
        compare(session.quietUntil, saved.quietUntil)
        compare(session.quietMinutes, 15)
        session.notices.restore(Object.assign({}, saved, {quietUntil: Date.now() - 1000}))
        verify(!session.dnd)
        session.allowApp("Chat", false)
        session.quiet(0)
    }
    function test_recordingElapsed() {
        win.finish()
        demo.sampleData.recording = true
        demo.sampleData.recordingElapsed = "1:23:45"
        demo.currentPage = "control"
        demo.controls.detail = ""
        wait(240)
        grabImage(demo.view).save("recording-control.png")
        demo.currentPage = "gamebar"
        tryVerify(() => !!demo.gameSource.config && !demo.gameSource.busy)
        wait(300)
        const button = findChild(demo.view, "gameRecord")
        compare(button.text, "Detener 1:23:45")
        verify(button.contentItem.implicitWidth <= button.width)
        grabImage(demo.view).save("recording-gamebar.png")
        demo.currentPage = ""
        demo.sampleData.recording = false
        demo.sampleData.recordingElapsed = ""
    }
    function test_restoreShortcuts() {
        view.go("shortcuts")
        const content = view.content
        tryVerify(() => content.rows.length > 0)
        const restore = findChild(content, "restoreShortcuts")
        verify(!restore.visible)
        const shot = content.rows.find(row => row.default === "F12")
        content.beginShortcut(shot)
        keyClick(Qt.Key_F9)
        compare(findChild(content, "shortcutCombination").text, "F9")
        content.saveShortcut(false)
        verify(!content.editing)
        tryVerify(() => restore.visible)
        // Una tecla de función sola no vale para las demás acciones.
        content.beginShortcut(content.rows.find(row => row.default === "SUPER + I"))
        keyClick(Qt.Key_F8)
        verify(content.shortcutError.length > 0)
        content.back()
        wait(100)
        restore.clicked()
        verify(content.confirmingRestore)
        compare(content.rows.find(row => row.default === "F12").title, "F9")
        capture("settings-shortcuts-restore")
        findChild(content, "cancelRestore").clicked()
        verify(!content.confirmingRestore)
        restore.clicked()
        restore.clicked()
        compare(content.rows.find(row => row.default === "F12").title, "F12")
        verify(!restore.visible)
    }
    function test_toastDurationFits() {
        view.go("notifications")
        wait(120)
        for (const width of [1920, 620, 450]) {
            win.width = width
            wait(150)
            const button = findAll(view.content, item => item.text === "12 s")[0]
            const right = button.mapToItem(view.content, button.width, 0).x
            // Deja sitio a la sombra del botón seleccionado.
            verify(right <= view.content.width - 2 * button.lift, width + ": " + right + " / " + view.content.width)
        }
        demo.sampleData.toastDuration = 12
        win.width = 960
        wait(150)
        capture("settings-notifications-selected")
        demo.sampleData.toastDuration = 5
        win.width = 1920
    }
    function findAll(item, matches) {
        let found = matches(item) ? [item] : []
        for (const child of item.children ?? []) found = found.concat(findAll(child, matches))
        return found
    }
    // Aceptar el diálogo no se puede simular: offscreen ignora selectedFolder.
    function test_captureFolderDialog() {
        view.go("captures")
        tryVerify(() => !!view.content?.values)
        verify(findChild(view, "screenshotDirChoose").enabled)
        verify(findChild(view, "recordDirChoose").enabled)
        verify(!!findChild(view, "screenshotDirDialog"))
        capture("settings-captures")
    }
    function test_captures() {
        view.go("captures")
        tryVerify(() => !!view.content?.values)
        const copy = findChild(view, "capture-save")
        copy.clicked()
        compare(view.content.values.save, false)
        const field = findChild(view, "screenshotDir")
        field.text = "relativa"
        verify(view.dirty)
        field.accepted()
        compare(view.content.errorKey, "screenshotDir")
        field.text = "~/Capturas"
        field.accepted()
        compare(view.content.values.screenshotDir, "~/Capturas")
        verify(!view.dirty)
        // El foco de teclado desplaza la página a la altura mínima.
        win.height = 360
        wait(150)
        const last = findChild(view, "capture-notify")
        last.forceActiveFocus(Qt.TabFocusReason)
        tryVerify(() => last.mapToItem(view, 0, 0).y + last.height <= view.height)
        win.height = 1080
        wait(150)
        copy.clicked()
    }
    function test_systemMetrics() {
        view.go("performance")
        tryVerify(() => !!view.content && !!view.content.performance)
        compare(view.content.metrics.length, 8)
        compare(view.content.processes.length, 3)
        verify(view.content.metrics[0].value.includes("%"))
        const panel = view.content
        const network = findChild(panel, "performanceNetwork")
        network.activated(2)
        compare(panel.sample.network.interface, "eth0")
        network.activated(0)
        compare(panel.sample.network.interface, "wlan0")
        const pause = findChild(panel, "performancePause")
        wait(200)
        const pending = {generation:panel.generation, kind:"settings", action:"performance"}
        mouseClick(pause)
        verify(panel.paused)
        findChild(panel, "metricsWorker").item.result(pending, null)
        compare(panel.error, "")
        const count = panel.history.length
        wait(1100)
        compare(panel.history.length, count)
        mouseClick(pause)
        verify(!panel.paused)
        compare(panel.history[count], null)
        tryVerify(() => panel.history.length >= count + 3)
        for (let i = 0; i < 65; i++) {
            const d = (59 - i) / 59, k = 59 - i
            const cpu = 24.6 + d * (5.5*Math.sin(k*.27) + 1.4*Math.sin(k*.62+1))
            const ram = 63.1 + d * (1.6*Math.sin(k*.18+.4))
            const gpu = 17.0 + d * (3.4*Math.sin(k*.24+.6) + .9*Math.sin(k*.53))
            panel.record({cpu_percent: cpu, ram:{percent: ram}, gpu_busy_percent: gpu})
        }
        compare(panel.history.length, 60)
        panel.refresh()
        capture("settings-performance")
        win.width = 350
        wait(120)
        verify(network.width > 120)
        verify(pause.x + pause.width <= panel.width)
        win.width = 1920
    }
    function test_storage() {
        win.storageSelection = ""
        view.go("storage")
        tryVerify(() => !!view.content?.storagePanel?.inventory)
        const panel = view.content.storagePanel
        compare(panel.parts.length, 4)
        compare(panel.volume.name, "nvme0n1p7")
        verify(panel.volume.mounts.includes("/home"))
        verify(!findChild(panel, "storageVolumeAction").enabled)
        capture("settings-storage")

        const diskPicker = findChild(panel, "storageDisk")
        diskPicker.forceActiveFocus()
        keyClick(Qt.Key_Down)
        tryVerify(() => panel.disk?.path === "/dev/sda")
        compare(panel.parts.length, 2)
        const volumeAction = findChild(panel, "storageVolumeAction")
        const eject = findChild(panel, "storageEject")
        const dialog = findChild(panel, "storageConfirmation")
        const cancel = findChild(dialog, "storageCancel")
        const confirm = findChild(dialog, "storageConfirm")
        verify(volumeAction.enabled)
        volumeAction.clicked()
        tryVerify(() => dialog.visible)
        compare(panel.pending.device, "/dev/sda1")
        verify(cancel.activeFocus)
        keyClick(Qt.Key_Escape)
        tryVerify(() => !dialog.visible)
        compare(panel.volume.mounts.length, 0)
        volumeAction.clicked()
        confirm.clicked()
        compare(panel.volume.mounts.length, 1)
        verify(!eject.enabled)
        compare(panel.usage.available_bytes, 40 * 1024 ** 3)
        capture("settings-storage-usb")

        volumeAction.clicked()
        confirm.clicked()
        compare(panel.volume.mounts.length, 0)
        verify(eject.enabled)

        win.finish()
        win.present("storage")
        tryVerify(() => win.visible && !!view.content?.storagePanel)
        const restoredPanel = view.content.storagePanel
        // Each demo worker starts with a fresh fixture. The selected identity persists in Ajustes.
        tryVerify(() => restoredPanel.disk?.path === "/dev/sda")
        findChild(restoredPanel, "storageEject").clicked()
        confirmAction(restoredPanel)
        tryVerify(() => restoredPanel.disk?.path === "/dev/nvme0n1")
        compare(restoredPanel.volume.name, "nvme0n1p7")
        compare(restoredPanel.disks.length, 1)
    }
    function confirmAction(panel) {
        const dialog = findChild(panel, "storageConfirmation")
        tryVerify(() => dialog.visible)
        findChild(dialog, "storageConfirm").clicked()
    }
    function test_appTheme() {
        win.requestActivate()
        tryVerify(() => win.active)
        view.go("apps_theme")
        tryVerify(() => view.page === "apps_theme" && !!view.content && !!view.content.payload)
        const panel = view.content
        compare(panel.payload.apps.firefox.enabled, false)
        findChild(panel, "toggle-firefox").clicked()
        tryVerify(() => !!panel.payload && panel.payload.apps.firefox.enabled)
        verify(panel.payload.apps.firefox.prepared)
        findChild(panel, "toggle-thunar").clicked()
        tryVerify(() => !!panel.payload && panel.payload.apps.thunar.enabled)
        capture("settings-apps-theme")
        findChild(panel, "reset-firefox").clicked()
        tryVerify(() => !!panel.payload && !panel.payload.apps.firefox.enabled)
        verify(!panel.payload.apps.firefox.prepared)
    }
}
