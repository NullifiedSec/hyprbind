import QtQuick
import QtQuick.Controls

Rectangle {
    id: root

    property bool darkMode: true
    property bool developerMode: false
    property string currentPage: "Overview"
    readonly property bool compact: width < 110
    signal pageSelected(string page)

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    color: theme.sidebarFill

    Rectangle {
        width: 1
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        color: theme.divider
    }

    GlassField {
        id: navSearch
        visible: !root.compact
        anchors.top: parent.top
        anchors.topMargin: 12
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        implicitHeight: theme.heightSearch
        placeholderText: "Search settings..."
        leftPadding: 38
        darkMode: root.darkMode

        UiIcon {
            width: 17
            height: 17
            name: "search"
            darkMode: root.darkMode
            anchors.left: parent.left
            anchors.leftMargin: 13
            anchors.verticalCenter: parent.verticalCenter
            iconColor: theme.textMuted
        }

        Text {
            visible: root.width >= 224
            text: "Ctrl K"
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            color: theme.textMuted
            font.family: theme.fontCode
            font.pixelSize: theme.fontMeta
        }
    }

    Flickable {
        id: navFlick
        anchors.top: root.compact ? parent.top : navSearch.bottom
        anchors.topMargin: root.compact ? 8 : 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        clip: true
        contentHeight: navColumn.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: root.compact ? ScrollBar.AlwaysOff : ScrollBar.AsNeeded }

        Column {
            id: navColumn
            width: navFlick.width
            spacing: root.compact ? 2 : 2

            Repeater {
                model: [
                    { title: "START HERE", items: [
                        { name: "Overview" }
                    ]},
                    { title: "KEYBOARD & CONFIG", items: [
                        { name: "Binds" },
                        { name: "Variables" },
                        { name: "Environment" },
                        { name: "Submaps" },
                        { name: "Startup" }
                    ]},
                    { title: "RULES", items: [
                        { name: "Window rules" },
                        { name: "Workspace rules" },
                        { name: "Layer rules" }
                    ]},
                    { title: "APPEARANCE & INPUT", items: [
                        { name: "Look & Feel" },
                        { name: "Config" },
                        { name: "Monitors" },
                        { name: "Devices" },
                        { name: "Animations" },
                        { name: "Curves" },
                        { name: "Gestures" }
                    ]},
                    { title: "SYSTEM", items: [
                        { name: "Health" },
                        { name: "Logs" },
                        { name: "Import / Export" },
                        { name: "Developer tools" }
                    ]}
                ]

                delegate: Column {
                    id: groupColumn
                    width: navColumn.width
                    property var groupData: modelData
                    spacing: root.compact ? 2 : 2

                    Item { width: 1; height: index === 0 ? 2 : (root.compact ? 6 : 6) }

                    Rectangle {
                        visible: root.compact && index > 0
                        width: 28
                        height: 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: theme.divider
                    }

                    Text {
                        visible: !root.compact
                        text: groupColumn.groupData.title
                        color: theme.textMuted
                        font.family: theme.fontUi
                        font.pixelSize: theme.fontMeta
                        font.weight: Font.DemiBold
                        font.letterSpacing: 1.15
                        leftPadding: 20
                        height: visible ? 18 : 0
                        verticalAlignment: Text.AlignVCenter
                    }

                    Repeater {
                        model: groupColumn.groupData.items
                        delegate: NavItem {
                            property var itemData: modelData
                            width: root.compact ? 48 : groupColumn.width - 24
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: itemData.name
                            iconName: theme.pageIcon(itemData.name)
                            darkMode: root.darkMode
                            compact: root.compact
                            selected: root.currentPage === itemData.name
                            visible: (itemData.name !== "Developer tools" || root.developerMode)
                                && (root.compact || !navSearch.text || itemData.name.toLowerCase().indexOf(navSearch.text.toLowerCase()) >= 0)
                            height: visible ? implicitHeight : 0
                            onClicked: {
                                if (root.currentPage !== itemData.name)
                                    root.pageSelected(itemData.name)
                            }
                        }
                    }
                }
            }
        }
    }
}
