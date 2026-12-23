import QtQuick

GlassPanel {
    id: root

    property bool healthy: true
    property string message: "Ready."
    property string tone: "info"
    property bool sticky: false

    signal dismissed()

    HyprbindTheme { id: theme; darkMode: root.darkMode }

    height: theme.heightStatusBar
    cornerRadius: theme.radiusCard
    elevated: false
    color: root.tone === "error" ? theme.errorFill
        : root.tone === "warning" ? theme.warningFill
        : root.tone === "success" ? theme.successFill
        : theme.surfaceCard
    border.color: root.tone === "error" ? theme.errorBorder
        : root.tone === "warning" ? theme.warningBorder
        : root.tone === "success" ? theme.successBorder
        : theme.hairline

    UiIcon {
        anchors.left: parent.left
        anchors.leftMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        width: 18
        height: 18
        name: "info"
        darkMode: root.darkMode
        iconColor: root.tone === "error" ? theme.error
            : root.tone === "warning" ? theme.warning
            : root.tone === "success" ? theme.success
            : (root.healthy ? theme.textPrimary : theme.error)
    }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 45
        anchors.right: parent.right
        anchors.rightMargin: root.sticky ? 36 : 16
        anchors.verticalCenter: parent.verticalCenter
        text: root.message
        color: theme.textMuted
        font.family: theme.fontUi
        font.pixelSize: theme.fontMeta
        elide: Text.ElideRight
    }

    Text {
        visible: root.sticky
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: "Dismiss"
        color: theme.accent
        font.family: theme.fontUi
        font.pixelSize: theme.fontMeta
        font.weight: Font.Medium
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.sticky
        cursorShape: Qt.PointingHandCursor
        onClicked: root.dismissed()
    }
}
