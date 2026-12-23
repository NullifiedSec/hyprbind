import QtQuick
import QtQuick.Controls
import dev.hyprbinds.ui

Item {
    id: root

    property bool darkMode: true
    property var allEntries: []
    property var availableTags: []
    property string severityFilter: "ALL"
    property string tagFilter: ""
    property int expandedId: -1
    property string loadError: ""
    readonly property bool compactToolbar: width < 900

    signal status(string message)
    signal healthChanged(bool healthy)

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    LogsBridge { id: logsBridge }
    ListModel { id: logModel }

    TextEdit {
        id: clipboardHelper
        visible: false
        width: 0
        height: 0
    }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid logs response: " + error } }
    }

    function load() {
        const payload = parse(logsBridge.snapshot())
        loadError = payload.ok ? "" : (payload.error || "Could not read the user journal.")
        allEntries = payload.entries || []
        availableTags = payload.tags || []
        if (tagFilter.length && availableTags.indexOf(tagFilter) < 0)
            tagFilter = ""
        healthChanged(payload.ok === true)
        status(payload.ok
            ? "Loaded " + allEntries.length + " recent journal entries."
            : loadError)
        rebuildModel()
    }

    function severityMatches(severity) {
        if (severityFilter === "ALL") return true
        if (severityFilter === "ERRORS")
            return severity === "EMERG" || severity === "ALERT" || severity === "CRIT" || severity === "ERROR"
        if (severityFilter === "WARN") return severity === "WARN"
        if (severityFilter === "INFO") return severity === "NOTE" || severity === "INFO"
        if (severityFilter === "DEBUG") return severity === "DEBUG"
        return true
    }

    function tagMatches(item) {
        if (!tagFilter.length) return true
        const tags = item.tags || []
        for (let i = 0; i < tags.length; ++i) {
            if (String(tags[i]) === tagFilter)
                return true
        }
        return item.identifier === tagFilter || item.unit === tagFilter
    }

    function rebuildModel() {
        const query = searchField.text.trim().toLowerCase()
        logModel.clear()
        for (let i = 0; i < allEntries.length; ++i) {
            const item = allEntries[i]
            const tags = (item.tags || []).join(" ")
            const haystack = (item.message + " " + item.identifier + " " + item.unit + " " + item.severity + " " + tags).toLowerCase()
            if (severityMatches(item.severity) && tagMatches(item) && (!query || haystack.indexOf(query) >= 0)) {
                logModel.append({
                    entryId: item.id,
                    timestamp: item.timestamp,
                    severity: item.severity,
                    message: item.message,
                    identifier: item.identifier,
                    unit: item.unit
                })
            }
        }
    }

    function severityColor(severity) {
        if (severity === "EMERG" || severity === "ALERT" || severity === "CRIT" || severity === "ERROR")
            return root.darkMode ? "#e39b96" : "#a84843"
        if (severity === "WARN")
            return root.darkMode ? "#e6bd79" : "#98651d"
        if (severity === "DEBUG")
            return theme.alpha(theme.textSecondary, 0.62)
        return theme.accent
    }

    function copyMessage(message) {
        clipboardHelper.text = message
        clipboardHelper.selectAll()
        clipboardHelper.copy()
        status("Copied log message.")
    }

    Component.onCompleted: load()

    Item {
        id: toolbar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.compactToolbar ? 132 : 86

        Row {
            id: filterRow
            spacing: 6
            y: root.compactToolbar ? 49 : 0
            x: root.compactToolbar ? 0 : Math.max(0, toolbar.width - width)

            Repeater {
                model: [
                    { label: "All", value: "ALL" },
                    { label: "Errors", value: "ERRORS" },
                    { label: "Warnings", value: "WARN" },
                    { label: "Info", value: "INFO" },
                    { label: "Debug", value: "DEBUG" }
                ]
                delegate: GlassButton {
                    required property var modelData
                    text: modelData.label
                    darkMode: root.darkMode
                    accent: root.severityFilter === modelData.value
                    onClicked: {
                        root.severityFilter = modelData.value
                        root.rebuildModel()
                    }
                }
            }
        }

        GlassField {
            id: searchField
            x: 0
            y: 0
            width: root.compactToolbar
                ? toolbar.width
                : Math.max(220, filterRow.x - 10)
            implicitHeight: 42
            darkMode: root.darkMode
            placeholderText: "Search recent logs..."
            leftPadding: 40
            onTextChanged: root.rebuildModel()

            UiIcon {
                width: 16
                height: 16
                name: "search"
                anchors.left: parent.left
                anchors.leftMargin: 13
                anchors.verticalCenter: parent.verticalCenter
                iconColor: theme.textSecondary
            }
        }

        Flickable {
            id: tagFlick
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: root.compactToolbar ? 92 : 48
            height: 34
            contentWidth: tagRow.width
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            Row {
                id: tagRow
                spacing: 6

                GlassButton {
                    text: "All tags"
                    darkMode: root.darkMode
                    accent: root.tagFilter.length === 0
                    onClicked: {
                        root.tagFilter = ""
                        root.rebuildModel()
                    }
                }

                Repeater {
                    model: root.availableTags
                    delegate: GlassButton {
                        required property string modelData
                        text: modelData
                        darkMode: root.darkMode
                        accent: root.tagFilter === modelData
                        onClicked: {
                            root.tagFilter = modelData
                            root.rebuildModel()
                        }
                    }
                }
            }
        }
    }

    ListView {
        id: logList
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: toolbar.bottom
        anchors.bottom: parent.bottom
        anchors.topMargin: 7
        clip: true
        model: logModel
        spacing: 3
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        delegate: Rectangle {
            id: row
            required property int entryId
            required property string timestamp
            required property string severity
            required property string message
            required property string identifier
            required property string unit
            readonly property bool expanded: root.expandedId === entryId

            width: logList.width
            height: expanded ? Math.max(root.width < 620 ? 86 : 72, rowBody.implicitHeight + 22) : (root.width < 620 ? 86 : 72)
            radius: 10
            color: hoverHandler.hovered || expanded ? theme.hoverFill : "transparent"

            HoverHandler { id: hoverHandler }
            TapHandler {
                onTapped: root.expandedId = row.expanded ? -1 : entryId
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                height: 1
                color: theme.divider
            }

            Column {
                id: rowBody
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 13
                anchors.rightMargin: 13
                anchors.topMargin: 11
                spacing: 7

                Item {
                    width: parent.width
                    height: 23

                    Rectangle {
                        id: severityBadge
                        width: severityText.implicitWidth + 16
                        height: 23
                        radius: 8
                        anchors.left: parent.left
                        color: theme.alpha(root.severityColor(severity), 0.08)
                        border.width: 1
                        border.color: theme.alpha(root.severityColor(severity), 0.18)

                        Text {
                            id: severityText
                            anchors.centerIn: parent
                            text: severity
                            color: root.severityColor(severity)
                            font.family: "Inter"
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                        }
                    }

                    Text {
                        id: timestampText
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: timestamp
                        color: theme.alpha(theme.textSecondary, 0.52)
                        font.family: "monospace"
                        font.pixelSize: 9
                    }

                    Text {
                        anchors.left: severityBadge.right
                        anchors.leftMargin: 9
                        anchors.right: timestampText.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: identifier.length ? identifier : (unit.length ? unit : "journal")
                        color: theme.alpha(theme.textPrimary, 0.78)
                        font.family: "Inter"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }

                Text {
                    width: parent.width
                    text: message
                    color: theme.alpha(theme.textSecondary, 0.88)
                    font.family: "Inter"
                    font.pixelSize: 11
                    elide: row.expanded ? Text.ElideNone : Text.ElideRight
                    maximumLineCount: row.expanded ? 64 : (root.width < 620 ? 2 : 1)
                    wrapMode: row.expanded || root.width < 620 ? Text.WordWrap : Text.NoWrap
                }

                Row {
                    visible: row.expanded
                    spacing: 8
                    GlassButton {
                        text: "Copy message"
                        darkMode: root.darkMode
                        onClicked: root.copyMessage(message)
                    }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 36, 460)
            spacing: 10
            visible: logModel.count === 0

            UiIcon {
                width: 28
                height: 28
                anchors.horizontalCenter: parent.horizontalCenter
                name: "logs"
                iconColor: theme.alpha(theme.textSecondary, 0.66)
            }
            Text {
                text: root.loadError.length ? "Logs are unavailable" : "No logs match this filter"
                color: theme.textPrimary
                font.family: "Inter"
                font.pixelSize: 16
                font.weight: Font.Medium
                anchors.horizontalCenter: parent.horizontalCenter
            }
            Text {
                visible: root.loadError.length > 0
                width: parent.width
                text: root.loadError
                color: theme.textSecondary
                font.family: "Inter"
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}
