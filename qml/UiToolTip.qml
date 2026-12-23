import QtQuick
import QtQuick.Controls
import QtQuick.Templates as T

T.ToolTip {
    id: control

    property bool darkMode: true

    HyprbindTheme { id: theme; darkMode: control.darkMode }

    delay: 450
    timeout: 4000
    padding: 8
    margins: 6

    contentItem: Text {
        text: control.text
        color: theme.textPrimary
        font.family: theme.fontUi
        font.pixelSize: theme.fontMeta
        font.weight: theme.fontWeightMeta
        wrapMode: Text.Wrap
    }

    background: Rectangle {
        implicitWidth: 48
        implicitHeight: 24
        radius: theme.radiusChip
        color: theme.surfaceOverlay
        border.width: 1
        border.color: theme.hairline
    }
}
