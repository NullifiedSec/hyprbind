import QtQuick

Rectangle {
    id: root

    property bool darkMode: true
    property string label: "Option"
    property bool checked: false

    signal toggled(bool checked)

    HyprbindTheme { id: theme; darkMode: root.darkMode }

    implicitWidth: chipLabel.implicitWidth + 22
    implicitHeight: 28
    radius: 10
    color: root.checked ? theme.alpha(theme.accent, 0.16) : theme.controlFill
    border.width: 1
    border.color: root.checked ? theme.alpha(theme.accent, 0.30) : theme.controlRim

    Text {
        id: chipLabel
        anchors.centerIn: parent
        text: root.label
        color: root.checked ? theme.textPrimary : theme.alpha(theme.textSecondary, 0.88)
        font.family: "Inter"
        font.pixelSize: 11
        font.weight: root.checked ? Font.DemiBold : Font.Normal
    }

    HoverHandler { id: hover }
    TapHandler { onTapped: root.toggled(!root.checked) }

    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: 140 } }
}
