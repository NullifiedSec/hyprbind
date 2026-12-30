import QtQuick

Column {
    id: root

    property bool darkMode: true
    property string label: ""
    property string placeholderText: ""
    property string value: ""
    property alias text: field.text
    property bool numeric: false

    signal edited(string text)

    HyprbindTheme { id: theme; darkMode: root.darkMode }

    width: parent ? parent.width : 240
    spacing: 5

    onValueChanged: {
        if (!field.activeFocus && field.text !== value)
            field.text = value
    }

    Component.onCompleted: field.text = value

    Text {
        width: parent.width
        text: root.label
        color: theme.alpha(theme.textSecondary, 0.78)
        font.family: "Inter"
        font.pixelSize: 10
        font.weight: Font.DemiBold
        font.letterSpacing: 0.4
        elide: Text.ElideRight
    }

    GlassField {
        id: field
        width: parent.width
        darkMode: root.darkMode
        placeholderText: root.placeholderText
        onTextEdited: root.edited(text)
        onActiveFocusChanged: {
            if (!activeFocus && text !== root.value)
                text = root.value
        }
    }
}
