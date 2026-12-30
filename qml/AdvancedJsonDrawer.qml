import QtQuick

Column {
    id: root

    property bool darkMode: true
    property bool expanded: false
    property string hint: "Power users can edit the typed JSON directly. Structured fields stay in sync."
    property alias text: jsonArea.text
    property int areaHeight: 140

    signal edited()

    HyprbindTheme { id: theme; darkMode: root.darkMode }

    width: parent ? parent.width : 320
    spacing: 8

    Item {
        width: parent.width
        height: 28

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "Advanced JSON"
            color: theme.alpha(theme.textSecondary, 0.78)
            font.family: "Inter"
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }

        GlassButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.expanded ? "Hide" : "Show"
            darkMode: root.darkMode
            onClicked: root.expanded = !root.expanded
        }
    }

    Text {
        visible: root.expanded
        width: parent.width
        text: root.hint
        color: theme.alpha(theme.textSecondary, 0.70)
        font.family: "Inter"
        font.pixelSize: 10
        wrapMode: Text.WordWrap
    }

    GlassTextArea {
        id: jsonArea
        visible: root.expanded
        width: parent.width
        height: root.areaHeight
        darkMode: root.darkMode
        placeholderText: "{\n  \n}"
        onTextChanged: {
            if (root.expanded)
                root.edited()
        }
    }
}
