import QtQuick
import QtQuick.Controls
import dev.hyprbinds.ui

Item {
    id: root

    property bool darkMode: true
    property var allItems: []
    property var submaps: []
    property string submapFilter: ""
    property bool conflictsOnly: false
    property string categoryFilter: "All"
    readonly property var categoryFilters: ["All", "General", "Window", "Workspace", "Group", "Cursor", "Other"]
    property int selectedId: -1
    property string configPath: ""
    readonly property bool compactToolbar: width < 760

    signal status(string message)
    signal configResolved(string path)
    signal healthChanged(bool healthy)

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    CatalogBridge { id: catalog }
    ListModel { id: bindModel }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid Rust bridge response: " + error } }
    }

    function load() {
        const payload = parse(catalog.snapshot("binds"))
        allItems = payload.items || []
        submaps = payload.submaps || []
        configPath = payload.configPath || ""
        configResolved(configPath)
        healthChanged(payload.ok === true)
        if (!payload.ok)
            status(payload.error || "Could not load binds.")
        else if (payload.warning)
            status(payload.warning)
        else
            status("Binds loaded from config.")
        if (selectedId >= 0 && !selectedItem()) selectedId = -1
        if (submapFilter === "")
            submapBox.currentIndex = 0
        else if (submapFilter === "__global__")
            submapBox.currentIndex = 1
        else {
            const idx = submaps.indexOf(submapFilter)
            submapBox.currentIndex = idx >= 0 ? idx + 2 : 0
        }
        rebuildModel()
    }

    function rebuildModel() {
        const query = searchField.text.trim().toLowerCase()
        bindModel.clear()
        for (let i = 0; i < allItems.length; ++i) {
            const item = allItems[i]
            const haystack = (item.displayName + " " + item.keys + " " + item.action + " " + item.flagsLabel + " " + item.submap + " " + item.sourceLabel).toLowerCase()
            const searchMatches = !query || haystack.indexOf(query) >= 0
            const submapMatches = root.submapFilter === ""
                || (root.submapFilter === "__global__" ? item.submap.length === 0 : item.submap === root.submapFilter)
            const conflictMatches = !root.conflictsOnly || item.conflict
            const categoryMatches = root.categoryFilter === "All" || item.category === root.categoryFilter
            if (searchMatches && submapMatches && conflictMatches && categoryMatches)
                bindModel.append(item)
        }
    }

    function selectedItem() {
        for (let i = 0; i < allItems.length; ++i)
            if (allItems[i].entryId === selectedId) return allItems[i]
        return null
    }

    function applySubmapFilter(name) {
        submapFilter = name || ""
        if (name === "")
            submapBox.currentIndex = 0
        else if (name === "__global__")
            submapBox.currentIndex = 1
        else {
            const idx = submaps.indexOf(name)
            submapBox.currentIndex = idx >= 0 ? idx + 2 : 0
        }
        rebuildModel()
    }

    function flagEnabled(flag) {
        return editor.flags.indexOf(flag) >= 0
    }

    function toggleFlag(flag) {
        const next = editor.flags.slice()
        const idx = next.indexOf(flag)
        if (idx >= 0) next.splice(idx, 1)
        else next.push(flag)
        editor.flags = next
    }

    function flagsFromItem(item) {
        const raw = (item && item.flags) ? item.flags : []
        const mapped = []
        for (let i = 0; i < raw.length; ++i) {
            const flag = String(raw[i])
            if (flag === "repeating") mapped.push("repeat")
            else if (flag === "non_consuming") mapped.push("non-consuming")
            else mapped.push(flag)
        }
        return mapped
    }

    function hyprKeyName(event) {
        const key = event.key
        if (key === Qt.Key_Return || key === Qt.Key_Enter) return "Return"
        if (key === Qt.Key_Space) return "SPACE"
        if (key === Qt.Key_Tab) return "Tab"
        if (key === Qt.Key_Backspace) return "BackSpace"
        if (key === Qt.Key_Delete) return "DELETE"
        if (key === Qt.Key_Escape) return "Escape"
        if (key === Qt.Key_Left) return "left"
        if (key === Qt.Key_Right) return "right"
        if (key === Qt.Key_Up) return "up"
        if (key === Qt.Key_Down) return "down"
        if (event.text && event.text.length === 1 && event.text !== " ")
            return event.text.toUpperCase()
        const named = event.text && event.text.length ? event.text : ""
        return named.length ? named : ""
    }

    function captureCombo(event) {
        if (event.key === Qt.Key_Escape) {
            editor.capturing = false
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Shift || event.key === Qt.Key_Control || event.key === Qt.Key_Alt || event.key === Qt.Key_Meta || event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R)
            return
        const parts = []
        if (event.modifiers & Qt.MetaModifier) parts.push("SUPER")
        if (event.modifiers & Qt.ControlModifier) parts.push("CTRL")
        if (event.modifiers & Qt.AltModifier) parts.push("ALT")
        if (event.modifiers & Qt.ShiftModifier) parts.push("SHIFT")
        const keyName = hyprKeyName(event)
        if (!keyName)
            return
        parts.push(keyName)
        editorKeys.text = parts.join(" + ")
        editor.capturing = false
        event.accepted = true
    }

    function openAdd() {
        editor.editing = false
        editor.entryId = -1
        editor.capturing = false
        editor.flags = []
        editorName.text = ""
        editorKeys.text = ""
        dispatcherPicker.applyAction("")
        editorSubmap.currentIndex = 0
        editorMeta.text = "New binds are written to Hyprbind’s managed section."
        editorError.text = ""
        editor.open()
        editorName.forceActiveFocus()
    }

    function openEdit() {
        const item = selectedItem()
        if (!item) return
        editor.editing = true
        editor.entryId = item.entryId
        editor.capturing = false
        editor.flags = flagsFromItem(item)
        editorName.text = item.name || item.displayName
        editorKeys.text = item.keys || ""
        dispatcherPicker.applyAction(item.action || "")
        const submapName = item.submap || ""
        editorSubmap.currentIndex = submapName.length ? Math.max(0, root.submaps.indexOf(submapName) + 1) : 0
        editorMeta.text = (item.sharedSource ? "Shared source · edits materialize safely.  " : "") + (item.sourceLabel || "managed config") + (item.flagsLabel ? "  ·  flags: " + item.flagsLabel : "")
        editorError.text = ""
        editor.open()
        editorName.forceActiveFocus()
    }

    function saveEditor() {
        const submapName = editorSubmap.currentIndex <= 0 ? "" : editorSubmap.currentText
        const payload = parse(catalog.saveItem("binds", editor.entryId, JSON.stringify({
            name: editorName.text,
            keys: editorKeys.text,
            action: dispatcherPicker.action,
            submap: submapName,
            flags: editor.flags
        })))
        if (!payload.ok) {
            editorError.text = payload.error || "Save failed."
            status(editorError.text)
            return
        }
        editor.close()
        load()
        status(payload.message || "Bind saved.")
    }

    function focusFilter() {
        searchField.forceActiveFocus()
    }

    function showConflicts() {
        conflictsOnly = true
        rebuildModel()
        status("Showing bind conflicts.")
    }

    function requestDelete() {
        if (selectedId < 0) return
        deleteConfirm.open()
    }

    function deleteSelected() {
        if (selectedId < 0) return
        const payload = parse(catalog.deleteItem("binds", selectedId))
        if (!payload.ok) {
            status(payload.error || "Delete failed.")
            return
        }
        selectedId = -1
        load()
        status(payload.message || "Bind deleted.")
    }

    Component.onCompleted: load()

    Item {
        id: toolbar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.compactToolbar ? 148 : 108

        GlassField {
            id: searchField
            anchors.left: parent.left
            anchors.right: actions.left
            anchors.rightMargin: 12
            anchors.top: parent.top
            anchors.topMargin: 4
            implicitHeight: theme.heightSearch
            darkMode: root.darkMode
            placeholderText: "Filter binds by key, action, name, submap..."
            leftPadding: 42
            onTextChanged: root.rebuildModel()

            UiIcon {
                width: 17
                height: 17
                name: "search"
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                iconColor: theme.textSecondary
            }
        }

        Row {
            id: actions
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 4
            spacing: 7

            IconButton { iconName: "plus"; tooltip: "Add bind"; darkMode: root.darkMode; accent: true; onClicked: root.openAdd() }
            IconButton { iconName: "edit"; tooltip: "Edit selected bind"; darkMode: root.darkMode; enabled: root.selectedId >= 0; onClicked: root.openEdit() }
            IconButton { iconName: "trash"; tooltip: "Delete selected bind"; darkMode: root.darkMode; danger: true; enabled: root.selectedId >= 0; onClicked: root.requestDelete() }
        }

        Item {
            id: filterRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: searchField.bottom
            anchors.topMargin: 8
            height: 39

            ComboBox {
                id: submapBox
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(180, Math.max(132, root.width * 0.22))
                height: 38
                model: ["All submaps", "Global"].concat(root.submaps)
                hoverEnabled: true
                font.family: "Inter"
                font.pixelSize: 11

                contentItem: Text {
                    leftPadding: 12
                    rightPadding: 28
                    text: submapBox.displayText
                    color: theme.textPrimary
                    font: submapBox.font
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }

                indicator: Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 11
                    anchors.verticalCenter: parent.verticalCenter
                    text: "⌄"
                    color: theme.textSecondary
                    font.pixelSize: 14
                }

                background: Rectangle {
                    radius: 11
                    color: submapBox.pressed ? theme.controlPressed : submapBox.hovered ? theme.controlHover : theme.controlFill
                    border.width: 1
                    border.color: theme.controlRim
                }

                onActivated: index => {
                    root.submapFilter = index === 0 ? "" : index === 1 ? "__global__" : submapBox.currentText
                    root.rebuildModel()
                }
            }

            GlassButton {
                id: conflictsButton
                anchors.left: submapBox.right
                anchors.leftMargin: 7
                anchors.verticalCenter: parent.verticalCenter
                text: "Conflicts"
                darkMode: root.darkMode
                accent: root.conflictsOnly
                implicitHeight: 38
                onClicked: {
                    root.conflictsOnly = !root.conflictsOnly
                    root.rebuildModel()
                }
            }

            Flickable {
                id: categoryScroll
                anchors.left: conflictsButton.right
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                clip: true
                contentWidth: categoryRow.width
                contentHeight: height
                interactive: contentWidth > width
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: categoryRow
                    height: parent.height
                    spacing: 6

                    Repeater {
                        model: root.categoryFilters
                        delegate: GlassButton {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                            darkMode: root.darkMode
                            accent: root.categoryFilter === modelData
                            implicitHeight: 36
                            onClicked: {
                                root.categoryFilter = modelData
                                root.rebuildModel()
                            }
                        }
                    }
                }
            }
        }
    }

    ListView {
        id: list
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: toolbar.bottom
        anchors.bottom: parent.bottom
        anchors.topMargin: 5
        model: bindModel
        clip: true
        spacing: 4
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        delegate: Rectangle {
            id: row
            required property int entryId
            required property string displayName
            required property string keys
            required property string action
            required property string category
            required property string flagsLabel
            required property string submap
            required property string sourceLabel
            required property bool sharedSource
            required property bool conflict

            width: list.width
            height: root.width < 640 ? 96 : 78
            radius: 11
            color: root.selectedId === entryId ? theme.selectedFill : hover.hovered ? theme.hoverFill : "transparent"
            border.width: root.selectedId === entryId || conflict ? 1 : 0
            border.color: conflict ? theme.alpha(theme.danger, 0.24) : theme.selectedRim

            HoverHandler { id: hover }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.right: badges.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Row {
                    width: parent.width
                    spacing: 8
                    Text {
                        width: Math.max(50, parent.width - keysBadge.width - 8)
                        text: displayName
                        color: theme.textPrimary
                        font.family: "Inter"
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        id: keysBadge
                        width: Math.min(190, keysText.implicitWidth + 18)
                        height: 25
                        radius: 8
                        color: theme.alpha(theme.accent, 0.06)
                        border.width: 1
                        border.color: theme.alpha(theme.accent, 0.13)
                        Text {
                            id: keysText
                            anchors.centerIn: parent
                            text: keys
                            color: theme.alpha(theme.textPrimary, 0.90)
                            font.family: "monospace"
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: action
                    color: theme.alpha(theme.textSecondary, 0.88)
                    font.family: "monospace"
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: sourceLabel + (sharedSource ? "  ·  shared source" : "") + (conflict ? "  ·  conflict" : "")
                    color: conflict ? theme.danger : theme.alpha(theme.textSecondary, 0.54)
                    font.family: "Inter"
                    font.pixelSize: theme.fontMeta
                    elide: Text.ElideRight
                }
            }

            Row {
                id: badges
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                visible: root.width >= 640

                Rectangle {
                    visible: submap.length > 0
                    width: submapText.implicitWidth + 16
                    height: 26
                    radius: 8
                    color: theme.controlFill
                    border.width: 1
                    border.color: theme.controlRim
                    Text { id: submapText; anchors.centerIn: parent; text: submap; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta }
                }
                Rectangle {
                    visible: flagsLabel.length > 0
                    width: flagsText.implicitWidth + 16
                    height: 26
                    radius: 8
                    color: theme.controlFill
                    border.width: 1
                    border.color: theme.controlRim
                    Text { id: flagsText; anchors.centerIn: parent; text: flagsLabel; color: theme.textMuted; font.family: theme.fontUi; font.pixelSize: theme.fontMeta }
                }
            }

            TapHandler {
                onTapped: root.selectedId = entryId
                onDoubleTapped: { root.selectedId = entryId; root.openEdit() }
            }

            activeFocusOnTab: true
            Keys.onReturnPressed: { root.selectedId = entryId; root.openEdit() }
            Rectangle {
                anchors.fill: parent
                anchors.margins: -2
                radius: 12
                color: "transparent"
                border.width: 2
                border.color: theme.focusRing
                visible: row.activeFocus
            }
        }

        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 500)
            spacing: 12
            visible: bindModel.count === 0
            UiIcon { width: 30; height: 30; anchors.horizontalCenter: parent.horizontalCenter; name: "keyboard"; iconColor: theme.alpha(theme.textSecondary, 0.65) }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.allItems.length ? "No binds match this filter" : "No binds found"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 17; font.weight: Font.Medium }
            GlassButton { visible: root.allItems.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: "Add your first bind"; darkMode: root.darkMode; accent: true; onClicked: root.openAdd() }
        }
    }

    Popup {
        id: editor
        property bool editing: false
        property int entryId: -1
        property bool capturing: false
        property var flags: []
        readonly property var flagChoices: ["locked", "repeat", "release", "mouse", "non-consuming", "transparent"]

        parent: Overlay.overlay
        width: Math.min(760, Overlay.overlay ? Overlay.overlay.width - 40 : root.width - 28)
        height: Math.min(860, Overlay.overlay ? Overlay.overlay.height - 40 : root.height - 24)
        x: Math.round(((Overlay.overlay ? Overlay.overlay.width : root.width) - width) / 2)
        y: Math.round(((Overlay.overlay ? Overlay.overlay.height : root.height) - height) / 2)
        modal: true
        focus: true
        closePolicy: editor.capturing ? Popup.NoAutoClose : Popup.CloseOnEscape
        padding: 0

        Overlay.modal: Rectangle { color: theme.alpha(theme.background, root.darkMode ? 0.48 : 0.24) }
        background: Rectangle { radius: 18; color: theme.alpha(theme.familyShell, 0.96); border.width: 1; border.color: theme.shellRim }

        Keys.onPressed: event => {
            if (editor.capturing)
                root.captureCombo(event)
        }

        Flickable {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: editorFooter.top
            anchors.margins: root.width < 600 ? 16 : 22
            anchors.bottomMargin: 8
            contentWidth: width
            contentHeight: editorColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: editorColumn
                width: parent.width
                spacing: 11

                Text { text: editor.editing ? "Edit bind" : "Add bind"; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 20; font.weight: Font.DemiBold }
                Text { id: editorMeta; width: parent.width; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10; wrapMode: Text.WordWrap }
                GlassField { id: editorName; width: parent.width; darkMode: root.darkMode; placeholderText: "Name" }

                Row {
                    width: parent.width
                    spacing: 8
                    GlassField {
                        id: editorKeys
                        width: parent.width - captureButton.width - 8
                        darkMode: root.darkMode
                        placeholderText: editor.capturing ? "Press combo…  Esc cancels" : "Keys — e.g. SUPER + RETURN"
                    }
                    GlassButton {
                        id: captureButton
                        text: editor.capturing ? "Press combo…" : "Capture"
                        darkMode: root.darkMode
                        accent: editor.capturing
                        implicitHeight: 43
                        onClicked: {
                            editor.capturing = !editor.capturing
                            if (editor.capturing)
                                editor.forceActiveFocus()
                        }
                    }
                }

                Text { text: "SUBMAP"; color: theme.alpha(theme.textSecondary, 0.70); font.family: "Inter"; font.pixelSize: 9; font.weight: Font.DemiBold; font.letterSpacing: 1 }
                ComboBox {
                    id: editorSubmap
                    width: parent.width
                    height: 40
                    model: ["Global"].concat(root.submaps)
                    font.family: "Inter"
                    font.pixelSize: 12
                    background: Rectangle { radius: 11; color: theme.controlFill; border.width: 1; border.color: theme.controlRim }
                    contentItem: Text { leftPadding: 12; text: parent.displayText; color: theme.textPrimary; font: parent.font; verticalAlignment: Text.AlignVCenter }
                }

                Text { text: "FLAGS"; color: theme.alpha(theme.textSecondary, 0.70); font.family: "Inter"; font.pixelSize: 9; font.weight: Font.DemiBold; font.letterSpacing: 1 }
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: editor.flagChoices
                        delegate: GlassButton {
                            required property string modelData
                            text: modelData
                            darkMode: root.darkMode
                            accent: root.flagEnabled(modelData)
                            implicitHeight: 30
                            onClicked: root.toggleFlag(modelData)
                        }
                    }
                }

                DispatcherPicker {
                    id: dispatcherPicker
                    width: parent.width
                    darkMode: root.darkMode
                }

                Text { id: editorError; width: parent.width; visible: text.length > 0; color: theme.danger; font.family: "Inter"; font.pixelSize: 10; wrapMode: Text.WordWrap }
            }
        }

        Item {
            id: editorFooter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: root.width < 600 ? 16 : 22
            height: 42
            Row {
                anchors.right: parent.right
                spacing: 8
                GlassButton { text: "Cancel"; darkMode: root.darkMode; onClicked: editor.close() }
                GlassButton { text: editor.editing ? "Save" : "Add"; darkMode: root.darkMode; accent: true; enabled: editorName.text.trim().length > 0 && editorKeys.text.trim().length > 0 && dispatcherPicker.action.trim().length > 0; onClicked: root.saveEditor() }
            }
        }
    }

    ConfirmDialog {
        id: deleteConfirm
        parent: Overlay.overlay
        darkMode: root.darkMode
        subject: "Delete bind"
        bodyText: "Delete the selected bind? This cannot be undone from this page."
        confirmText: "Delete"
        onAccepted: root.deleteSelected()
    }
}
