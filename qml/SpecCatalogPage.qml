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
    readonly property bool curveMode: kind === "curves"
    readonly property bool animationMode: kind === "animations"

    signal status(string message)
    signal configResolved(string path)
    signal healthChanged(bool healthy)

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    CatalogBridge { id: catalog }
    ListModel { id: itemModel }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid Rust bridge response: " + error } }
    }

    function labelForKind() {
        if (kind === "workspace_rules") return "workspace rule"
        if (kind === "monitors") return "monitor"
        if (kind === "devices") return "device"
        if (kind === "animations") return "animation"
        if (kind === "curves") return "curve"
        if (kind === "gestures") return "gesture"
        return "item"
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
        if (!payload.ok) status(payload.error || "Could not load " + labelForKind() + "s.")
        else if (payload.warning) status(payload.warning)
        else status("Loaded " + allItems.length + " " + labelForKind() + (allItems.length === 1 ? "." : "s."))
        if (selectedId >= 0 && !selectedItem()) selectedId = -1
        rebuildModel()
    }

    function rebuildModel() {
        const q = searchField.text.trim().toLowerCase()
        itemModel.clear()
        for (let i = 0; i < allItems.length; ++i) {
            const item = allItems[i]
            const haystack = (item.displayName + " " + item.fieldsLabel + " " + item.sourceLabel).toLowerCase()
            if (!q || haystack.indexOf(q) >= 0) itemModel.append(item)
        }
    }

    function openEditor(item) {
        editor.entryId = item ? item.entryId : -1
        editorName.text = item ? (item.name || item.displayName) : ""
        const fields = item ? item.fields : {}
        fieldsText.text = JSON.stringify(fields, null, 2)
        editor.rawFields = !curveMode
        if (curveMode)
            curveEditor.loadFields(fields)
        if (animationMode) {
            const speed = fields && fields.speed !== undefined ? Number(fields.speed) : 5
            durationSlider.setDuration(isNaN(speed) ? 5 : speed)
        }
        editorError.text = ""
        editor.open()
        if (curveMode) editorName.forceActiveFocus()
        else fieldsText.forceActiveFocus()
    }

    function collectFields() {
        if (curveMode && !editor.rawFields)
            return curveEditor.toFields()
        let fields
        try {
            fields = JSON.parse(fieldsText.text)
            if (!fields || Array.isArray(fields) || typeof fields !== "object")
                throw new Error("Fields must be a JSON object")
        } catch (error) {
            throw new Error("Fields: " + error)
        }
        if (animationMode)
            fields.speed = durationSlider.value
        return fields
    }

    function saveEditor() {
        let fields
        try {
            fields = collectFields()
        } catch (error) {
            editorError.text = String(error)
            return
        }
        const payload = parse(catalog.saveItem(kind, editor.entryId, JSON.stringify({ name: editorName.text, fields: fields })))
        if (!payload.ok) {
            editorError.text = payload.error || "Save failed."
            status(editorError.text)
            return
        }
        editor.close()
        load()
        status(payload.message || "Saved.")
    }

    function deleteSelected() {
        if (selectedId < 0) return
        const payload = parse(catalog.deleteItem(kind, selectedId))
        if (!payload.ok) { status(payload.error || "Delete failed."); return }
        selectedId = -1
        load()
        status(payload.message || "Deleted.")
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
            placeholderText: "Filter " + root.labelForKind() + "s..."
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
            IconButton { iconName: "plus"; tooltip: "Add " + root.labelForKind(); darkMode: root.darkMode; accent: true; onClicked: root.openEditor(null) }
            IconButton { iconName: "edit"; tooltip: "Edit selected " + root.labelForKind(); darkMode: root.darkMode; enabled: root.selectedId >= 0; onClicked: root.openEditor(root.selectedItem()) }
            IconButton { iconName: "trash"; tooltip: "Delete selected " + root.labelForKind(); darkMode: root.darkMode; danger: true; enabled: root.selectedId >= 0; onClicked: root.deleteSelected() }
        }
    }

    ListView {
        id: list
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: toolbar.bottom
        anchors.bottom: parent.bottom
        anchors.topMargin: 5
        model: itemModel
        clip: true
        spacing: 4
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        delegate: Rectangle {
            id: row
            required property int entryId
            required property string displayName
            required property string fieldsLabel
            required property string sourceLabel
            width: list.width
            height: root.width < 620 ? 88 : 76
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
                spacing: 5
                Text { width: parent.width; text: displayName; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight }
                Text { width: parent.width; text: fieldsLabel; color: theme.alpha(theme.textSecondary, 0.84); font.family: "monospace"; font.pixelSize: 10; elide: Text.ElideRight }
                Text { width: parent.width; visible: sourceLabel.length > 0; text: sourceLabel; color: theme.alpha(theme.textSecondary, 0.50); font.family: "Inter"; font.pixelSize: 9; elide: Text.ElideRight }
            }
            TapHandler { onTapped: root.selectedId = entryId; onDoubleTapped: { root.selectedId = entryId; root.openEditor(root.selectedItem()) } }
        }

        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: itemModel.count === 0
            UiIcon { width: 30; height: 30; anchors.horizontalCenter: parent.horizontalCenter; name: kind === "monitors" ? "monitor" : kind === "devices" ? "device" : kind === "animations" ? "sparkle" : kind === "curves" ? "curve" : kind === "gestures" ? "gesture" : "grid"; iconColor: theme.alpha(theme.textSecondary, 0.65) }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.allItems.length ? "Nothing matches this filter" : "No " + root.labelForKind() + "s yet"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 17; font.weight: Font.Medium }
            GlassButton { visible: root.allItems.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: "Add " + root.labelForKind(); darkMode: root.darkMode; accent: true; onClicked: root.openEditor(null) }
        }
    }

    Popup {
        id: editor
        property int entryId: -1
        property bool rawFields: false
        parent: Overlay.overlay
        width: Math.min(760, Overlay.overlay ? Overlay.overlay.width - 40 : root.width - 28)
        height: Math.min(860, Overlay.overlay ? Overlay.overlay.height - 40 : root.height - 24)
        x: Math.round(((Overlay.overlay ? Overlay.overlay.width : root.width) - width) / 2)
        y: Math.round(((Overlay.overlay ? Overlay.overlay.height : root.height) - height) / 2)
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        padding: 0
        Overlay.modal: Rectangle { color: theme.alpha(theme.background, root.darkMode ? 0.48 : 0.24) }
        background: Rectangle { radius: 18; color: theme.alpha(theme.familyShell, 0.96); border.width: 1; border.color: theme.shellRim }

        Flickable {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: specFooter.top
            anchors.margins: root.width < 620 ? 16 : 22
            anchors.bottomMargin: 8
            contentWidth: width
            contentHeight: editorColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: editorColumn
                width: parent.width
                spacing: 10
                Text { text: (editor.entryId >= 0 ? "Edit " : "Add ") + root.labelForKind(); color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 20; font.weight: Font.DemiBold }
                Text {
                    width: parent.width
                    text: root.curveMode
                        ? "Edit the curve visually. Raw JSON stays available for extra fields."
                        : root.animationMode
                            ? "Set duration in deciseconds, then keep any extra animation fields in JSON."
                            : "Edit the collected call fields as typed JSON. Strings, numbers, booleans, arrays, and nested objects are preserved by the existing writer."
                    color: theme.textSecondary
                    font.family: "Inter"
                    font.pixelSize: 10
                    wrapMode: Text.WordWrap
                }
                GlassField { id: editorName; visible: root.curveMode; width: parent.width; darkMode: root.darkMode; placeholderText: "Curve name" }
                CurveEditor {
                    id: curveEditor
                    visible: root.curveMode && !editor.rawFields
                    width: parent.width
                    darkMode: root.darkMode
                }
                AnimationDurationSlider {
                    id: durationSlider
                    visible: root.animationMode
                    width: parent.width
                    darkMode: root.darkMode
                }
                Row {
                    visible: root.curveMode
                    spacing: 8
                    GlassButton {
                        text: editor.rawFields ? "Visual editor" : "Raw JSON"
                        darkMode: root.darkMode
                        implicitHeight: 30
                        onClicked: {
                            if (!editor.rawFields && root.curveMode)
                                fieldsText.text = JSON.stringify(curveEditor.toFields(), null, 2)
                            editor.rawFields = !editor.rawFields
                            if (!editor.rawFields && root.curveMode) {
                                try { curveEditor.loadFields(JSON.parse(fieldsText.text)) } catch (error) {}
                            }
                        }
                    }
                }
                Text { visible: editor.rawFields || !root.curveMode; text: "FIELDS"; color: theme.alpha(theme.textSecondary, 0.70); font.family: "Inter"; font.pixelSize: 9; font.weight: Font.DemiBold; font.letterSpacing: 1 }
                GlassTextArea { id: fieldsText; visible: editor.rawFields || !root.curveMode; width: parent.width; height: 180; darkMode: root.darkMode; placeholderText: "{\n  \"name\": \"value\"\n}" }
                Text { id: editorError; width: parent.width; visible: text.length > 0; color: theme.danger; font.family: "Inter"; font.pixelSize: 10; wrapMode: Text.WordWrap }
            }
        }

        Item {
            id: specFooter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: root.width < 620 ? 16 : 22
            height: 42
            Row {
                anchors.right: parent.right
                spacing: 8
                GlassButton { text: "Cancel"; darkMode: root.darkMode; onClicked: editor.close() }
                GlassButton { text: "Save"; darkMode: root.darkMode; accent: true; enabled: !root.curveMode || editorName.text.trim().length > 0; onClicked: root.saveEditor() }
            }
        }
    }
}
