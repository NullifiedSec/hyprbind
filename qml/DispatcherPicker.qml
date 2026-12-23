import QtQuick
import QtQuick.Controls
import dev.hyprbinds.ui

Item {
    id: root

    property bool darkMode: true
    property string action: ""
    property bool rawMode: false
    property var catalogItems: []
    property var catalogCategories: ["General", "Window", "Workspace", "Group", "Cursor", "Other"]
    property string selectedId: ""
    property var argValues: ({})
    property string generatedPreview: ""
    property string parseHint: ""

    signal actionEdited(string action)

    implicitHeight: content.implicitHeight
    height: implicitHeight
    clip: true
    HyprbindTheme { id: theme; darkMode: root.darkMode }
    CatalogBridge { id: catalog }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid Rust bridge response: " + error } }
    }

    function loadCatalog() {
        const payload = parse(catalog.dispatchersCatalog())
        catalogItems = payload.items || []
        if (payload.categories)
            catalogCategories = payload.categories
        applyAction(root.action)
    }

    function applyAction(raw) {
        const text = (raw || "").trim()
        root.action = text
        rawField.text = text
        const parsed = parse(catalog.parseAction(text))
        if (parsed.parsed) {
            selectedId = parsed.dispatcher || ""
            argValues = parsed.args || ({})
            generatedPreview = parsed.generated || text
            parseHint = parsed.name ? parsed.name : ""
            rawMode = false
        } else {
            selectedId = ""
            argValues = ({})
            generatedPreview = text
            parseHint = text.length ? "Custom / raw action" : ""
            rawMode = text.length > 0
        }
        rebuildList()
        syncArgEditors()
    }

    function emitAction(next) {
        root.action = next
        generatedPreview = next
        rawField.text = next
        root.actionEdited(next)
    }

    function selectedDispatcher() {
        for (let i = 0; i < catalogItems.length; ++i)
            if (catalogItems[i].id === selectedId) return catalogItems[i]
        return null
    }

    function regenerate() {
        if (!selectedId) return
        const payload = parse(catalog.generateAction(selectedId, JSON.stringify(argValues)))
        if (payload.ok)
            emitAction(payload.action || "")
        else
            parseHint = payload.error || "Could not generate action."
    }

    function setArg(key, value) {
        const next = Object.assign({}, argValues)
        next[key] = value
        argValues = next
        regenerate()
    }

    function rebuildList() {
        dispatcherModel.clear()
        const query = searchField.text.trim().toLowerCase()
        for (let c = 0; c < catalogCategories.length; ++c) {
            const category = catalogCategories[c]
            const matches = []
            for (let i = 0; i < catalogItems.length; ++i) {
                const item = catalogItems[i]
                const itemCategory = item.category || "Other"
                if (itemCategory !== category && !(category === "Other" && catalogCategories.indexOf(itemCategory) < 0))
                    continue
                const haystack = ((item.name || "") + " " + (item.id || "") + " " + (item.description || "") + " " + (item.path || "")).toLowerCase()
                if (!query || haystack.indexOf(query) >= 0)
                    matches.push(item)
            }
            if (matches.length === 0)
                continue
            dispatcherModel.append({ kind: "header", category: category, dispatcherId: "", name: category, description: "" })
            for (let m = 0; m < matches.length; ++m) {
                dispatcherModel.append({
                    kind: "item",
                    category: category,
                    dispatcherId: matches[m].id,
                    name: matches[m].name || matches[m].id,
                    description: matches[m].description || ""
                })
            }
        }
    }

    function syncArgEditors() {
        argModel.clear()
        const def = selectedDispatcher()
        if (!def) return
        const fields = def.fields || []
        for (let i = 0; i < fields.length; ++i) {
            const field = fields[i]
            const current = argValues[field.key]
            let value = current !== undefined && current !== null ? String(current) : ""
            if (!value && field.default !== undefined && field.default !== null)
                value = String(field.default)
            argModel.append({
                key: field.key,
                label: field.label || field.key,
                kind: field.kind || "text",
                placeholder: field.placeholder || "",
                required: field.required === true,
                options: field.options || [],
                value: value
            })
        }
    }

    Component.onCompleted: loadCatalog()

    ListModel { id: dispatcherModel }
    ListModel { id: argModel }

    Column {
        id: content
        width: parent.width
        spacing: 8

        Row {
            width: parent.width
            spacing: 8
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "DISPATCHER"
                color: theme.alpha(theme.textSecondary, 0.70)
                font.family: "Inter"
                font.pixelSize: 9
                font.weight: Font.DemiBold
                font.letterSpacing: 1
            }
            Item { width: Math.max(8, parent.width - 220); height: 1 }
            GlassButton {
                text: root.rawMode ? "Picker" : "Raw action"
                darkMode: root.darkMode
                implicitHeight: 30
                onClicked: {
                    root.rawMode = !root.rawMode
                    if (!root.rawMode && root.selectedId)
                        root.regenerate()
                }
            }
        }

        Column {
            width: parent.width
            spacing: 8
            visible: !root.rawMode

            GlassField {
                id: searchField
                width: parent.width
                darkMode: root.darkMode
                placeholderText: "Search 43 dispatchers..."
                onTextChanged: root.rebuildList()
            }

            Rectangle {
                width: parent.width
                height: 112
                radius: 12
                color: theme.searchFill
                border.width: 1
                border.color: theme.searchRim
                clip: true

                ListView {
                    id: dispatcherList
                    anchors.fill: parent
                    anchors.margins: 4
                    model: dispatcherModel
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Item {
                        required property string kind
                        required property string dispatcherId
                        required property string name
                        required property string description
                        width: dispatcherList.width
                        height: kind === "header" ? 22 : 36

                        Text {
                            visible: kind === "header"
                            anchors.left: parent.left
                            anchors.leftMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: name.toUpperCase()
                            color: theme.alpha(theme.textSecondary, 0.70)
                            font.family: "Inter"
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.8
                        }

                        Rectangle {
                            visible: kind === "item"
                            anchors.fill: parent
                            radius: 8
                            color: root.selectedId === dispatcherId ? theme.selectedFill : itemHover.hovered ? theme.hoverFill : "transparent"
                            HoverHandler { id: itemHover }
                            Column {
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text { width: parent.width; text: name; color: theme.textPrimary; font.family: "Inter"; font.pixelSize: 12; elide: Text.ElideRight }
                                Text { width: parent.width; text: description; color: theme.alpha(theme.textSecondary, 0.72); font.family: "Inter"; font.pixelSize: 9; elide: Text.ElideRight }
                            }
                            TapHandler {
                                onTapped: {
                                    root.selectedId = dispatcherId
                                    root.argValues = ({})
                                    root.syncArgEditors()
                                    root.regenerate()
                                }
                            }
                        }
                    }
                }
            }

            Repeater {
                model: argModel
                delegate: Column {
                    required property string key
                    required property string label
                    required property string kind
                    required property string placeholder
                    required property bool required
                    required property var options
                    required property string value
                    width: content.width
                    spacing: 4

                    Text {
                        text: label + (required ? " *" : "")
                        color: theme.textSecondary
                        font.family: "Inter"
                        font.pixelSize: 10
                    }

                    ComboBox {
                        visible: kind === "choice" || kind === "direction" || kind === "action"
                        width: parent.width
                        height: 38
                        model: options
                        currentIndex: Math.max(0, options.indexOf(value))
                        font.family: "Inter"
                        font.pixelSize: 12
                        onActivated: root.setArg(key, currentText)
                        background: Rectangle { radius: 11; color: theme.controlFill; border.width: 1; border.color: theme.controlRim }
                        contentItem: Text { leftPadding: 12; text: parent.displayText; color: theme.textPrimary; font: parent.font; verticalAlignment: Text.AlignVCenter }
                    }

                    Row {
                        visible: kind === "bool"
                        spacing: 8
                        GlassButton {
                            text: "true"
                            darkMode: root.darkMode
                            accent: value === "true"
                            implicitHeight: 32
                            onClicked: root.setArg(key, "true")
                        }
                        GlassButton {
                            text: "false"
                            darkMode: root.darkMode
                            accent: value === "false"
                            implicitHeight: 32
                            onClicked: root.setArg(key, "false")
                        }
                    }

                    GlassField {
                        visible: kind !== "choice" && kind !== "direction" && kind !== "action" && kind !== "bool"
                        width: parent.width
                        darkMode: root.darkMode
                        placeholderText: placeholder
                        text: value
                        onEditingFinished: root.setArg(key, text)
                    }
                }
            }
        }

        GlassTextArea {
            id: rawField
            visible: root.rawMode
            width: parent.width
            height: 92
            darkMode: root.darkMode
            placeholderText: "Raw action — hl.dsp.* call or command"
            onTextChanged: {
                if (root.rawMode && text !== root.action)
                    root.emitAction(text)
            }
        }

        Rectangle {
            width: parent.width
            height: previewText.implicitHeight + 16
            radius: 10
            color: theme.alpha(theme.accent, 0.06)
            border.width: 1
            border.color: theme.alpha(theme.accent, 0.13)
            Text {
                id: previewText
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                text: root.generatedPreview.length ? root.generatedPreview : "Generated action preview"
                color: theme.alpha(theme.textPrimary, 0.90)
                font.family: "monospace"
                font.pixelSize: 10
                wrapMode: Text.WrapAnywhere
            }
        }
    }
}
