import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: root

    property bool darkMode: true
    property string title: "Dialog"
    property string bodyText: ""
    property string cancelText: "Cancel"
    property string primaryText: "Continue"
    property string secondaryText: ""
    property bool danger: false
    property bool primaryEnabled: true
    property bool showFooter: true
    default property alias body: bodyColumn.data

    property bool closingFromAccept: false

    signal accepted()
    signal rejected()
    signal secondaryClicked()

    HyprbindTheme { id: theme; darkMode: root.darkMode }

    readonly property real hostWidth: parent ? parent.width : 560
    readonly property real hostHeight: parent ? parent.height : 440

    modal: true
    focus: true
    padding: 0
    closePolicy: Popup.CloseOnEscape
    width: Math.min(560, Math.max(280, hostWidth - 32))
    height: Math.min(Math.max(220, bodyFlick.contentHeight + footerBar.height + headerBar.height + 36), Math.max(240, hostHeight - 32))
    x: Math.round((hostWidth - width) / 2)
    y: Math.round((hostHeight - height) / 2)

    Overlay.modal: Rectangle { color: theme.alpha(theme.background, root.darkMode ? 0.52 : 0.28) }

    background: Rectangle {
        radius: theme.radiusDialog
        color: theme.surfaceOverlay
        border.width: 1
        border.color: theme.hairline
    }

    function submit() {
        if (!root.primaryEnabled)
            return
        root.closingFromAccept = true
        root.accepted()
        root.close()
    }

    onOpened: {
        root.forceActiveFocus()
        if (primaryButton.visible)
            primaryButton.forceActiveFocus()
        else
            cancelButton.forceActiveFocus()
    }

    onClosed: {
        if (!root.closingFromAccept)
            root.rejected()
        root.closingFromAccept = false
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            root.close()
            event.accepted = true
        }
        Keys.onReturnPressed: {
            root.submit()
            event.accepted = true
        }
        Keys.onEnterPressed: {
            root.submit()
            event.accepted = true
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        Item {
            id: headerBar
            Layout.fillWidth: true
            Layout.preferredHeight: titleText.implicitHeight

            Text {
                id: titleText
                width: parent.width
                text: root.title
                color: theme.textPrimary
                font.family: theme.fontUi
                font.pixelSize: theme.fontPageTitle
                font.weight: theme.fontWeightPageTitle
                wrapMode: Text.WordWrap
            }
        }

        Flickable {
            id: bodyFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: bodyColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            Column {
                id: bodyColumn
                width: bodyFlick.width
                spacing: 10

                Text {
                    visible: root.bodyText.length > 0
                    width: parent.width
                    text: root.bodyText
                    color: theme.textSecondary
                    font.family: theme.fontUi
                    font.pixelSize: theme.fontBody
                    wrapMode: Text.WordWrap
                }
            }
        }

        RowLayout {
            id: footerBar
            visible: root.showFooter
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? theme.heightControl : 0
            spacing: 8

            Item { Layout.fillWidth: true }

            GlassButton {
                id: cancelButton
                visible: root.cancelText.length > 0
                text: root.cancelText
                darkMode: root.darkMode
                implicitHeight: theme.heightControl
                onClicked: root.close()
                KeyNavigation.right: secondaryButton.visible ? secondaryButton : primaryButton
            }

            GlassButton {
                id: secondaryButton
                visible: root.secondaryText.length > 0
                text: root.secondaryText
                darkMode: root.darkMode
                implicitHeight: theme.heightControl
                onClicked: {
                    root.secondaryClicked()
                    root.close()
                }
                KeyNavigation.left: cancelButton
                KeyNavigation.right: primaryButton
            }

            GlassButton {
                id: primaryButton
                visible: root.primaryText.length > 0
                text: root.primaryText
                darkMode: root.darkMode
                accent: !root.danger
                danger: root.danger
                enabled: root.primaryEnabled
                implicitHeight: theme.heightControl
                onClicked: root.submit()
                KeyNavigation.left: secondaryButton.visible ? secondaryButton : cancelButton
            }
        }
    }
}
