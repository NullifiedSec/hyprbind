import QtQuick
import QtQuick.Controls
import QtQuick.Window
import dev.hyprbinds.ui

ApplicationWindow {
    id: appWindow

    width: 1440
    height: 900
    minimumWidth: 680
    minimumHeight: 500
    visible: true
    title: "Hyprbind"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    property string currentPage: "Overview"
    property string pendingBindsSubmap: ""
    property string pendingPage: ""
    property string configPath: ""
    property string statusMessage: "Ready."
    property string statusTone: "info"
    property bool statusSticky: false
    property bool backendHealthy: true
    property bool darkMode: true
    property bool livePreviewEnabled: false
    property bool developerMode: false
    property bool backupAvailable: false
    property string backupAge: ""
    property bool tiledChrome: true
    property bool suppressPageGuard: false

    readonly property bool compactLayout: width < 880
    readonly property int sidebarWidth: compactLayout ? 56 : width < 1180 ? 224 : 256
    readonly property int contentMargin: compactLayout ? 10 : width < 1180 ? 16 : 20
    readonly property int shellGap: tiledChrome ? 0 : 1
    readonly property int shellRadius: tiledChrome ? theme.radiusShellTiled : theme.radiusShellFloating

    HyprbindBridge { id: backend }
    HyprbindTheme { id: theme; darkMode: appWindow.darkMode }
    WindowControlBridge { id: windowBridge }
    HealthBridge { id: healthBridge }
    CatalogBridge { id: catalogBridge }

    Timer {
        interval: 1200
        running: true
        repeat: true
        onTriggered: appWindow.refreshChrome()
    }

    Timer {
        id: statusClearTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (!appWindow.statusSticky) {
                appWindow.statusMessage = "Ready."
                appWindow.statusTone = "info"
            }
        }
    }

    function parsePayload(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid Rust bridge response: " + error } }
    }

    function refreshChrome() {
        const payload = parsePayload(windowBridge.chromeState())
        if (payload.ok) {
            tiledChrome = payload.tiled === true || payload.maximized === true
            return
        }
        tiledChrome = visibility === Window.Maximized
            || visibility === Window.FullScreen
            || topBar.compositorMaximized
    }

    function classifyStatus(message) {
        const text = String(message || "").toLowerCase()
        if (!text.length || text === "ready.")
            return "info"
        if (text.indexOf("fail") >= 0 || text.indexOf("error") >= 0 || text.indexOf("could not") >= 0 || text.indexOf("invalid") >= 0 || text.indexOf("unreadable") >= 0)
            return "error"
        if (text.indexOf("warn") >= 0)
            return "warning"
        if (text.indexOf("saved") >= 0 || text.indexOf("copied") >= 0 || text.indexOf("restored") >= 0 || text.indexOf("enabled") >= 0 || text.indexOf("deleted") >= 0 || text.indexOf("loaded") >= 0 || text.indexOf("refreshed") >= 0)
            return "success"
        return "info"
    }

    function setStatus(message) {
        statusMessage = message
        statusTone = classifyStatus(message)
        statusSticky = statusTone === "error"
        if (statusTone === "success")
            statusClearTimer.restart()
        else
            statusClearTimer.stop()
    }

    function dismissStatus() {
        statusSticky = false
        statusMessage = "Ready."
        statusTone = "info"
    }

    function loadUiState() {
        const payload = parsePayload(backend.uiSnapshot())
        if (!payload.ok) return
        darkMode = payload.darkMode !== false
        developerMode = payload.developerMode === true
        backupAvailable = payload.hasBackup === true
        backupAge = payload.backupAge || ""
    }

    function toggleDarkMode() {
        const next = !darkMode
        const payload = parsePayload(backend.setDarkMode(next))
        if (!payload.ok) {
            setStatus(payload.error || "Could not save the theme preference.")
            return
        }
        darkMode = next
        setStatus(payload.message || (next ? "Dark theme enabled." : "Light theme enabled."))
    }

    function toggleDeveloperMode() {
        const next = !developerMode
        const payload = parsePayload(backend.setDeveloperMode(next))
        if (!payload.ok) {
            setStatus(payload.error || "Could not update developer mode.")
            return
        }
        developerMode = next
        if (!next && currentPage === "Developer tools")
            requestPage("Overview")
        setStatus(next ? "Developer mode enabled." : "Developer mode disabled.")
    }

    function toggleLivePreview() {
        livePreviewEnabled = !livePreviewEnabled
        setStatus(livePreviewEnabled ? "Look & Feel live preview enabled." : "Look & Feel live preview disabled.")
    }

    function pageIsDirty() {
        return pageLoader.item && pageLoader.item.dirty === true
    }

    function saveActive() {
        if (unsavedDialog.visible) {
            saveDirtyAndContinue()
            return
        }
        if (pageLoader.item && typeof pageLoader.item.save === "function") {
            pageLoader.item.save()
            return
        }
        setStatus("This page does not expose save.")
    }

    function requestPage(page) {
        if (page === currentPage)
            return
        if (pageIsDirty()) {
            pendingPage = page
            unsavedDialog.open()
            return
        }
        currentPage = page
    }

    function saveDirtyAndContinue() {
        if (pageLoader.item && typeof pageLoader.item.save === "function")
            pageLoader.item.save()
        if (pageIsDirty())
            return
        const next = pendingPage
        pendingPage = ""
        unsavedDialog.close()
        if (next.length)
            currentPage = next
    }

    function discardDirtyAndContinue() {
        const next = pendingPage
        pendingPage = ""
        unsavedDialog.close()
        if (next.length)
            currentPage = next
    }

    function reloadCurrentPage() {
        if (pageIsDirty()) {
            pendingPage = ""
            reloadConfirm.open()
            return
        }
        performReload()
    }

    function performReload() {
        loadUiState()
        if (pageLoader.item && typeof pageLoader.item.load === "function") {
            pageLoader.item.load()
            return
        }
        setStatus("This page does not expose reload.")
    }

    function requestRestore() {
        restoreConfirm.open()
    }

    function restoreLastBackup() {
        const payload = parsePayload(backend.restoreConfig())
        if (!payload.ok) {
            setStatus(payload.error || "Restore failed.")
            return
        }
        loadUiState()
        if (pageLoader.item && typeof pageLoader.item.load === "function") pageLoader.item.load()
        setStatus(payload.message || "Restored the latest config snapshot.")
    }

    function focusCurrentFilter() {
        const focused = appWindow.activeFocusItem
        if (focused && focused.cursorPosition !== undefined && focused.text !== undefined)
            return
        if (pageLoader.item && typeof pageLoader.item.focusFilter === "function")
            pageLoader.item.focusFilter()
    }

    function copySystemInfo() {
        sysInfoBuffer.text = String(healthBridge.systemInfo())
        sysInfoBuffer.forceActiveFocus()
        sysInfoBuffer.selectAll()
        sysInfoBuffer.copy()
        sysInfoBuffer.deselect()
        setStatus("Copied system info to clipboard.")
    }

    function showBindConflicts() {
        requestPage("Binds")
        Qt.callLater(() => {
            if (pageLoader.item && typeof pageLoader.item.showConflicts === "function")
                pageLoader.item.showConflicts()
        })
    }

    function runHealthCheck() {
        requestPage("Health")
        Qt.callLater(() => {
            if (pageLoader.item && typeof pageLoader.item.load === "function")
                pageLoader.item.load()
        })
    }

    function handlePaletteItem(item) {
        if (!item)
            return
        if (item.kind === "command") {
            if (item.command === "reload") reloadCurrentPage()
            else if (item.command === "restore") requestRestore()
            else if (item.command === "conflicts") showBindConflicts()
            else if (item.command === "sysinfo") copySystemInfo()
            else if (item.command === "health") runHealthCheck()
            else if (item.command === "theme") toggleDarkMode()
            else if (item.command === "developer") toggleDeveloperMode()
            return
        }
        if (item.page)
            requestPage(item.page)
    }

    onCurrentPageChanged: {
        backendHealthy = true
    }

    onVisibilityChanged: refreshChrome()
    Component.onCompleted: {
        loadUiState()
        refreshChrome()
    }

    Shortcut { sequence: "Ctrl+K"; onActivated: commandPalette.openFinder() }
    Shortcut { sequence: "Ctrl+P"; onActivated: commandPalette.openCommands() }
    Shortcut { sequence: "Ctrl+S"; onActivated: appWindow.saveActive() }
    Shortcut {
        sequence: "/"
        onActivated: appWindow.focusCurrentFilter()
    }

    TextInput {
        id: sysInfoBuffer
        width: 1
        height: 1
        opacity: 0
        readOnly: true
    }

    Rectangle {
        id: shell
        anchors.fill: parent
        anchors.margins: appWindow.shellGap
        radius: appWindow.shellRadius
        clip: true
        color: theme.shellFill
        border.width: appWindow.tiledChrome ? 0 : 1
        border.color: theme.shellRim
        antialiasing: true

        AppTopBar {
            id: topBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            appWindow: appWindow
            darkMode: appWindow.darkMode
            livePreviewEnabled: appWindow.livePreviewEnabled
            backupAvailable: appWindow.backupAvailable
            backupAge: appWindow.backupAge
            onToggleThemeRequested: appWindow.toggleDarkMode()
            onToggleLivePreviewRequested: appWindow.toggleLivePreview()
            onRestoreRequested: appWindow.requestRestore()
            onReloadRequested: appWindow.reloadCurrentPage()
            onFinderRequested: commandPalette.openFinder()
        }

        AppSidebar {
            id: sidebar
            width: appWindow.sidebarWidth
            anchors.left: parent.left
            anchors.top: topBar.bottom
            anchors.bottom: parent.bottom
            darkMode: appWindow.darkMode
            developerMode: appWindow.developerMode
            currentPage: appWindow.currentPage
            onPageSelected: page => appWindow.requestPage(page)
        }

        Item {
            id: mainArea
            anchors.left: sidebar.right
            anchors.right: parent.right
            anchors.top: topBar.bottom
            anchors.bottom: parent.bottom

            PageHeader {
                id: pageHeader
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                currentPage: appWindow.currentPage
                configPath: appWindow.configPath
                darkMode: appWindow.darkMode
                onStatus: message => appWindow.setStatus(message)
            }

            StatusBar {
                id: statusBar
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: appWindow.contentMargin
                anchors.rightMargin: appWindow.contentMargin
                anchors.bottomMargin: appWindow.contentMargin
                darkMode: appWindow.darkMode
                healthy: appWindow.backendHealthy
                message: appWindow.statusMessage
                tone: appWindow.statusTone
                sticky: appWindow.statusSticky
                onDismissed: appWindow.dismissStatus()
            }

            GlassPanel {
                id: contentPanel
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: pageHeader.bottom
                anchors.bottom: statusBar.top
                anchors.leftMargin: appWindow.contentMargin
                anchors.rightMargin: appWindow.contentMargin
                anchors.bottomMargin: 10
                cornerRadius: theme.radiusPanel
                darkMode: appWindow.darkMode
                elevated: false

                Loader {
                    id: pageLoader
                    anchors.fill: parent
                    anchors.margins: appWindow.currentPage === "Look & Feel" ? 0 : (appWindow.compactLayout ? 10 : 14)
                    sourceComponent: appWindow.currentPage === "Overview" ? overviewComponent
                        : appWindow.currentPage === "Binds" ? bindsComponent
                        : appWindow.currentPage === "Variables" ? variablesComponent
                        : appWindow.currentPage === "Environment" ? environmentComponent
                        : appWindow.currentPage === "Submaps" ? submapsComponent
                        : appWindow.currentPage === "Startup" ? startupComponent
                        : appWindow.currentPage === "Window rules" ? windowRulesComponent
                        : appWindow.currentPage === "Workspace rules" ? workspaceRulesComponent
                        : appWindow.currentPage === "Layer rules" ? layerRulesComponent
                        : appWindow.currentPage === "Look & Feel" ? lookFeelComponent
                        : appWindow.currentPage === "Config" ? configComponent
                        : appWindow.currentPage === "Monitors" ? monitorsComponent
                        : appWindow.currentPage === "Devices" ? devicesComponent
                        : appWindow.currentPage === "Animations" ? animationsComponent
                        : appWindow.currentPage === "Curves" ? curvesComponent
                        : appWindow.currentPage === "Gestures" ? gesturesComponent
                        : appWindow.currentPage === "Health" ? healthComponent
                        : appWindow.currentPage === "Logs" ? logsComponent
                        : appWindow.currentPage === "Import / Export" ? importExportComponent
                        : developerToolsComponent
                }
            }
        }
    }

    CommandPalette {
        id: commandPalette
        parent: Overlay.overlay
        darkMode: appWindow.darkMode
        developerMode: appWindow.developerMode
        onActivated: item => appWindow.handlePaletteItem(item)
    }

    ConfirmDialog {
        id: restoreConfirm
        parent: Overlay.overlay
        darkMode: appWindow.darkMode
        subject: "Restore snapshot"
        bodyText: "Restore the latest config snapshot? Unsaved edits on this page will be replaced."
        confirmText: "Restore"
        onAccepted: appWindow.restoreLastBackup()
    }

    ConfirmDialog {
        id: reloadConfirm
        parent: Overlay.overlay
        darkMode: appWindow.darkMode
        subject: "Reload with unsaved changes"
        bodyText: "This page has unsaved changes. Reload and discard them?"
        confirmText: "Discard and reload"
        onAccepted: appWindow.performReload()
    }

    BaseDialog {
        id: unsavedDialog
        parent: Overlay.overlay
        darkMode: appWindow.darkMode
        title: "Unsaved changes"
        bodyText: "Save your edits before leaving this page?"
        cancelText: "Cancel"
        secondaryText: "Discard"
        primaryText: "Save"
        onAccepted: appWindow.saveDirtyAndContinue()
        onSecondaryClicked: appWindow.discardDirtyAndContinue()
        onRejected: appWindow.pendingPage = ""
    }

    Component { id: overviewComponent; OverviewPage { bridge: backend; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy; onNavigateRequested: page => appWindow.requestPage(page) } }
    Component { id: bindsComponent; BindsPage { darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy; Component.onCompleted: { if (appWindow.pendingBindsSubmap.length) { applySubmapFilter(appWindow.pendingBindsSubmap); appWindow.pendingBindsSubmap = "" } } } }
    Component { id: variablesComponent; VariablesPage { bridge: backend; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: environmentComponent; EnvironmentPage { bridge: backend; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: submapsComponent; SubmapsPage { darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy; onOpenBindsRequested: name => { appWindow.pendingBindsSubmap = name; appWindow.requestPage("Binds") } } }
    Component { id: startupComponent; StartupPage { darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }

    Component { id: windowRulesComponent; RuleCatalogPage { kind: "window_rules"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: workspaceRulesComponent; SpecCatalogPage { kind: "workspace_rules"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: layerRulesComponent; RuleCatalogPage { kind: "layer_rules"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }

    Component {
        id: lookFeelComponent
        LookFeelPage {
            bridge: backend
            darkMode: appWindow.darkMode
            livePreviewEnabled: appWindow.livePreviewEnabled
            onStatus: message => appWindow.setStatus(message)
            onSaved: { appWindow.loadUiState(); appWindow.setStatus("Look & Feel saved.") }
        }
    }

    Component { id: configComponent; ConfigPage { darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: monitorsComponent; SpecCatalogPage { kind: "monitors"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: devicesComponent; SpecCatalogPage { kind: "devices"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: animationsComponent; SpecCatalogPage { kind: "animations"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: curvesComponent; SpecCatalogPage { kind: "curves"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: gesturesComponent; SpecCatalogPage { kind: "gestures"; darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onConfigResolved: path => appWindow.configPath = path; onHealthChanged: healthy => appWindow.backendHealthy = healthy } }

    Component { id: healthComponent; HealthPage { darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component { id: logsComponent; LogsPage { darkMode: appWindow.darkMode; onStatus: message => appWindow.setStatus(message); onHealthChanged: healthy => appWindow.backendHealthy = healthy } }
    Component {
        id: importExportComponent
        ImportExportPage {
            bridge: backend
            darkMode: appWindow.darkMode
            onStatus: message => appWindow.setStatus(message)
            onImported: appWindow.loadUiState()
        }
    }
    Component {
        id: developerToolsComponent
        DeveloperToolsPage {
            bridge: backend
            darkMode: appWindow.darkMode
            developerMode: appWindow.developerMode
            onStatus: message => appWindow.setStatus(message)
            onDeveloperModeCommitted: enabled => appWindow.developerMode = enabled
        }
    }
}
