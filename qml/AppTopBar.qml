import QtQuick
import QtQuick.Controls
import QtQuick.Window
import dev.hyprbinds.ui

Rectangle {
    id: root

    required property var appWindow
    property bool darkMode: true
    property bool livePreviewEnabled: false
    property bool backupAvailable: false
    property string backupAge: ""
    property bool compositorMaximized: false

    signal toggleThemeRequested()
    signal toggleLivePreviewRequested()
    signal restoreRequested()
    signal reloadRequested()
    signal finderRequested()

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    WindowControlBridge { id: windowBridge }

    readonly property bool showTagline: width >= 1180
    readonly property bool showActionLabels: width >= 1010
    readonly property bool compact: width < 880

    height: theme.heightTopBar
    color: theme.toolbarFill

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, message: String(error) } }
    }

    function toggleMaximize() {
        const result = parse(windowBridge.toggleMaximize())
        if (result.ok) {
            compositorMaximized = !compositorMaximized
            return
        }

        if (appWindow.visibility === Window.Maximized || compositorMaximized) {
            appWindow.showNormal()
            compositorMaximized = false
        } else {
            appWindow.showMaximized()
            compositorMaximized = true
        }
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: theme.divider
    }

    MouseArea {
        z: 0
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onPressed: root.appWindow.startSystemMove()
        onDoubleClicked: root.toggleMaximize()
    }

    Row {
        id: brandRow
        z: 2
        anchors.left: parent.left
        anchors.leftMargin: root.compact ? 12 : 16
        anchors.right: actionRow.left
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12
        clip: true

        Text {
            text: "Hyprbind"
            color: theme.textPrimary
            font.family: theme.fontUi
            font.pixelSize: theme.fontSection
            font.weight: Font.DemiBold
        }

        Rectangle {
            visible: root.showTagline
            width: 1
            height: 20
            color: theme.divider
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            visible: root.showTagline
            text: "Configure. Bind. Customize."
            color: theme.textMuted
            font.family: theme.fontUi
            font.pixelSize: theme.fontLabel
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Row {
        id: actionRow
        z: 3
        anchors.right: windowControls.left
        anchors.rightMargin: root.compact ? 8 : 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.compact ? 4 : 6

        IconButton {
            iconName: "search"
            tooltip: "Find settings · Ctrl+K"
            darkMode: root.darkMode
            implicitWidth: 34
            implicitHeight: 34
            onClicked: root.finderRequested()
        }

        Button {
            id: themeButton
            implicitWidth: root.showActionLabels ? 122 : 36
            implicitHeight: 34
            padding: 0
            flat: true
            hoverEnabled: true

            contentItem: Item {
                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    UiIcon {
                        width: 17
                        height: 17
                        name: root.darkMode ? "moon" : "sun"
                        darkMode: root.darkMode
                        iconColor: themeButton.hovered ? theme.accent : theme.textPrimary
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        visible: root.showActionLabels
                        text: root.darkMode ? "Dark mode" : "Light mode"
                        color: theme.textPrimary
                        font.family: theme.fontUi
                        font.pixelSize: theme.fontLabel
                        font.weight: Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            background: Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: theme.radiusControl
                color: themeButton.pressed
                    ? theme.controlPressed
                    : themeButton.hovered
                        ? theme.controlHover
                        : "transparent"
            }

            onClicked: root.toggleThemeRequested()
            UiToolTip {
                visible: themeButton.hovered && !root.showActionLabels
                delay: 450
                text: root.darkMode ? "Switch to light theme" : "Switch to dark theme"
                darkMode: root.darkMode
            }
        }

        Button {
            id: livePreviewButton
            implicitWidth: root.showActionLabels ? 136 : 36
            implicitHeight: 34
            padding: 0
            flat: true
            hoverEnabled: true

            contentItem: Item {
                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    UiIcon {
                        width: 17
                        height: 17
                        name: "realtime"
                        darkMode: root.darkMode
                        iconColor: root.livePreviewEnabled ? theme.accent : theme.textMuted
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        visible: root.showActionLabels
                        text: "Live preview"
                        color: root.livePreviewEnabled ? theme.textPrimary : theme.textMuted
                        font.family: theme.fontUi
                        font.pixelSize: theme.fontLabel
                        font.weight: root.livePreviewEnabled ? Font.Medium : Font.Normal
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            background: Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: theme.radiusControl
                color: livePreviewButton.pressed
                    ? theme.controlPressed
                    : livePreviewButton.hovered
                        ? theme.controlHover
                        : "transparent"
            }

            onClicked: root.toggleLivePreviewRequested()
            UiToolTip {
                visible: livePreviewButton.hovered && !root.showActionLabels
                delay: 450
                text: root.livePreviewEnabled ? "Disable Look & Feel live preview" : "Enable Look & Feel live preview"
                darkMode: root.darkMode
            }
        }

        Rectangle { width: 1; height: 20; color: theme.divider; anchors.verticalCenter: parent.verticalCenter }

        IconButton {
            iconName: "history"
            tooltip: root.backupAvailable ? (root.backupAge.length ? "Restore latest snapshot · " + root.backupAge : "Restore latest snapshot") : "No snapshot available"
            darkMode: root.darkMode
            implicitWidth: 34
            implicitHeight: 34
            enabled: root.backupAvailable
            onClicked: root.restoreRequested()
        }

        IconButton {
            iconName: "reload"
            tooltip: "Reload current page"
            darkMode: root.darkMode
            implicitWidth: 34
            implicitHeight: 34
            onClicked: root.reloadRequested()
        }
    }

    Row {
        id: windowControls
        z: 4
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Repeater {
            model: [
                { icon: "minimize", tip: "Minimize" },
                { icon: "maximize", tip: "Maximize" },
                { icon: "close", tip: "Close" }
            ]

            delegate: Button {
                id: windowButton
                required property var modelData
                readonly property bool isClose: modelData.icon === "close"
                readonly property bool isMaximize: modelData.icon === "maximize"
                readonly property bool isRestoring: isMaximize && (root.compositorMaximized || root.appWindow.visibility === Window.Maximized)
                readonly property string effectiveIcon: isRestoring ? "restore-window" : modelData.icon
                readonly property string effectiveTip: isRestoring ? "Restore" : modelData.tip

                implicitWidth: root.compact ? 34 : 36
                implicitHeight: 34
                padding: 0
                flat: true
                hoverEnabled: true

                contentItem: Item {
                    UiIcon {
                        anchors.centerIn: parent
                        width: 15
                        height: 15
                        name: windowButton.effectiveIcon
                        darkMode: root.darkMode
                        strokeWidth: 1.30
                        iconColor: windowButton.isClose && windowButton.hovered ? theme.error : windowButton.hovered ? theme.textPrimary : theme.textMuted
                    }
                }

                background: Rectangle {
                    radius: 9
                    color: windowButton.isClose && windowButton.hovered
                        ? theme.errorFill
                        : windowButton.pressed ? theme.controlPressed : windowButton.hovered ? theme.hoverFill : "transparent"
                    border.width: windowButton.hovered && !windowButton.isClose ? 1 : 0
                    border.color: theme.controlRim
                }

                onClicked: {
                    if (modelData.icon === "minimize") root.appWindow.showMinimized()
                    else if (modelData.icon === "maximize") root.toggleMaximize()
                    else root.appWindow.close()
                }

                UiToolTip {
                    visible: windowButton.hovered
                    delay: 450
                    text: windowButton.effectiveTip
                    darkMode: root.darkMode
                }
            }
        }
    }
}
