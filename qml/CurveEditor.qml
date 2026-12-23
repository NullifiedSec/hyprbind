import QtQuick
import dev.hyprbinds.ui

Item {
    id: root

    property bool darkMode: true
    property string curveType: "bezier"
    property real x0: 0.23
    property real y0: 1.0
    property real x1: 0.32
    property real y1: 1.0
    property real mass: 1.0
    property real stiffness: 71.2633
    property real dampening: 15.8273644
    property real previewT: 0
    readonly property var presets: [
        { name: "easeOutQuint", x0: 0.23, y0: 1.0, x1: 0.32, y1: 1.0 },
        { name: "linear", x0: 0.0, y0: 0.0, x1: 1.0, y1: 1.0 },
        { name: "easeInOut", x0: 0.42, y0: 0.0, x1: 0.58, y1: 1.0 },
        { name: "easeOut", x0: 0.0, y0: 0.0, x1: 0.58, y1: 1.0 },
        { name: "easeIn", x0: 0.42, y0: 0.0, x1: 1.0, y1: 1.0 },
        { name: "overshoot", x0: 0.5, y0: 0.9, x1: 0.1, y1: 1.1 },
        { name: "quick", x0: 0.15, y0: 0.0, x1: 0.1, y1: 1.0 },
        { name: "almostLinear", x0: 0.5, y0: 0.5, x1: 0.75, y1: 1.0 }
    ]

    signal edited()

    implicitWidth: width >= 420 ? 420 : 320
    implicitHeight: column.implicitHeight
    HyprbindTheme { id: theme; darkMode: root.darkMode }

    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

    function loadFields(fields) {
        const data = fields || {}
        const type = String(data.type || "bezier").toLowerCase()
        curveType = type === "spring" ? "spring" : "bezier"
        const pts = data.points
        if (pts && pts.length >= 2 && pts[0] && pts[0].length >= 2) {
            x0 = Number(pts[0][0]); y0 = Number(pts[0][1])
            x1 = Number(pts[1][0]); y1 = Number(pts[1][1])
        } else if (pts && pts.length >= 4) {
            x0 = Number(pts[0]); y0 = Number(pts[1]); x1 = Number(pts[2]); y1 = Number(pts[3])
        } else {
            x0 = 0.23; y0 = 1.0; x1 = 0.32; y1 = 1.0
        }
        mass = data.mass !== undefined ? Number(data.mass) : 1.0
        stiffness = data.stiffness !== undefined ? Number(data.stiffness) : 71.2633
        dampening = data.dampening !== undefined ? Number(data.dampening) : 15.8273644
        syncInputs()
        graph.requestPaint()
        previewT = 0
    }

    function toFields() {
        if (curveType === "spring") {
            return {
                type: "spring",
                mass: mass,
                stiffness: stiffness,
                dampening: dampening
            }
        }
        return {
            type: "bezier",
            points: [[x0, y0], [x1, y1]]
        }
    }

    function applyPreset(preset) {
        curveType = "bezier"
        x0 = preset.x0; y0 = preset.y0; x1 = preset.x1; y1 = preset.y1
        syncInputs()
        graph.requestPaint()
        edited()
    }

    function syncInputs() {
        x0Field.text = Number(x0).toFixed(3)
        y0Field.text = Number(y0).toFixed(3)
        x1Field.text = Number(x1).toFixed(3)
        y1Field.text = Number(y1).toFixed(3)
        massField.text = Number(mass).toFixed(4)
        stiffnessField.text = Number(stiffness).toFixed(4)
        dampeningField.text = Number(dampening).toFixed(4)
    }

    function applyNumericInputs() {
        const nx0 = parseFloat(x0Field.text); if (!isNaN(nx0)) x0 = clamp(nx0, 0, 1)
        const ny0 = parseFloat(y0Field.text); if (!isNaN(ny0)) y0 = clamp(ny0, -0.5, 1.5)
        const nx1 = parseFloat(x1Field.text); if (!isNaN(nx1)) x1 = clamp(nx1, 0, 1)
        const ny1 = parseFloat(y1Field.text); if (!isNaN(ny1)) y1 = clamp(ny1, -0.5, 1.5)
        const nm = parseFloat(massField.text); if (!isNaN(nm)) mass = Math.max(0.01, nm)
        const nk = parseFloat(stiffnessField.text); if (!isNaN(nk)) stiffness = Math.max(0.01, nk)
        const nd = parseFloat(dampeningField.text); if (!isNaN(nd)) dampening = Math.max(0, nd)
        graph.requestPaint()
        edited()
    }

    function cubic(t, a, b) {
        const u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }

    function springResponse(t) {
        const m = Math.max(0.01, mass)
        const k = Math.max(0.01, stiffness)
        const c = Math.max(0, dampening)
        const omega0 = Math.sqrt(k / m)
        const zeta = c / (2 * Math.sqrt(k * m))
        const x0s = -1
        const v0 = 0
        let x
        if (zeta < 1) {
            const wd = omega0 * Math.sqrt(1 - zeta * zeta)
            const a = x0s
            const b = (v0 + zeta * omega0 * x0s) / wd
            x = Math.exp(-zeta * omega0 * t) * (a * Math.cos(wd * t) + b * Math.sin(wd * t))
        } else if (Math.abs(zeta - 1) < 1e-6) {
            const a = x0s
            const b = v0 + omega0 * x0s
            x = Math.exp(-omega0 * t) * (a + b * t)
        } else {
            const s = Math.sqrt(zeta * zeta - 1)
            const r1 = -omega0 * (zeta - s)
            const r2 = -omega0 * (zeta + s)
            const a = x0s - (v0 - r1 * x0s) / (r2 - r1)
            const b = (v0 - r1 * x0s) / (r2 - r1)
            x = a * Math.exp(r1 * t) + b * Math.exp(r2 * t)
        }
        return 1 + x
    }

    function plotGeom(w, h) {
        const pad = 28
        return {
            left: pad,
            top: pad,
            width: Math.max(10, w - pad * 2),
            height: Math.max(10, h - pad * 2),
            yMin: -0.5,
            yMax: 1.5
        }
    }

    function toScreen(plot, x, y) {
        const nx = plot.left + clamp(x, 0, 1) * plot.width
        const t = (y - plot.yMin) / (plot.yMax - plot.yMin)
        const ny = plot.top + (1 - t) * plot.height
        return { x: nx, y: ny }
    }

    function fromScreen(plot, sx, sy) {
        const x = clamp((sx - plot.left) / plot.width, 0, 1)
        const t = 1 - ((sy - plot.top) / plot.height)
        const y = plot.yMin + t * (plot.yMax - plot.yMin)
        return { x: x, y: clamp(y, -0.5, 1.5) }
    }

    Component.onCompleted: syncInputs()

    Timer {
        interval: 16
        running: root.visible
        repeat: true
        onTriggered: {
            root.previewT = (root.previewT + 0.012) % 1.15
            graph.requestPaint()
        }
    }

    Column {
        id: column
        width: parent.width
        spacing: 8

        Row {
            spacing: 7
            GlassButton { text: "Bézier"; darkMode: root.darkMode; accent: root.curveType === "bezier"; implicitHeight: 32; onClicked: { root.curveType = "bezier"; graph.requestPaint(); root.edited() } }
            GlassButton { text: "Spring"; darkMode: root.darkMode; accent: root.curveType === "spring"; implicitHeight: 32; onClicked: { root.curveType = "spring"; graph.requestPaint(); root.edited() } }
        }

        Canvas {
            id: graph
            width: Math.max(320, Math.min(parent.width, 420))
            height: 240
            property int dragTarget: 0

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.fillStyle = root.darkMode ? "#14191c" : "#f4f7f8"
                ctx.fillRect(0, 0, width, height)
                const plot = root.plotGeom(width, height)

                ctx.strokeStyle = root.darkMode ? "rgba(255,255,255,0.06)" : "rgba(0,0,0,0.08)"
                ctx.lineWidth = 1
                for (let i = 0; i <= 4; ++i) {
                    const t = i / 4
                    const gx = plot.left + t * plot.width
                    ctx.beginPath(); ctx.moveTo(gx, plot.top); ctx.lineTo(gx, plot.top + plot.height); ctx.stroke()
                    const gyv = plot.yMin + t * (plot.yMax - plot.yMin)
                    const gy = root.toScreen(plot, 0, gyv).y
                    ctx.beginPath(); ctx.moveTo(plot.left, gy); ctx.lineTo(plot.left + plot.width, gy); ctx.stroke()
                }

                const origin = root.toScreen(plot, 0, 0)
                const dest = root.toScreen(plot, 1, 1)
                ctx.strokeStyle = root.darkMode ? "rgba(255,255,255,0.18)" : "rgba(0,0,0,0.18)"
                ctx.strokeRect(origin.x, dest.y, dest.x - origin.x, origin.y - dest.y)

                ctx.strokeStyle = "#f28c40"
                ctx.lineWidth = 2.5
                ctx.beginPath()
                if (root.curveType === "spring") {
                    const duration = 1.6
                    for (let i = 0; i <= 80; ++i) {
                        const t = duration * (i / 80)
                        const y = root.springResponse(t)
                        const sx = plot.left + (t / duration) * plot.width
                        const sy = root.toScreen(plot, 0, y).y
                        if (i === 0) ctx.moveTo(sx, sy); else ctx.lineTo(sx, sy)
                    }
                } else {
                    const c1 = root.toScreen(plot, root.x0, root.y0)
                    const c2 = root.toScreen(plot, root.x1, root.y1)
                    ctx.strokeStyle = "rgba(64, 196, 186, 0.55)"
                    ctx.setLineDash([4, 4])
                    ctx.beginPath(); ctx.moveTo(origin.x, origin.y); ctx.lineTo(c1.x, c1.y); ctx.stroke()
                    ctx.beginPath(); ctx.moveTo(dest.x, dest.y); ctx.lineTo(c2.x, c2.y); ctx.stroke()
                    ctx.setLineDash([])
                    ctx.strokeStyle = "#f28c40"
                    ctx.beginPath()
                    for (let i = 0; i <= 80; ++i) {
                        const t = i / 80
                        const bx = root.cubic(t, root.x0, root.x1)
                        const by = root.cubic(t, root.y0, root.y1)
                        const p = root.toScreen(plot, bx, by)
                        if (i === 0) ctx.moveTo(p.x, p.y); else ctx.lineTo(p.x, p.y)
                    }
                }
                ctx.stroke()

                function dot(pt, r, color) {
                    ctx.fillStyle = color
                    ctx.beginPath(); ctx.arc(pt.x, pt.y, r, 0, Math.PI * 2); ctx.fill()
                }
                if (root.curveType !== "spring") {
                    dot(origin, 5, "#b3b8bd")
                    dot(dest, 5, "#b3b8bd")
                    dot(root.toScreen(plot, root.x0, root.y0), 8, "#40c4ba")
                    dot(root.toScreen(plot, root.x1, root.y1), 8, "#40c4ba")
                }

                const travel = Math.min(1, root.previewT)
                let py
                if (root.curveType === "spring")
                    py = root.springResponse(travel * 1.6)
                else
                    py = root.cubic(travel, root.y0, root.y1)
                const preview = root.toScreen(plot, travel, py)
                dot(preview, 6, "#37d5e9")
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.curveType !== "spring"
                onPressed: mouse => {
                    const plot = root.plotGeom(graph.width, graph.height)
                    const p1 = root.toScreen(plot, root.x0, root.y0)
                    const p2 = root.toScreen(plot, root.x1, root.y1)
                    const d1 = Math.hypot(mouse.x - p1.x, mouse.y - p1.y)
                    const d2 = Math.hypot(mouse.x - p2.x, mouse.y - p2.y)
                    graph.dragTarget = d1 <= 14 ? 1 : d2 <= 14 ? 2 : 0
                }
                onPositionChanged: mouse => {
                    if (!pressed || graph.dragTarget === 0) return
                    const plot = root.plotGeom(graph.width, graph.height)
                    const next = root.fromScreen(plot, mouse.x, mouse.y)
                    if (graph.dragTarget === 1) { root.x0 = next.x; root.y0 = next.y }
                    else { root.x1 = next.x; root.y1 = next.y }
                    root.syncInputs()
                    graph.requestPaint()
                    root.edited()
                }
                onReleased: graph.dragTarget = 0
            }
        }

        Flow {
            width: parent.width
            spacing: 6
            visible: root.curveType === "bezier"
            Repeater {
                model: root.presets
                delegate: GlassButton {
                    required property var modelData
                    text: modelData.name
                    darkMode: root.darkMode
                    implicitHeight: 30
                    onClicked: root.applyPreset(modelData)
                }
            }
        }

        Row {
            spacing: 6
            visible: root.curveType === "bezier"
            Column { spacing: 3; Text { text: "x0"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 } GlassField { id: x0Field; width: 70; darkMode: root.darkMode; placeholderText: "x0"; onEditingFinished: root.applyNumericInputs() } }
            Column { spacing: 3; Text { text: "y0"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 } GlassField { id: y0Field; width: 70; darkMode: root.darkMode; placeholderText: "y0"; onEditingFinished: root.applyNumericInputs() } }
            Column { spacing: 3; Text { text: "x1"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 } GlassField { id: x1Field; width: 70; darkMode: root.darkMode; placeholderText: "x1"; onEditingFinished: root.applyNumericInputs() } }
            Column { spacing: 3; Text { text: "y1"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 } GlassField { id: y1Field; width: 70; darkMode: root.darkMode; placeholderText: "y1"; onEditingFinished: root.applyNumericInputs() } }
        }

        Row {
            spacing: 6
            visible: root.curveType === "spring"
            Column { spacing: 3; Text { text: "mass"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 } GlassField { id: massField; width: 90; darkMode: root.darkMode; placeholderText: "mass"; onEditingFinished: root.applyNumericInputs() } }
            Column { spacing: 3; Text { text: "stiffness"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 } GlassField { id: stiffnessField; width: 110; darkMode: root.darkMode; placeholderText: "stiffness"; onEditingFinished: root.applyNumericInputs() } }
            Column { spacing: 3; Text { text: "dampening"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 } GlassField { id: dampeningField; width: 110; darkMode: root.darkMode; placeholderText: "dampening"; onEditingFinished: root.applyNumericInputs() } }
        }
    }
}
