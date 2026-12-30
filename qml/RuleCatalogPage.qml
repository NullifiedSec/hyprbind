import QtQuick
import QtQuick.Controls
import dev.hyprbinds.ui

Item {
    id: root

    required property string kind
    property bool darkMode: true
    property var allItems: []
    property int selectedId: -1
    property string configPath: ""
    readonly property bool compactToolbar: width < 700
    readonly property bool layerMode: kind === "layer_rules"

    signal status(string message)
    signal configResolved(string path)
    signal healthChanged(bool healthy)

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    CatalogBridge { id: catalog }
    ListModel { id: model }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid Rust bridge response: " + error } }
    }

    function selectedItem() {
        for (let i = 0; i < allItems.length; ++i)
            if (allItems[i].entryId === selectedId) return allItems[i]
        return null
    }

    function load() {
        const payload = parse(catalog.snapshot(kind))
        allItems = payload.items || []
        configPath = payload.configPath || ""
        configResolved(configPath)
        healthChanged(payload.ok === true)
        if (!payload.ok) status(payload.error || "Could not load rules.")
        else if (payload.warning) status(payload.warning)
        else status((layerMode ? "Layer" : "Window") + " rules loaded from config.")
        if (selectedId >= 0 && !selectedItem()) selectedId = -1
        rebuildModel()
    }

    function rebuildModel() {
        const q = searchField.text.trim().toLowerCase()
        model.clear()
        for (let i = 0; i < allItems.length; ++i) {
            const item = allItems[i]
            const haystack = (item.displayName + " " + item.matchLabel + " " + item.effectsLabel + " " + item.sourceLabel).toLowerCase()
            if (!q || haystack.indexOf(q) >= 0) model.append(item)
        }
    }

    function openEditor(item) {
        editor.openFor(item)
    }

    function deleteSelected() {
        if (selectedId < 0) return
        const payload = parse(catalog.deleteItem(kind, selectedId))
        if (!payload.ok) { status(payload.error || "Delete failed."); return }
        selectedId = -1
        load()
        status(payload.message || "Rule deleted.")
    }

    Component.onCompleted: load()

    Item {
        id: toolbar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.compactToolbar ? 96 : 52

        GlassField {
            id: searchField
            anchors.left: parent.left
            anchors.right: root.compactToolbar ? parent.right : actions.left
            anchors.rightMargin: root.compactToolbar ? 0 : 12
            anchors.top: parent.top
            anchors.topMargin: 4
            implicitHeight: 43
            darkMode: root.darkMode
            placeholderText: root.layerMode ? "Filter layer rules..." : "Filter window rules..."
            leftPadding: 42
            onTextChanged: root.rebuildModel()
            UiIcon { width: 17; height: 17; name: "search"; anchors.left: parent.left; anchors.leftMargin: 14; anchors.verticalCenter: parent.verticalCenter; iconColor: theme.textSecondary }
        }

        Row {
            id: actions
            anchors.right: parent.right
            anchors.top: root.compactToolbar ? searchField.bottom : parent.top
            anchors.topMargin: root.compactToolbar ? 7 : 4
            spacing: 7
            IconButton { iconName: "plus"; tooltip: "Add rule"; darkMode: root.darkMode; accent: true; onClicked: root.openEditor(null) }
            IconButton { iconName: "edit"; tooltip: "Edit selected rule"; darkMode: root.darkMode; enabled: root.selectedId >= 0; onClicked: root.openEditor(root.selectedItem()) }
            IconButton { iconName: "trash"; tooltip: "Delete selected rule"; darkMode: root.darkMode; danger: true; enabled: root.selectedId >= 0; onClicked: root.deleteSelected() }
        }
    }

    ListView {
        id: list
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: toolbar.bottom
        anchors.bottom: parent.bottom
        anchors.topMargin: 5
        model: model
        clip: true
        spacing: 4
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        delegate: Rectangle {
            id: row
            required property int entryId
            required property string displayName
            required property string matchLabel
            required property string effectsLabel
            required property string sourceLabel
            width: list.width
            height: root.width < 620 ? 102 : 84
            radius: 11
            color: root.selectedId === entryId ? theme.selectedFill : hover.hovered ? theme.hoverFill : "transparent"
            border.width: root.selectedId === entryId ? 1 : 0
            border.color: theme.selectedRim
            HoverHandler { id: hover }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 15
                anchors.right: parent.right
                anchors.rightMargin: 15
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Text { width: parent.width; text: displayName; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight }
                Text { width: parent.width; text: "match  " + matchLabel; color: theme.alpha(theme.textSecondary, 0.90); font.family: "monospace"; font.pixelSize: 10; elide: Text.ElideRight }
                Text { width: parent.width; text: "effects  " + effectsLabel; color: theme.alpha(theme.textSecondary, 0.76); font.family: "monospace"; font.pixelSize: 10; elide: Text.ElideRight }
                Text { width: parent.width; visible: sourceLabel.length > 0; text: sourceLabel; color: theme.alpha(theme.textSecondary, 0.50); font.family: "Inter"; font.pixelSize: 9; elide: Text.ElideRight }
            }
            TapHandler { onTapped: root.selectedId = entryId; onDoubleTapped: { root.selectedId = entryId; root.openEditor(root.selectedItem()) } }
        }

        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: model.count === 0
            UiIcon { width: 30; height: 30; anchors.horizontalCenter: parent.horizontalCenter; name: root.layerMode ? "layers" : "window"; iconColor: theme.alpha(theme.textSecondary, 0.65) }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.allItems.length ? "No rules match this filter" : "No rules yet"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 17; font.weight: Font.Medium }
            GlassButton { visible: root.allItems.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: "Add rule"; darkMode: root.darkMode; accent: true; onClicked: root.openEditor(null) }
        }
    }

    GuidedCatalogEditor {
        id: editor
        kind: root.kind
        darkMode: root.darkMode
        catalog: catalog
        hostWidth: root.width
        hostHeight: root.height
        onStatus: message => root.status(message)
        onSaved: root.load()
    }
}
