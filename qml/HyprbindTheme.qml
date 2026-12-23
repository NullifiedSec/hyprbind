import QtQuick

QtObject {
    id: theme
    property bool darkMode: true

    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
    function mix(a, b, amount) {
        const t = Math.max(0, Math.min(1, amount))
        return Qt.rgba(
            a.r * (1 - t) + b.r * t,
            a.g * (1 - t) + b.g * t,
            a.b * (1 - t) + b.b * t,
            a.a * (1 - t) + b.a * t
        )
    }

    function pageIcon(page) {
        if (page === "Overview") return "home"
        if (page === "Binds") return "keyboard"
        if (page === "Variables") return "braces"
        if (page === "Environment") return "document"
        if (page === "Submaps") return "grid"
        if (page === "Startup") return "power"
        if (page === "Window rules") return "window"
        if (page === "Workspace rules") return "grid"
        if (page === "Layer rules") return "layers"
        if (page === "Look & Feel") return "diamond"
        if (page === "Config") return "settings"
        if (page === "Monitors") return "monitor"
        if (page === "Devices") return "device"
        if (page === "Animations") return "sparkle"
        if (page === "Curves") return "curve"
        if (page === "Gestures") return "gesture"
        if (page === "Health") return "heart"
        if (page === "Logs") return "logs"
        if (page === "Import / Export") return "transfer"
        if (page === "Developer tools") return "terminal"
        return "document"
    }

    function parseCssColor(value) {
        const raw = String(value || "").trim()
        if (!raw.length)
            return "transparent"
        const rgba = raw.match(/^rgba?\(\s*([0-9a-fA-F]{6,8})\s*\)$/i)
        if (rgba) {
            const hex = rgba[1]
            const r = parseInt(hex.slice(0, 2), 16) / 255
            const g = parseInt(hex.slice(2, 4), 16) / 255
            const b = parseInt(hex.slice(4, 6), 16) / 255
            const a = hex.length === 8 ? parseInt(hex.slice(6, 8), 16) / 255 : 1
            return Qt.rgba(r, g, b, a)
        }
        if (/^#?[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(raw)) {
            const hex = raw.charAt(0) === "#" ? raw.slice(1) : raw
            const r = parseInt(hex.slice(0, 2), 16) / 255
            const g = parseInt(hex.slice(2, 4), 16) / 255
            const b = parseInt(hex.slice(4, 6), 16) / 255
            const a = hex.length === 8 ? parseInt(hex.slice(6, 8), 16) / 255 : 1
            return Qt.rgba(r, g, b, a)
        }
        return raw
    }

    readonly property color background: darkMode ? "#101416" : "#eef3f5"
    readonly property color surface: darkMode ? "#161c1f" : "#f4f7f9"
    readonly property color surfaceHigh: darkMode ? "#1d2529" : "#ffffff"
    readonly property color foreground: darkMode ? "#eef2f3" : "#182328"
    readonly property color muted: darkMode ? "#9fb0b8" : "#506068"
    readonly property color accent: darkMode ? "#37d5e9" : "#168fa3"

    readonly property color textPrimary: foreground
    readonly property color textSecondary: muted
    readonly property color textMuted: muted

    readonly property color surfaceShell: darkMode ? alpha("#101416", 0.80) : alpha("#eef3f5", 0.88)
    readonly property color surfacePanel: darkMode ? alpha("#161c1f", 0.88) : alpha("#f4f7f9", 0.94)
    readonly property color surfaceCard: darkMode ? alpha("#1d2529", 0.92) : alpha("#ffffff", 0.96)
    readonly property color surfaceOverlay: darkMode ? alpha("#1f272b", 0.96) : alpha("#ffffff", 0.98)
    readonly property color hairline: darkMode ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(16 / 255, 20 / 255, 22 / 255, 0.08)

    readonly property color error: darkMode ? "#f2a8a4" : "#a83834"
    readonly property color errorFill: alpha(error, 0.14)
    readonly property color errorBorder: alpha(error, 0.35)
    readonly property color warning: darkMode ? "#ecc47d" : "#946016"
    readonly property color warningFill: alpha(warning, 0.14)
    readonly property color warningBorder: alpha(warning, 0.35)
    readonly property color success: darkMode ? "#94d6ab" : "#266e42"
    readonly property color successFill: alpha(success, 0.14)
    readonly property color successBorder: alpha(success, 0.35)
    readonly property color focusRing: accent
    readonly property int focusRingWidth: 2
    readonly property int focusRingOffset: 2

    readonly property string fontUi: "Inter"
    readonly property string fontCode: "monospace"
    readonly property int fontPageTitle: 20
    readonly property int fontSection: 13
    readonly property int fontBody: 13
    readonly property int fontLabel: 12
    readonly property int fontMeta: 11
    readonly property int fontWeightPageTitle: Font.DemiBold
    readonly property int fontWeightSection: Font.DemiBold
    readonly property int fontWeightBody: Font.Normal
    readonly property int fontWeightLabel: Font.Medium
    readonly property int fontWeightMeta: Font.Normal

    readonly property int space1: 4
    readonly property int space2: 8
    readonly property int space3: 12
    readonly property int space4: 16
    readonly property int space5: 20
    readonly property int space6: 24

    readonly property int radiusChip: 8
    readonly property int radiusControl: 10
    readonly property int radiusCard: 12
    readonly property int radiusPanel: 14
    readonly property int radiusDialog: 14
    readonly property int radiusShellFloating: 12
    readonly property int radiusShellTiled: 0

    readonly property int heightNavItem: 34
    readonly property int heightControl: 34
    readonly property int heightControlCompact: 30
    readonly property int heightSearch: 38
    readonly property int heightTopBar: 48
    readonly property int heightStatusBar: 40

    readonly property color familyShell: surfaceShell
    readonly property color shellFill: surfaceShell
    readonly property color shellRim: hairline
    readonly property color shellTopSpecular: darkMode ? alpha(foreground, 0.034) : alpha(surfaceHigh, 0.70)
    readonly property color shellAccentWash: darkMode ? alpha(accent, 0.018) : "transparent"
    readonly property color shellBottomShade: darkMode ? alpha(accent, 0.028) : "transparent"
    readonly property color shellInnerLine: hairline

    readonly property color toolbarFill: surfacePanel
    readonly property color sidebarFill: surfacePanel
    readonly property color contentFill: surfacePanel
    readonly property color raisedFill: surfaceCard
    readonly property color quietRim: hairline
    readonly property color divider: hairline

    readonly property color controlFill: surfaceCard
    readonly property color controlHover: darkMode ? mix(surfaceCard, accent, 0.08) : mix(surfaceCard, accent, 0.045)
    readonly property color controlPressed: darkMode ? mix(surfaceCard, accent, 0.12) : mix(surfaceCard, accent, 0.065)
    readonly property color controlRim: hairline
    readonly property color controlRimActive: alpha(accent, darkMode ? 0.28 : 0.32)
    readonly property color controlInnerRim: hairline

    readonly property color searchFill: surfaceCard
    readonly property color searchFocusedFill: searchFill
    readonly property color searchRim: hairline
    readonly property color searchFocusRim: alpha(accent, 0.55)
    readonly property color searchSpecular: darkMode ? alpha(foreground, 0.026) : alpha(surfaceHigh, 0.66)
    readonly property color searchSpecularFocus: searchSpecular

    readonly property color hoverFill: darkMode ? alpha(foreground, 0.06) : alpha(foreground, 0.048)
    readonly property color selectedFill: darkMode ? alpha(accent, 0.14) : alpha(accent, 0.10)
    readonly property color selectedRim: alpha(accent, darkMode ? 0.28 : 0.24)
    readonly property color selectedSpecular: hairline

    readonly property color danger: error
    readonly property color dangerFill: errorFill
    readonly property color dangerRim: errorBorder
}
