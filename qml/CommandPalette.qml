import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import dev.hyprbinds.ui

Popup {
    id: root

    property bool darkMode: true
    property bool developerMode: false
    property string mode: "finder"
    property var items: []
    property int selectedIndex: 0

    signal activated(var item)

    HyprbindTheme { id: theme; darkMode: root.darkMode }
    CatalogBridge { id: catalog }
    SubmapsBridge { id: submapsBackend }
    ListModel { id: resultModel }

    readonly property real hostWidth: parent ? parent.width : 560
    readonly property real hostHeight: parent ? parent.height : 440
    readonly property string hintText: root.mode === "commands"
        ? "↑↓ navigate · Enter open · Esc close · Ctrl+P"
        : "↑↓ navigate · Enter open · Esc close · Ctrl+K"

    modal: true
    focus: true
    padding: 0
    closePolicy: Popup.CloseOnEscape
    width: Math.min(560, Math.max(320, hostWidth - 32))
    height: Math.min(440, Math.max(280, hostHeight - 32))
    x: Math.round((hostWidth - width) / 2)
    y: Math.round((hostHeight - height) / 2)

    Overlay.modal: Rectangle { color: theme.alpha(theme.background, root.darkMode ? 0.52 : 0.28) }

    background: Rectangle {
        radius: theme.radiusDialog
        color: theme.surfaceOverlay
        border.width: 1
        border.color: theme.hairline
    }

    function normalizeItem(item) {
        return {
            id: item.id || "",
            kind: item.kind || "",
            title: item.title || "",
            subtitle: item.subtitle || "",
            keywords: item.keywords || "",
            page: item.page || "",
            command: item.command || "",
            entryId: item.entryId === undefined ? -1 : item.entryId
        }
    }

    function parse(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: String(error) } }
    }

    function fuzzyScore(query, item) {
        const q = String(query || "").trim().toLowerCase()
        if (!q.length)
            return 0
        const title = String(item.title || "").toLowerCase()
        const subtitle = String(item.subtitle || "").toLowerCase()
        const keywords = String(item.keywords || "").toLowerCase()
        const hay = title + " " + subtitle + " " + keywords
        if (title === q)
            return 10000
        if (title.indexOf(q) === 0)
            return 8000 - title.length
        if (title.indexOf(q) >= 0)
            return 6000 - title.length
        if (hay.indexOf(q) >= 0)
            return 4000 - Math.min(500, hay.length)

        let score = 0
        let lastMatch = -1
        let cursor = 0
        const compact = q.replace(/\s+/g, "")
        for (let i = 0; i < compact.length; ++i) {
            const ch = compact.charAt(i)
            let found = -1
            for (let j = cursor; j < hay.length; ++j) {
                if (hay.charAt(j) === ch) {
                    found = j
                    break
                }
            }
            if (found < 0)
                return null
            score += 18
            if (lastMatch >= 0 && found === lastMatch + 1)
                score += 14
            if (found === 0 || !/[a-z0-9]/.test(hay.charAt(found - 1)))
                score += 10
            lastMatch = found
            cursor = found + 1
        }
        return score - Math.floor(cursor / 3)
    }

    function pageItems() {
        const pages = [
            { title: "Overview", page: "Overview", keywords: "home dashboard start" },
            { title: "Binds", page: "Binds", keywords: "keybinds keyboard shortcuts" },
            { title: "Variables", page: "Variables", keywords: "vars reusable" },
            { title: "Environment", page: "Environment", keywords: "env variables" },
            { title: "Submaps", page: "Submaps", keywords: "modes layers binds" },
            { title: "Startup", page: "Startup", keywords: "exec autostart" },
            { title: "Window rules", page: "Window rules", keywords: "windowrule match" },
            { title: "Workspace rules", page: "Workspace rules", keywords: "workspace" },
            { title: "Layer rules", page: "Layer rules", keywords: "layer shell" },
            { title: "Look & Feel", page: "Look & Feel", keywords: "gaps blur opacity rounding borders" },
            { title: "Config", page: "Config", keywords: "json merged editor" },
            { title: "Monitors", page: "Monitors", keywords: "display output" },
            { title: "Devices", page: "Devices", keywords: "input mouse touchpad" },
            { title: "Animations", page: "Animations", keywords: "motion speed" },
            { title: "Curves", page: "Curves", keywords: "bezier animation" },
            { title: "Gestures", page: "Gestures", keywords: "swipe fingers" },
            { title: "Health", page: "Health", keywords: "diagnostics checks" },
            { title: "Logs", page: "Logs", keywords: "journal" },
            { title: "Import / Export", page: "Import / Export", keywords: "bundle backup restore" }
        ]
        if (root.developerMode)
            pages.push({ title: "Developer tools", page: "Developer tools", keywords: "gtk experimental" })
        return pages.map(entry => root.normalizeItem({
            id: "page:" + entry.page,
            kind: "page",
            title: entry.title,
            subtitle: "Go to page",
            keywords: "go page " + entry.title + " " + entry.keywords,
            page: entry.page
        }))
    }

    function settingItems() {
        return [
            { title: "Inner gaps", page: "Look & Feel", keywords: "gaps_in spacing tiled" },
            { title: "Outer gaps", page: "Look & Feel", keywords: "gaps_out spacing edges" },
            { title: "Border size", page: "Look & Feel", keywords: "border thickness" },
            { title: "Corner rounding", page: "Look & Feel", keywords: "rounding radius" },
            { title: "Active opacity", page: "Look & Feel", keywords: "opacity focused" },
            { title: "Inactive opacity", page: "Look & Feel", keywords: "opacity unfocused" },
            { title: "Blur", page: "Look & Feel", keywords: "blur enabled backdrop" },
            { title: "Blur strength", page: "Look & Feel", keywords: "blur size kernel" },
            { title: "Shadows", page: "Look & Feel", keywords: "drop shadow" },
            { title: "Animations", page: "Look & Feel", keywords: "motion enabled" },
            { title: "Active border", page: "Look & Feel", keywords: "border color focused" },
            { title: "Inactive border", page: "Look & Feel", keywords: "border color unfocused" },
            { title: "Dark mode", page: "Config", keywords: "theme light appearance" },
            { title: "Developer mode", page: "Developer tools", keywords: "experimental studios" }
        ].map(entry => root.normalizeItem({
            id: "setting:" + entry.title,
            kind: "setting",
            title: entry.title,
            subtitle: entry.page,
            keywords: "setting " + entry.title + " " + entry.keywords,
            page: entry.page
        }))
    }

    function catalogItems(kind, page, labelKey) {
        const payload = parse(catalog.snapshot(kind))
        const rows = payload.items || []
        const out = []
        for (let i = 0; i < rows.length; ++i) {
            const item = rows[i]
            const title = item.displayName || item.name || item.title || ("Item " + (item.entryId || i))
            out.push(root.normalizeItem({
                id: kind + ":" + (item.entryId !== undefined ? item.entryId : i),
                kind: kind,
                title: title,
                subtitle: item.keys || item.action || item.summary || page,
                keywords: [title, item.keys, item.action, item.submap, item.category, page].join(" "),
                page: page,
                entryId: item.entryId
            }))
        }
        return out
    }

    function submapItems() {
        const payload = parse(submapsBackend.snapshot())
        const rows = payload.submaps || []
        return rows.map(item => root.normalizeItem({
            id: "submap:" + item.entryId,
            kind: "submap",
            title: item.name,
            subtitle: (item.bindCount || 0) + " binds",
            keywords: "submap mode " + item.name + " " + (item.reset || ""),
            page: "Submaps",
            entryId: item.entryId
        }))
    }

    function commandItems() {
        return [
            { id: "cmd:reload", kind: "command", title: "Reload Config", subtitle: "Re-read the current page", keywords: "reload refresh", command: "reload" },
            { id: "cmd:restore", kind: "command", title: "Restore Snapshot", subtitle: "Roll back to the latest backup", keywords: "restore backup undo snapshot", command: "restore" },
            { id: "cmd:conflicts", kind: "command", title: "Show Bind Conflicts", subtitle: "Filter binds that share a chord", keywords: "conflict duplicate keys", command: "conflicts" },
            { id: "cmd:sysinfo", kind: "command", title: "Copy System Info", subtitle: "Hardware and versions for debugging", keywords: "system info clipboard hardware", command: "sysinfo" },
            { id: "cmd:health", kind: "command", title: "Run Health Check", subtitle: "Open diagnostics and refresh", keywords: "health diagnose check", command: "health" },
            { id: "cmd:theme", kind: "command", title: "Toggle Dark Mode", subtitle: "Switch the application theme", keywords: "dark light theme appearance", command: "theme" },
            { id: "cmd:developer", kind: "command", title: "Toggle Developer Mode", subtitle: "Show or hide developer tools", keywords: "developer experimental", command: "developer" }
        ].map(entry => root.normalizeItem(entry))
    }

    function rebuildIndex() {
        if (root.mode === "commands") {
            root.items = commandItems()
            return
        }
        root.items = pageItems()
            .concat(settingItems())
            .concat(catalogItems("binds", "Binds"))
            .concat(submapItems())
            .concat(catalogItems("window_rules", "Window rules"))
            .concat(catalogItems("workspace_rules", "Workspace rules"))
            .concat(catalogItems("layer_rules", "Layer rules"))
            .concat(catalogItems("curves", "Curves"))
    }

    function render(query) {
        const ranked = []
        for (let i = 0; i < root.items.length; ++i) {
            const score = fuzzyScore(query, root.items[i])
            if (score !== null)
                ranked.push({ score: score, item: root.items[i] })
        }
        ranked.sort((a, b) => b.score - a.score || String(a.item.title).localeCompare(String(b.item.title)))
        resultModel.clear()
        const cap = Math.min(80, ranked.length)
        for (let i = 0; i < cap; ++i)
            resultModel.append(ranked[i].item)
        root.selectedIndex = resultModel.count > 0 ? 0 : -1
        resultList.currentIndex = root.selectedIndex
    }

    function openFinder() {
        root.mode = "finder"
        searchField.placeholderText = "Find pages, settings, binds, rules…"
        rebuildIndex()
        searchField.text = ""
        render("")
        root.open()
    }

    function openCommands() {
        root.mode = "commands"
        searchField.placeholderText = "Run a command…"
        rebuildIndex()
        searchField.text = ""
        render("")
        root.open()
    }

    function activateSelected() {
        if (root.selectedIndex < 0 || root.selectedIndex >= resultModel.count)
            return
        const item = resultModel.get(root.selectedIndex)
        root.activated(item)
        root.close()
    }

    onOpened: {
        searchField.forceActiveFocus()
        searchField.selectAll()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        GlassField {
            id: searchField
            Layout.fillWidth: true
            implicitHeight: theme.heightSearch
            darkMode: root.darkMode
            placeholderText: "Find pages, settings, binds, rules…"
            onTextChanged: root.render(text)
            Keys.onDownPressed: {
                if (resultModel.count > 0) {
                    root.selectedIndex = Math.min(resultModel.count - 1, Math.max(0, root.selectedIndex) + 1)
                    resultList.currentIndex = root.selectedIndex
                    resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                }
                event.accepted = true
            }
            Keys.onUpPressed: {
                if (resultModel.count > 0) {
                    root.selectedIndex = Math.max(0, root.selectedIndex - 1)
                    resultList.currentIndex = root.selectedIndex
                    resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                }
                event.accepted = true
            }
            Keys.onReturnPressed: {
                root.activateSelected()
                event.accepted = true
            }
            Keys.onEnterPressed: {
                root.activateSelected()
                event.accepted = true
            }
            Keys.onEscapePressed: {
                root.close()
                event.accepted = true
            }
        }

        ListView {
            id: resultList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: resultModel
            spacing: 4
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: root.selectedIndex
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            delegate: Rectangle {
                required property int index
                required property string title
                required property string subtitle
                width: resultList.width
                height: 48
                radius: theme.radiusControl
                color: index === root.selectedIndex ? theme.selectedFill : hover.hovered ? theme.hoverFill : "transparent"
                border.width: index === root.selectedIndex ? 1 : 0
                border.color: theme.selectedRim

                HoverHandler { id: hover }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 2
                    Text {
                        width: parent.width
                        text: title
                        color: theme.textPrimary
                        font.family: theme.fontUi
                        font.pixelSize: theme.fontBody
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: subtitle
                        color: theme.textMuted
                        font.family: theme.fontUi
                        font.pixelSize: theme.fontMeta
                        elide: Text.ElideRight
                    }
                }

                TapHandler {
                    onTapped: {
                        root.selectedIndex = index
                        root.activateSelected()
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: resultModel.count === 0
                text: "No matches"
                color: theme.textMuted
                font.family: theme.fontUi
                font.pixelSize: theme.fontBody
            }
        }

        Text {
            Layout.fillWidth: true
            text: root.hintText
            color: theme.textMuted
            font.family: theme.fontUi
            font.pixelSize: theme.fontMeta
        }
    }
}
