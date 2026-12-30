import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Item {
    id: root

    required property var bridge
    property bool darkMode: true
    property bool hyprlandSelected: true
    property bool waybarSelected: true
    property bool appSelected: true
    property bool viaSelected: true
    property bool systemSelected: true
    property bool confirmingImport: false
    readonly property bool compactLayout: width < 720

    signal status(string message)
    signal imported()

    HyprbindTheme { id: theme; darkMode: root.darkMode }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid bridge response: " + error } }
    }

    function localPath(url) {
        if (url === undefined || url === null)
            return ""
        let value = (typeof url === "object" && url.toString) ? url.toString() : String(url)
        const wrapped = value.match(/^QUrl\((.*)\)$/)
        if (wrapped)
            value = wrapped[1]
        if (value.indexOf("file:") === 0) {
            value = value.replace(/^file:\/\//, "")
            if (value.indexOf("localhost/") === 0)
                value = value.substring(9)
            try { value = decodeURIComponent(value) } catch (error) {}
        }
        return value
    }

    function selectedScopes() {
        const scopes = []
        if (hyprlandSelected) scopes.push("Hyprland")
        if (waybarSelected) scopes.push("Waybar")
        if (appSelected) scopes.push("App preferences")
        if (viaSelected) scopes.push("VIA assets")
        if (systemSelected) scopes.push("Portal config")
        return scopes
    }

    function doExport() {
        exportPath.text = root.localPath(exportPath.text)
        const result = parse(bridge.exportBundle(exportPath.text))
        status(result.ok ? result.message : (result.error || "Export failed."))
    }

    function requestImport() {
        importPath.text = root.localPath(importPath.text)
        if (!importPath.text.trim().length) {
            status("Choose a JSON bundle before importing.")
            return
        }
        if (selectedScopes().length === 0) {
            status("Select at least one import scope.")
            return
        }
        confirmingImport = true
    }

    function doImport() {
        const result = parse(bridge.importBundle(
            importPath.text,
            hyprlandSelected,
            waybarSelected,
            appSelected,
            viaSelected,
            systemSelected
        ))
        confirmingImport = false
        status(result.ok ? result.message : (result.error || "Import failed."))
        if (result.ok) imported()
    }

    FileDialog {
        id: exportDialog
        title: "Export Hyprbind bundle"
        fileMode: FileDialog.SaveFile
        acceptLabel: "Save"
        rejectLabel: "Cancel"
        nameFilters: ["JSON files (*.json)", "All files (*)"]
        defaultSuffix: "json"
        onAccepted: exportPath.text = root.localPath(selectedFile)
    }

    FileDialog {
        id: importDialog
        title: "Import Hyprbind bundle"
        fileMode: FileDialog.OpenFile
        acceptLabel: "Open"
        rejectLabel: "Cancel"
        nameFilters: ["JSON files (*.json)", "All files (*)"]
        onAccepted: {
            importPath.text = root.localPath(selectedFile)
            confirmingImport = false
        }
    }

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        ColumnLayout {
            id: content
            width: parent.width
            spacing: 12

            GlassPanel {
                Layout.fillWidth: true
                implicitHeight: exportColumn.implicitHeight + 36
                darkMode: root.darkMode
                elevated: true

                ColumnLayout {
                    id: exportColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 10

                    Text { text: "EXPORT BUNDLE"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold; font.letterSpacing: 0.7 }
                    Text { Layout.fillWidth: true; text: "Write Hyprland settings, Waybar, app preferences, VIA assets, and supported system config to one JSON bundle."; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11; wrapMode: Text.Wrap }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.compactLayout ? 1 : 3
                        columnSpacing: 8
                        rowSpacing: 8

                        GlassField {
                            id: exportPath
                            Layout.fillWidth: true
                            Layout.columnSpan: root.compactLayout ? 1 : 1
                            text: "~/hyprbinds-export.json"
                            darkMode: root.darkMode
                            placeholderText: "~/hyprbinds-export.json"
                        }
                        GlassButton {
                            Layout.fillWidth: root.compactLayout
                            text: "Browse…"
                            darkMode: root.darkMode
                            onClicked: exportDialog.open()
                        }
                        GlassButton {
                            Layout.fillWidth: root.compactLayout
                            text: "Export"
                            accent: true
                            darkMode: root.darkMode
                            onClicked: root.doExport()
                        }
                    }
                }
            }

            GlassPanel {
                Layout.fillWidth: true
                implicitHeight: importColumn.implicitHeight + 36
                darkMode: root.darkMode
                elevated: false

                ColumnLayout {
                    id: importColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 8

                    Text { text: "IMPORT BUNDLE"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 12; font.weight: Font.DemiBold; font.letterSpacing: 0.7 }
                    Text { Layout.fillWidth: true; text: "Restore selected sections through the existing Rust import path. Managed Hyprland sections are backed up before replacement; unmanaged Lua remains outside Hyprbind markers."; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 11; wrapMode: Text.Wrap }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.compactLayout ? 1 : 2
                        columnSpacing: 8
                        rowSpacing: 8

                        GlassField {
                            id: importPath
                            Layout.fillWidth: true
                            text: "~/hyprbinds-export.json"
                            darkMode: root.darkMode
                            placeholderText: "Path to hyprbinds export JSON"
                        }
                        GlassButton {
                            Layout.fillWidth: root.compactLayout
                            text: "Browse…"
                            darkMode: root.darkMode
                            onClicked: importDialog.open()
                        }
                    }

                    SettingToggle { Layout.fillWidth: true; darkMode: root.darkMode; title: "Hyprland"; subtitle: "Binds, rules, monitors, env, startup, and managed settings"; checked: root.hyprlandSelected; onToggled: checked => root.hyprlandSelected = checked }
                    SettingToggle { Layout.fillWidth: true; darkMode: root.darkMode; title: "Waybar"; subtitle: "Restore exported Waybar configuration"; checked: root.waybarSelected; onToggled: checked => root.waybarSelected = checked }
                    SettingToggle { Layout.fillWidth: true; darkMode: root.darkMode; title: "App preferences"; subtitle: "Theme, developer mode, and Hyprbind preferences"; checked: root.appSelected; onToggled: checked => root.appSelected = checked }
                    SettingToggle { Layout.fillWidth: true; darkMode: root.darkMode; title: "VIA assets"; subtitle: "VIA definitions and RGB presets"; checked: root.viaSelected; onToggled: checked => root.viaSelected = checked }
                    SettingToggle { Layout.fillWidth: true; darkMode: root.darkMode; title: "Portal config"; subtitle: "Supported desktop portal configuration"; checked: root.systemSelected; onToggled: checked => root.systemSelected = checked }

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 42
                        GlassButton {
                            anchors.right: parent.right
                            text: "Import selected"
                            accent: true
                            darkMode: root.darkMode
                            enabled: root.hyprlandSelected || root.waybarSelected || root.appSelected || root.viaSelected || root.systemSelected
                            onClicked: root.requestImport()
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        visible: root.confirmingImport
        anchors.fill: parent
        color: theme.alpha(theme.background, root.darkMode ? 0.48 : 0.24)
        z: 20

        MouseArea { anchors.fill: parent }

        Rectangle {
            width: Math.min(460, parent.width - 32)
            height: confirmColumn.implicitHeight + 36
            anchors.centerIn: parent
            radius: 18
            color: theme.alpha(theme.familyShell, 0.98)
            border.width: 1
            border.color: theme.shellRim

            Column {
                id: confirmColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 10

                Text { text: "Confirm import"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 18; font.weight: Font.DemiBold }
                Text {
                    width: parent.width
                    text: "Apply this bundle to the selected scopes? Managed Hyprland sections are backed up before replacement."
                    color: theme.textSecondary
                    font.family: "Inter"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
                Text {
                    width: parent.width
                    text: "File: " + importPath.text
                    color: theme.alpha(theme.textSecondary, 0.90)
                    font.family: "monospace"
                    font.pixelSize: 11
                    wrapMode: Text.WrapAnywhere
                }
                Text {
                    width: parent.width
                    text: "Scopes: " + root.selectedScopes().join(", ")
                    color: theme.textPrimary
                    font.family: "Inter"
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    GlassButton { text: "Cancel"; darkMode: root.darkMode; onClicked: root.confirmingImport = false }
                    GlassButton { text: "Apply import"; accent: true; darkMode: root.darkMode; onClicked: root.doImport() }
                }
            }
        }
    }
}
