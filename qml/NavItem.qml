import QtQuick
import QtQuick.Controls

Item {
    id: control

    property string text: ""
    property string iconName: "document"
    property bool selected: false
    property bool darkMode: true
    property bool compact: false
    property bool keyboardFocus: false

    signal clicked()

    implicitHeight: 34
    activeFocusOnTab: true

    HoverHandler { id: hover }
    TapHandler {
        enabled: !control.selected
        acceptedButtons: Qt.LeftButton
        onTapped: control.clicked()
    }

    Keys.onReturnPressed: control.clicked()
    Keys.onEnterPressed: control.clicked()
    Keys.onSpacePressed: control.clicked()

    onActiveFocusChanged: {
        control.keyboardFocus = activeFocus && (
            focusReason === Qt.TabFocusReason
            || focusReason === Qt.BacktabFocusReason
            || focusReason === Qt.ShortcutFocusReason
            || focusReason === Qt.OtherFocusReason
        )
    }

    HyprbindTheme { id: theme; darkMode: control.darkMode }

    Rectangle {
        anchors.fill: parent
        radius: theme.radiusControl
        antialiasing: true
        visible: control.selected
        color: theme.selectedFill
    }

    Rectangle {
        anchors.fill: parent
        radius: theme.radiusControl
        antialiasing: true
        visible: !control.selected && hover.hovered
        color: theme.hoverFill
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -theme.focusRingOffset
        radius: theme.radiusControl + 2
        color: "transparent"
        border.width: theme.focusRingWidth
        border.color: theme.focusRing
        visible: control.keyboardFocus
    }

    Item {
        id: content
        anchors.fill: parent
        anchors.leftMargin: control.compact ? 0 : 11
        anchors.rightMargin: control.compact ? 0 : 11
        clip: true

        Item {
            id: iconSlot
            width: 20
            height: 20
            x: control.compact ? Math.round((content.width - width) / 2) : 0
            y: Math.round((content.height - height) / 2)

            UiIcon {
                anchors.centerIn: parent
                width: 18
                height: 18
                name: control.iconName
                darkMode: control.darkMode
                iconColor: control.selected
                    ? theme.accent
                    : hover.hovered
                        ? theme.textPrimary
                        : theme.textMuted
            }
        }

        Text {
            visible: !control.compact
            anchors.left: iconSlot.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: control.text
            color: control.selected ? theme.textPrimary : theme.textPrimary
            font.family: theme.fontUi
            font.pixelSize: theme.fontBody
            font.weight: control.selected ? Font.Medium : Font.Normal
            elide: Text.ElideRight
        }
    }

    UiToolTip {
        visible: control.compact && hover.hovered
        delay: 450
        text: control.text
        darkMode: control.darkMode
    }
}
