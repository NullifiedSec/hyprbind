import QtQuick
import QtQuick.Controls

Popup {
    id: editor

    property string kind: "window_rules"
    property bool darkMode: true
    property var catalog: null
    property real hostWidth: 720
    property real hostHeight: 640
    property int entryId: -1
    property int currentStep: 1
    property string ruleName: ""
    property var matchDraft: ({})
    property var effectsDraft: ({})
    property var fieldsDraft: ({})
    property bool syncingJson: false
    property string errorText: ""

    signal status(string message)
    signal saved()

    readonly property bool ruleMode: kind === "window_rules" || kind === "layer_rules"
    readonly property bool layerMode: kind === "layer_rules"

    HyprbindTheme { id: theme; darkMode: editor.darkMode }

    width: Math.min(760, Math.max(320, hostWidth - 28))
    height: Math.min(720, Math.max(420, hostHeight - 24))
    x: Math.round((hostWidth - width) / 2)
    y: Math.round((hostHeight - height) / 2)
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    padding: 0
    Overlay.modal: Rectangle { color: theme.alpha(theme.background, editor.darkMode ? 0.48 : 0.24) }
    background: Rectangle { radius: 18; color: theme.alpha(theme.familyShell, 0.96); border.width: 1; border.color: theme.shellRim }

    function cloneObject(value) {
        if (!value || Array.isArray(value) || typeof value !== "object")
            return {}
        return JSON.parse(JSON.stringify(value))
    }

    function valueText(value) {
        if (value === undefined || value === null)
            return ""
        if (typeof value === "object") {
            if (value.__lua_expr)
                return String(value.__lua_expr)
            return JSON.stringify(value)
        }
        return String(value)
    }

    function coerceValue(text, numeric) {
        const raw = (text || "").trim()
        if (!raw.length)
            return undefined
        if (raw === "true")
            return true
        if (raw === "false")
            return false
        if (numeric && /^-?\d+(\.\d+)?$/.test(raw))
            return Number(raw)
        return raw
    }

    function draftFor(group) {
        if (group === "match")
            return matchDraft
        if (group === "effects")
            return effectsDraft
        return fieldsDraft
    }

    function setDraft(group, next) {
        if (group === "match")
            matchDraft = next
        else if (group === "effects")
            effectsDraft = next
        else
            fieldsDraft = next
    }

    function fieldText(group, key) {
        return valueText(draftFor(group)[key])
    }

    function boolValue(group, key, fallback) {
        const value = draftFor(group)[key]
        if (value === true || value === "true")
            return true
        if (value === false || value === "false")
            return false
        return fallback === true
    }

    function setField(group, key, text, numeric) {
        const next = cloneObject(draftFor(group))
        const value = coerceValue(text, numeric)
        if (value === undefined)
            delete next[key]
        else
            next[key] = value
        setDraft(group, next)
        refreshJsonFromDrafts()
    }

    function setBool(group, key, checked) {
        const next = cloneObject(draftFor(group))
        if (checked)
            next[key] = true
        else
            delete next[key]
        setDraft(group, next)
        refreshJsonFromDrafts()
    }

    function payloadObject() {
        if (ruleMode) {
            return {
                name: ruleName,
                match: cloneObject(matchDraft),
                effects: cloneObject(effectsDraft)
            }
        }
        return { fields: cloneObject(fieldsDraft) }
    }

    function refreshJsonFromDrafts() {
        if (syncingJson)
            return
        syncingJson = true
        jsonDrawer.text = JSON.stringify(payloadObject(), null, 2)
        syncingJson = false
    }

    function applyJsonToDrafts() {
        if (syncingJson)
            return true
        try {
            const parsed = JSON.parse(jsonDrawer.text)
            if (!parsed || Array.isArray(parsed) || typeof parsed !== "object")
                throw new Error("Advanced JSON must be an object")
            if (ruleMode) {
                if (parsed.match !== undefined) {
                    if (!parsed.match || Array.isArray(parsed.match) || typeof parsed.match !== "object")
                        throw new Error("match must be a JSON object")
                    matchDraft = cloneObject(parsed.match)
                }
                if (parsed.effects !== undefined) {
                    if (!parsed.effects || Array.isArray(parsed.effects) || typeof parsed.effects !== "object")
                        throw new Error("effects must be a JSON object")
                    effectsDraft = cloneObject(parsed.effects)
                }
                if (parsed.name !== undefined)
                    ruleName = String(parsed.name || "")
            } else {
                const fields = parsed.fields !== undefined ? parsed.fields : parsed
                if (!fields || Array.isArray(fields) || typeof fields !== "object")
                    throw new Error("fields must be a JSON object")
                fieldsDraft = cloneObject(fields)
            }
            syncAnimationDuration()
            errorText = ""
            return true
        } catch (error) {
            errorText = "Advanced JSON: " + error
            return false
        }
    }

    function parseBridge(raw) {
        try { return JSON.parse(raw) }
        catch (error) { return { ok: false, error: "Invalid Rust bridge response: " + error } }
    }

    function stepLabels() {
        if (kind === "window_rules")
            return ["Target / Matcher", "Behavior / Parameters", "Review & Save"]
        if (kind === "layer_rules")
            return ["Target / Matcher", "Behavior / Parameters", "Review & Save"]
        if (kind === "workspace_rules")
            return ["Target / Matcher", "Behavior / Parameters", "Review & Save"]
        if (kind === "monitors")
            return ["Pick display", "Choose layout", "Review & Save"]
        if (kind === "devices")
            return ["Pick device", "Tune feel", "Review & Save"]
        if (kind === "animations")
            return ["Choose leaf", "Motion feel", "Review & Save"]
        if (kind === "gestures")
            return ["Choose fingers", "Direction", "Review & Save"]
        return ["Target / Matcher", "Behavior / Parameters", "Review & Save"]
    }

    function matcherFields() {
        if (kind === "window_rules") {
            return [
                { group: "match", key: "class", label: "Class (regex)", placeholder: "^kitty$", numeric: false },
                { group: "match", key: "title", label: "Title (regex)", placeholder: "optional title regex", numeric: false }
            ]
        }
        if (kind === "layer_rules") {
            return [
                { group: "match", key: "namespace", label: "Namespace (regex)", placeholder: "waybar", numeric: false }
            ]
        }
        if (kind === "workspace_rules") {
            return [
                { group: "fields", key: "workspace", label: "Workspace", placeholder: "2  or  name:coding  or  w[tv1]", numeric: false },
                { group: "fields", key: "monitor", label: "Monitor", placeholder: "DP-1", numeric: false }
            ]
        }
        if (kind === "monitors") {
            return [
                { group: "fields", key: "output", label: "Output", placeholder: "DP-1 or empty fallback", numeric: false }
            ]
        }
        if (kind === "devices") {
            return [
                { group: "fields", key: "name", label: "Device name", placeholder: "epic-mouse-v1", numeric: false }
            ]
        }
        if (kind === "animations") {
            return [
                { group: "fields", key: "leaf", label: "Leaf", placeholder: "windowsIn", numeric: false }
            ]
        }
        if (kind === "gestures") {
            return [
                { group: "fields", key: "fingers", label: "Fingers", placeholder: "3", numeric: true }
            ]
        }
        return []
    }

    function matcherBools() {
        if (kind === "window_rules") {
            return [
                { group: "match", key: "xwayland", label: "XWayland" },
                { group: "match", key: "float", label: "Floating" },
                { group: "match", key: "fullscreen", label: "Fullscreen" },
                { group: "match", key: "pin", label: "Pinned" },
                { group: "match", key: "focus", label: "Focused" },
                { group: "match", key: "group", label: "Grouped" },
                { group: "match", key: "modal", label: "Modal" }
            ]
        }
        if (kind === "animations")
            return [{ group: "fields", key: "enabled", label: "Enabled", fallback: true }]
        return []
    }

    function behaviorFields() {
        if (kind === "window_rules") {
            return [
                { group: "effects", key: "workspace", label: "Workspace", placeholder: "2", numeric: false },
                { group: "effects", key: "monitor", label: "Monitor", placeholder: "DP-1", numeric: false },
                { group: "effects", key: "move", label: "Move", placeholder: "100 200", numeric: false },
                { group: "effects", key: "size", label: "Size", placeholder: "800 600", numeric: false },
                { group: "effects", key: "opacity", label: "Opacity", placeholder: "0.9 0.7", numeric: false },
                { group: "effects", key: "suppress_event", label: "Suppress event", placeholder: "maximize", numeric: false },
                { group: "effects", key: "border_size", label: "Border size", placeholder: "2", numeric: true },
                { group: "effects", key: "rounding", label: "Rounding", placeholder: "10", numeric: true }
            ]
        }
        if (kind === "layer_rules") {
            return [
                { group: "effects", key: "order", label: "Order", placeholder: "0", numeric: true },
                { group: "effects", key: "animation", label: "Animation", placeholder: "fade", numeric: false }
            ]
        }
        if (kind === "workspace_rules") {
            return [
                { group: "fields", key: "gaps_in", label: "gaps_in", placeholder: "5", numeric: false },
                { group: "fields", key: "gaps_out", label: "gaps_out", placeholder: "20", numeric: false },
                { group: "fields", key: "layout", label: "Layout", placeholder: "dwindle", numeric: false }
            ]
        }
        if (kind === "monitors") {
            return [
                { group: "fields", key: "mode", label: "Mode", placeholder: "preferred / 1920x1080@144", numeric: false },
                { group: "fields", key: "position", label: "Position", placeholder: "auto / 0x0", numeric: false },
                { group: "fields", key: "scale", label: "Scale", placeholder: "1 / auto", numeric: false },
                { group: "fields", key: "transform", label: "Transform", placeholder: "0-7", numeric: true },
                { group: "fields", key: "mirror", label: "Mirror output", placeholder: "DP-2", numeric: false }
            ]
        }
        if (kind === "devices") {
            return [
                { group: "fields", key: "sensitivity", label: "Sensitivity", placeholder: "0.0", numeric: true },
                { group: "fields", key: "kb_layout", label: "Keyboard layout", placeholder: "us", numeric: false },
                { group: "fields", key: "kb_options", label: "Keyboard options", placeholder: "caps:escape", numeric: false }
            ]
        }
        if (kind === "animations") {
            return [
                { group: "fields", key: "bezier", label: "Bezier curve", placeholder: "easeOutQuint", numeric: false },
                { group: "fields", key: "spring", label: "Spring curve", placeholder: "easy", numeric: false },
                { group: "fields", key: "style", label: "Style", placeholder: "popin 87%", numeric: false }
            ]
        }
        if (kind === "gestures") {
            return [
                { group: "fields", key: "direction", label: "Direction", placeholder: "horizontal / vertical / swipe", numeric: false },
                { group: "fields", key: "mods", label: "Mods", placeholder: "SUPER", numeric: false },
                { group: "fields", key: "scale", label: "Scale", placeholder: "1", numeric: true }
            ]
        }
        return []
    }

    function behaviorBools() {
        if (kind === "window_rules") {
            return [
                { group: "effects", key: "float", label: "Float" },
                { group: "effects", key: "tile", label: "Tile" },
                { group: "effects", key: "fullscreen", label: "Fullscreen" },
                { group: "effects", key: "maximize", label: "Maximize" },
                { group: "effects", key: "center", label: "Center" },
                { group: "effects", key: "pin", label: "Pin" },
                { group: "effects", key: "pseudo", label: "Pseudo-tile" },
                { group: "effects", key: "no_focus", label: "No focus" },
                { group: "effects", key: "no_anim", label: "No animation" },
                { group: "effects", key: "no_blur", label: "No blur" },
                { group: "effects", key: "no_shadow", label: "No shadow" },
                { group: "effects", key: "opaque", label: "Opaque" },
                { group: "effects", key: "dim_around", label: "Dim around" },
                { group: "effects", key: "stay_focused", label: "Stay focused" },
                { group: "effects", key: "no_initial_focus", label: "No initial focus" }
            ]
        }
        if (kind === "layer_rules") {
            return [
                { group: "effects", key: "blur", label: "Blur" },
                { group: "effects", key: "no_anim", label: "No animation" },
                { group: "effects", key: "dim_around", label: "Dim around" }
            ]
        }
        if (kind === "workspace_rules") {
            return [
                { group: "fields", key: "default", label: "Default on monitor" },
                { group: "fields", key: "persistent", label: "Persistent" },
                { group: "fields", key: "no_border", label: "No border" },
                { group: "fields", key: "no_shadow", label: "No shadow" }
            ]
        }
        if (kind === "monitors")
            return [{ group: "fields", key: "disabled", label: "Disabled" }]
        if (kind === "devices") {
            return [
                { group: "fields", key: "natural_scroll", label: "Natural scroll" },
                { group: "fields", key: "tap_to_click", label: "Tap to click" },
                { group: "fields", key: "disable_while_typing", label: "Disable while typing" },
                { group: "fields", key: "enabled", label: "Enabled", fallback: true }
            ]
        }
        return []
    }

    function reviewFields() {
        if (kind === "gestures") {
            return [
                { group: "fields", key: "action", label: "Action", placeholder: "workspace / move / …", numeric: false }
            ]
        }
        return []
    }

    function kindTitle() {
        if (kind === "window_rules") return "window rule"
        if (kind === "layer_rules") return "layer rule"
        if (kind === "workspace_rules") return "workspace rule"
        if (kind === "monitors") return "monitor"
        if (kind === "devices") return "device"
        if (kind === "animations") return "animation"
        if (kind === "gestures") return "gesture"
        return "item"
    }

    function summaryLines() {
        const payload = payloadObject()
        const lines = []
        if (ruleMode) {
            lines.push("Name: " + (ruleName.trim().length ? ruleName : "(optional)"))
            lines.push("Match: " + JSON.stringify(payload.match))
            lines.push("Effects: " + JSON.stringify(payload.effects))
        } else {
            lines.push("Fields: " + JSON.stringify(payload.fields))
        }
        return lines.join("\n")
    }

    function openFor(item) {
        entryId = item ? item.entryId : -1
        currentStep = 1
        errorText = ""
        jsonDrawer.expanded = false
        if (ruleMode) {
            ruleName = item ? (item.name || item.displayName || "") : ""
            matchDraft = cloneObject(item ? item.match : {})
            effectsDraft = cloneObject(item ? item.effects : {})
            fieldsDraft = {}
        } else {
            ruleName = ""
            matchDraft = {}
            effectsDraft = {}
            fieldsDraft = cloneObject(item ? item.fields : {})
            if (!item && (kind === "animations" || kind === "devices") && fieldsDraft.enabled === undefined)
                fieldsDraft = Object.assign({}, fieldsDraft, { enabled: true })
            if (!item && kind === "animations" && fieldsDraft.speed === undefined)
                fieldsDraft = Object.assign({}, fieldsDraft, { speed: 5 })
        }
        syncAnimationDuration()
        refreshJsonFromDrafts()
        open()
    }

    function syncAnimationDuration() {
        if (kind !== "animations")
            return
        const speed = fieldsDraft && fieldsDraft.speed !== undefined ? Number(fieldsDraft.speed) : 5
        durationSlider.setDuration(isNaN(speed) ? 5 : speed)
    }

    function goNext() {
        if (jsonDrawer.expanded && !applyJsonToDrafts())
            return
        if (currentStep < 3)
            currentStep += 1
        else
            saveEditor()
    }

    function goBack() {
        if (currentStep > 1)
            currentStep -= 1
    }

    function saveEditor() {
        if (jsonDrawer.expanded && !applyJsonToDrafts())
            return
        if (!catalog) {
            errorText = "Catalog bridge is unavailable."
            return
        }
        const payload = payloadObject()
        if (ruleMode) {
            if (!payload.match || Object.keys(payload.match).length === 0) {
                errorText = "Add at least one matcher before saving."
                currentStep = 1
                return
            }
            if (!payload.effects || Object.keys(payload.effects).length === 0) {
                errorText = "Add at least one behavior before saving."
                currentStep = 2
                return
            }
        } else if (!payload.fields || Object.keys(payload.fields).length === 0) {
            errorText = "Add at least one field before saving."
            return
        }
        const result = parseBridge(catalog.saveItem(kind, entryId, JSON.stringify(ruleMode ? payload : { name: "", fields: payload.fields })))
        if (!result.ok) {
            errorText = result.error || "Save failed."
            status(errorText)
            return
        }
        close()
        saved()
        status(result.message || "Saved.")
    }

    Column {
        anchors.fill: parent
        anchors.margins: editor.hostWidth < 620 ? 16 : 22
        spacing: 10

        Text {
            text: (editor.entryId >= 0 ? "Edit " : "Add ") + editor.kindTitle()
            color: theme.textPrimary
            font.family: "Inter"
            font.pixelSize: 20
            font.weight: Font.DemiBold
        }

        GuidedStepHeader {
            width: parent.width
            darkMode: editor.darkMode
            currentStep: editor.currentStep
            steps: editor.stepLabels()
            onStepClicked: step => editor.currentStep = step
        }

        Flickable {
            id: stepFlick
            width: parent.width
            height: Math.max(180, editor.height - 250 - (jsonDrawer.expanded ? jsonDrawer.areaHeight + 46 : 0))
            contentWidth: width
            contentHeight: stepColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            Column {
                id: stepColumn
                width: parent.width
                spacing: 10

                GuidedField {
                    id: ruleNameField
                    visible: editor.ruleMode && editor.currentStep === 1
                    width: parent.width
                    darkMode: editor.darkMode
                    label: "Rule name"
                    placeholderText: "optional"
                    value: editor.ruleName
                    onEdited: value => {
                        editor.ruleName = value
                        editor.refreshJsonFromDrafts()
                    }
                }

                Text {
                    visible: editor.currentStep === 1
                    width: parent.width
                    text: editor.kind === "window_rules"
                        ? "Choose which windows this rule matches."
                        : editor.kind === "layer_rules"
                            ? "Choose which layer namespace this rule matches."
                            : editor.kind === "workspace_rules"
                                ? "Choose the workspace and optional monitor target."
                                : editor.kind === "monitors"
                                    ? "Pick the display output this monitor block applies to."
                                    : editor.kind === "devices"
                                        ? "Pick the input device to override."
                                        : editor.kind === "animations"
                                            ? "Choose the animation leaf that should move."
                                            : "Choose how many fingers start the gesture."
                    color: theme.textSecondary
                    font.family: "Inter"
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                Repeater {
                    model: editor.currentStep === 1 ? editor.matcherFields() : []
                    delegate: GuidedField {
                        required property var modelData
                        width: stepColumn.width
                        darkMode: editor.darkMode
                        label: modelData.label
                        placeholderText: modelData.placeholder
                        numeric: modelData.numeric === true
                        value: editor.fieldText(modelData.group, modelData.key)
                        onEdited: value => editor.setField(modelData.group, modelData.key, value, modelData.numeric === true)
                    }
                }

                Flow {
                    visible: editor.currentStep === 1 && editor.matcherBools().length > 0
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: editor.currentStep === 1 ? editor.matcherBools() : []
                        delegate: GuidedToggleChip {
                            required property var modelData
                            darkMode: editor.darkMode
                            label: modelData.label
                            checked: editor.boolValue(modelData.group, modelData.key, modelData.fallback === true)
                            onToggled: checked => editor.setBool(modelData.group, modelData.key, checked)
                        }
                    }
                }

                Text {
                    visible: editor.currentStep === 2
                    width: parent.width
                    text: "Set the behavior and parameters that should apply after the target matches."
                    color: theme.textSecondary
                    font.family: "Inter"
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                AnimationDurationSlider {
                    id: durationSlider
                    visible: editor.kind === "animations" && editor.currentStep === 2
                    width: parent.width
                    darkMode: editor.darkMode
                    onEdited: value => editor.setField("fields", "speed", String(value), true)
                }

                Flow {
                    visible: editor.currentStep === 2 && editor.behaviorBools().length > 0
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: editor.currentStep === 2 ? editor.behaviorBools() : []
                        delegate: GuidedToggleChip {
                            required property var modelData
                            darkMode: editor.darkMode
                            label: modelData.label
                            checked: editor.boolValue(modelData.group, modelData.key, modelData.fallback === true)
                            onToggled: checked => editor.setBool(modelData.group, modelData.key, checked)
                        }
                    }
                }

                Repeater {
                    model: editor.currentStep === 2 ? editor.behaviorFields() : []
                    delegate: GuidedField {
                        required property var modelData
                        width: stepColumn.width
                        darkMode: editor.darkMode
                        label: modelData.label
                        placeholderText: modelData.placeholder
                        numeric: modelData.numeric === true
                        value: editor.fieldText(modelData.group, modelData.key)
                        onEdited: value => editor.setField(modelData.group, modelData.key, value, modelData.numeric === true)
                    }
                }

                Text {
                    visible: editor.currentStep === 3
                    width: parent.width
                    text: editor.kind === "gestures"
                        ? "Choose the gesture action, then review the collected fields before saving."
                        : "Review the structured values, then save. Advanced JSON stays available if you need a field that is not listed."
                    color: theme.textSecondary
                    font.family: "Inter"
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                Repeater {
                    model: editor.currentStep === 3 ? editor.reviewFields() : []
                    delegate: GuidedField {
                        required property var modelData
                        width: stepColumn.width
                        darkMode: editor.darkMode
                        label: modelData.label
                        placeholderText: modelData.placeholder
                        numeric: modelData.numeric === true
                        value: editor.fieldText(modelData.group, modelData.key)
                        onEdited: value => editor.setField(modelData.group, modelData.key, value, modelData.numeric === true)
                    }
                }

                Rectangle {
                    visible: editor.currentStep === 3
                    width: parent.width
                    height: reviewText.implicitHeight + 24
                    radius: 12
                    color: theme.alpha(theme.foreground, 0.03)
                    border.width: 1
                    border.color: theme.quietRim

                    Text {
                        id: reviewText
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        text: editor.summaryLines()
                        color: theme.alpha(theme.textSecondary, 0.92)
                        font.family: "monospace"
                        font.pixelSize: 11
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }
        }

        AdvancedJsonDrawer {
            id: jsonDrawer
            width: parent.width
            darkMode: editor.darkMode
            areaHeight: 120
            onEdited: {
                if (!editor.syncingJson)
                    editor.applyJsonToDrafts()
            }
        }

        Text {
            width: parent.width
            visible: editor.errorText.length > 0
            text: editor.errorText
            color: theme.danger
            font.family: "Inter"
            font.pixelSize: 10
            wrapMode: Text.WordWrap
        }

        Row {
            anchors.right: parent.right
            spacing: 8
            GlassButton { text: "Cancel"; darkMode: editor.darkMode; onClicked: editor.close() }
            GlassButton { text: "Back"; darkMode: editor.darkMode; enabled: editor.currentStep > 1; onClicked: editor.goBack() }
            GlassButton {
                text: editor.currentStep < 3 ? "Next" : "Save"
                darkMode: editor.darkMode
                accent: true
                onClicked: editor.goNext()
            }
        }
    }
}
