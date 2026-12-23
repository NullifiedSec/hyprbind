import QtQuick
import QtQuick.Controls
import dev.hyprbinds.ui

Item {
    id: root

    property bool darkMode: true
    property real value: 5
    readonly property real milliseconds: Math.round(value * 100)
    readonly property string readout: Number(value).toFixed(1).replace(/\.0$/, "") + " ds · " + milliseconds + " ms"

    signal edited(real value)

    implicitHeight: 72
    HyprbindTheme { id: theme; darkMode: root.darkMode }

    function setDuration(ds) {
        const next = Math.max(0.5, Math.min(20, Math.round(ds * 2) / 2))
        value = next
        slider.value = next
    }

    Column {
        anchors.fill: parent
        spacing: 6

        Row {
            width: parent.width
            Text {
                width: parent.width - readoutText.width
                text: "Duration"
                color: theme.textPrimary
                font.family: "Inter"
                font.pixelSize: 12
                font.weight: Font.Medium
            }
            Text {
                id: readoutText
                text: root.readout
                color: theme.accent
                font.family: "Inter"
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }

        Slider {
            id: slider
            width: parent.width
            from: 0.5
            to: 20
            stepSize: 0.5
            value: root.value
            onMoved: {
                root.value = value
                root.edited(value)
            }
        }

        Row {
            width: parent.width
            Text { width: parent.width / 2; text: "Faster · 50 ms"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 }
            Text { width: parent.width / 2; horizontalAlignment: Text.AlignRight; text: "Slower · 2s"; color: theme.textSecondary; font.family: "Inter"; font.pixelSize: 10 }
        }
    }
}
