import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import dev.hyprbinds.ui

Item {
    id: root

    required property var bridge
    property bool darkMode: true
    property string configPath: ""
    property bool healthy: true
    property bool configReadable: true
    property string loadError: ""
    property int environmentCount: 0
    property int variableCount: 0
    property int bindCount: 0
    property int ruleCount: 0
    property int healthFailures: 0
    property int healthWarnings: 0
    property bool backupAvailable: false
    property string backupAge: ""
    property bool blurEnabled: false
    property int rounding: 0
    property real inactiveOpacity: 1.0

    readonly property bool compactHero: width < 720
    readonly property int metricColumns: width >= 1080 ? 3 : width >= 640 ? 2 : 1

    signal status(string message)
    signal configResolved(string path)
    signal healthChanged(bool healthy)
    signal navigateRequested(string page)

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    CatalogBridge { id: catalog }
    HealthBridge { id: healthBridge }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid Rust bridge response: " + error } }
    }

    function load() {
        const env = parse(bridge.environmentSnapshot())
        const vars = parse(bridge.variablesSnapshot())
        const look = parse(bridge.lookFeelSnapshot())
        const ui = parse(bridge.uiSnapshot())
        const binds = parse(catalog.snapshot("binds"))
        const windowRules = parse(catalog.snapshot("window_rules"))
        const layerRules = parse(catalog.snapshot("layer_rules"))
        const workspaceRules = parse(catalog.snapshot("workspace_rules"))
        const health = parse(healthBridge.snapshot())

        configPath = env.configPath || vars.configPath || binds.configPath || ""
        configResolved(configPath)
        environmentCount = env.ok ? (env.env || []).length : 0
        variableCount = vars.ok ? (vars.variables || []).length : 0
        bindCount = binds.ok ? (binds.items || []).length : 0
        ruleCount = (windowRules.ok ? (windowRules.items || []).length : 0)
            + (layerRules.ok ? (layerRules.items || []).length : 0)
            + (workspaceRules.ok ? (workspaceRules.items || []).length : 0)
        healthFailures = health.ok ? (health.failures || 0) : 0
        healthWarnings = health.ok ? (health.warnings || 0) : 0
        backupAvailable = ui.hasBackup === true
        backupAge = ui.backupAge || ""
        blurEnabled = look.blurEnabled === true
        rounding = look.rounding || 0
        inactiveOpacity = look.inactiveOpacity === undefined ? 1.0 : look.inactiveOpacity

        configReadable = env.ok === true && vars.ok === true && look.ok === true
        healthy = configReadable && ui.ok === true && binds.ok === true
        healthChanged(healthy)
        loadError = env.error || vars.error || look.error || ui.error || binds.error || ""

        if (!configReadable) {
            status(loadError || "Configuration could not be read.")
            return
        }
        if (!healthy) {
            status(loadError || "Overview loaded with errors.")
            return
        }
        status("Overview refreshed.")
    }

    Component.onCompleted: load()

    Flickable {
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: contentColumn.implicitHeight + 4
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        ColumnLayout {
            id: contentColumn
            width: parent.width
            spacing: 14

            GlassPanel {
                visible: !root.configReadable
                Layout.fillWidth: true
                Layout.preferredHeight: recoveryColumn.implicitHeight + 36
                darkMode: root.darkMode
                cornerRadius: theme.radiusCard
                color: theme.errorFill
                border.color: theme.errorBorder

                Column {
                    id: recoveryColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 12

                    Text {
                        width: parent.width
                        text: "Configuration needs recovery"
                        color: theme.textPrimary
                        font.family: theme.fontUi
                        font.pixelSize: theme.fontPageTitle
                        font.weight: theme.fontWeightPageTitle
                    }

                    Text {
                        width: parent.width
                        text: root.loadError.length ? root.loadError : "Hyprbind could not read the managed configuration."
                        color: theme.textMuted
                        font.family: theme.fontUi
                        font.pixelSize: theme.fontBody
                        wrapMode: Text.WordWrap
                    }

                    Text {
                        width: parent.width
                        text: root.configPath.length ? root.configPath : "Config path unresolved"
                        color: theme.textPrimary
                        font.family: theme.fontCode
                        font.pixelSize: theme.fontMeta
                        elide: Text.ElideMiddle
                    }

                    Row {
                        spacing: 8
                        GlassButton { text: "Import Bundle"; darkMode: root.darkMode; accent: true; onClicked: root.navigateRequested("Import / Export") }
                        GlassButton { text: "Open Health"; darkMode: root.darkMode; onClicked: root.navigateRequested("Health") }
                        GlassButton { text: "Retry"; darkMode: root.darkMode; onClicked: root.load() }
                    }
                }
            }

            GlassPanel {
                id: hero
                visible: root.configReadable
                Layout.fillWidth: true
                Layout.preferredHeight: root.compactHero ? 238 : 156
                darkMode: root.darkMode
                cornerRadius: theme.radiusCard
                elevated: false

                Item {
                    id: statusBlock
                    x: 18
                    y: 18
                    width: root.compactHero
                        ? hero.width - 36
                        : Math.floor((hero.width - 58) * 0.54)
                    height: root.compactHero ? 82 : hero.height - 36

                    Rectangle {
                        id: statusIcon
                        width: 48
                        height: 48
                        radius: 14
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.healthy ? theme.alpha(theme.accent, 0.075) : theme.dangerFill
                        border.width: 1
                        border.color: root.healthy ? theme.alpha(theme.accent, 0.16) : theme.dangerRim

                        UiIcon {
                            anchors.centerIn: parent
                            width: 22
                            height: 22
                            name: root.healthy ? "check" : "info"
                            darkMode: root.darkMode
                            iconColor: root.healthy ? theme.accent : theme.danger
                            strokeWidth: 1.75
                        }
                    }

                    Column {
                        anchors.left: statusIcon.right
                        anchors.leftMargin: 15
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5

                        Text {
                            width: parent.width
                            text: root.healthy ? "Configuration ready" : "Configuration needs attention"
                            color: theme.textPrimary
                            font.family: theme.fontUi
                            font.pixelSize: theme.fontPageTitle
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: root.healthy
                                ? "Hyprbind is reading the managed configuration cleanly."
                                : "One or more configuration sources could not be read."
                            color: theme.textMuted
                            font.family: theme.fontUi
                            font.pixelSize: theme.fontMeta
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                Rectangle {
                    id: heroDivider
                    x: root.compactHero ? 18 : statusBlock.x + statusBlock.width + 20
                    y: root.compactHero ? 108 : 22
                    width: root.compactHero ? hero.width - 36 : 1
                    height: root.compactHero ? 1 : hero.height - 44
                    color: theme.divider
                }

                Column {
                    id: metaColumn
                    x: root.compactHero ? 18 : heroDivider.x + 19
                    y: root.compactHero ? 121 : 24
                    width: root.compactHero
                        ? hero.width - 36
                        : hero.width - x - 18
                    spacing: 11

                    Item {
                        width: parent.width
                        height: 43

                        Text {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            text: "CONFIG SOURCE"
                            color: theme.textMuted
                            font.family: theme.fontUi
                            font.pixelSize: theme.fontMeta
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.8
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            text: root.configPath.length ? root.configPath : "Config path unresolved"
                            color: theme.textPrimary
                            font.family: theme.fontCode
                            font.pixelSize: theme.fontMeta
                            elide: Text.ElideMiddle
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: theme.divider
                    }

                    Item {
                        width: parent.width
                        height: 43

                        Text {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            text: "RECOVERY"
                            color: theme.textMuted
                            font.family: theme.fontUi
                            font.pixelSize: theme.fontMeta
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.8
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            text: root.backupAvailable
                                ? (root.backupAge.length ? root.backupAge : "Snapshot available")
                                : "No snapshot yet"
                            color: root.backupAvailable ? theme.accent : theme.textMuted
                            font.family: theme.fontUi
                            font.pixelSize: theme.fontMeta
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            RowLayout {
                visible: root.configReadable
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: "AT A GLANCE"
                    color: theme.textMuted
                    font.family: theme.fontUi
                    font.pixelSize: theme.fontMeta
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.0
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: theme.divider
                }
            }

            GridLayout {
                visible: root.configReadable
                Layout.fillWidth: true
                columns: root.metricColumns
                columnSpacing: 14
                rowSpacing: 14

                SummaryCard {
                    Layout.fillWidth: true
                    darkMode: root.darkMode
                    iconName: "keyboard"
                    title: "BINDS"
                    value: root.bindCount.toString()
                    subtitle: root.bindCount === 1 ? "1 managed keybind" : root.bindCount + " managed keybinds"
                    accent: true
                }

                SummaryCard {
                    Layout.fillWidth: true
                    darkMode: root.darkMode
                    iconName: "window"
                    title: "RULES"
                    value: root.ruleCount.toString()
                    subtitle: root.ruleCount === 1 ? "1 window, layer, or workspace rule" : root.ruleCount + " window, layer, and workspace rules"
                }

                SummaryCard {
                    Layout.fillWidth: true
                    darkMode: root.darkMode
                    iconName: "heart"
                    title: "HEALTH"
                    value: root.healthFailures > 0 ? String(root.healthFailures) : (root.healthWarnings > 0 ? String(root.healthWarnings) : "OK")
                    subtitle: root.healthFailures > 0
                        ? (root.healthFailures === 1 ? "1 failing check" : root.healthFailures + " failing checks")
                        : root.healthWarnings > 0
                            ? (root.healthWarnings === 1 ? "1 warning" : root.healthWarnings + " warnings")
                            : "Diagnostics look clear"
                    accent: root.healthFailures === 0
                }

                SummaryCard {
                    Layout.fillWidth: true
                    darkMode: root.darkMode
                    iconName: "document"
                    title: "ENVIRONMENT"
                    value: root.environmentCount.toString()
                    subtitle: root.environmentCount === 1 ? "1 environment variable" : root.environmentCount + " environment variables"
                }

                SummaryCard {
                    Layout.fillWidth: true
                    darkMode: root.darkMode
                    iconName: "braces"
                    title: "VARIABLES"
                    value: root.variableCount.toString()
                    subtitle: root.variableCount === 1 ? "1 reusable config variable" : root.variableCount + " reusable config variables"
                }

                SummaryCard {
                    Layout.fillWidth: true
                    darkMode: root.darkMode
                    iconName: "history"
                    title: "RESTORE POINT"
                    value: root.backupAvailable ? "Ready" : "None"
                    subtitle: root.backupAvailable
                        ? (root.backupAge.length ? root.backupAge : "A managed snapshot is available")
                        : "Created after Hyprbind writes config"
                    accent: root.backupAvailable
                }
            }

            RowLayout {
                visible: root.configReadable
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: "WINDOW FEEL"
                    color: theme.textMuted
                    font.family: theme.fontUi
                    font.pixelSize: theme.fontMeta
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1.0
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: theme.divider
                }
            }

            GlassPanel {
                visible: root.configReadable
                Layout.fillWidth: true
                Layout.preferredHeight: root.width < 640 ? 246 : 112
                darkMode: root.darkMode
                cornerRadius: theme.radiusCard
                elevated: false

                GridLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    columns: root.width < 640 ? 1 : 3
                    columnSpacing: 0
                    rowSpacing: 8

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Text { text: "BLUR"; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta; font.weight: Font.DemiBold; font.letterSpacing: 0.8 }
                        Text { text: root.blurEnabled ? "Enabled" : "Disabled"; color: root.blurEnabled ? theme.accent : theme.textPrimary; font.family: theme.fontUi; font.pixelSize: 18; font.weight: Font.DemiBold }
                        Text { text: "Backdrop blur state"; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Text { text: "ROUNDING"; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta; font.weight: Font.DemiBold; font.letterSpacing: 0.8 }
                        Text { text: root.rounding + " px"; color: theme.textPrimary; font.family: theme.fontUi; font.pixelSize: 18; font.weight: Font.DemiBold }
                        Text { text: "Window corner radius"; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Text { text: "INACTIVE OPACITY"; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta; font.weight: Font.DemiBold; font.letterSpacing: 0.8 }
                        Text { text: Number(root.inactiveOpacity).toFixed(2); color: theme.textPrimary; font.family: theme.fontUi; font.pixelSize: 18; font.weight: Font.DemiBold }
                        Text { text: "Unfocused window opacity"; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta }
                    }
                }
            }
        }
    }
}
