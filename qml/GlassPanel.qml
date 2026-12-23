import QtQuick

Rectangle {
    id: panel
    property bool darkMode: true
    property bool elevated: false
    property color tint: "#37d5e9"
    property real cornerRadius: 12

    HyprbindTheme { id: theme; darkMode: panel.darkMode }

    color: elevated ? theme.surfaceCard : theme.surfacePanel
    radius: cornerRadius
    border.width: 1
    border.color: theme.hairline
    antialiasing: true
    clip: true
}
