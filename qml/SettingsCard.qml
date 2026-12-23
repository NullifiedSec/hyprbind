import QtQuick

GlassPanel {
    id: root
    property string title: "Section"
    default property alias rows: rowColumn.data

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    elevated: false
    cornerRadius: 12
    implicitHeight: contentColumn.implicitHeight + 30

    Column {
        id: contentColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 15
        spacing: 4

        Text {
            text: root.title
            color: theme.textMuted
            font.family: theme.fontUi
            font.pixelSize: theme.fontMeta
            font.weight: Font.DemiBold
            font.letterSpacing: 1.0
        }

        Column {
            id: rowColumn
            width: parent.width
            spacing: 0
        }
    }
}
