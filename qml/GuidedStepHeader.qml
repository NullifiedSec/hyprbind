import QtQuick

Item {
    id: root

    property bool darkMode: true
    property int currentStep: 1
    property var steps: ["Target / Matcher", "Behavior / Parameters", "Review & Save"]

    signal stepClicked(int step)

    HyprbindTheme { id: theme; darkMode: root.darkMode }

    implicitHeight: 36
    implicitWidth: 280

    Row {
        id: strip
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        spacing: 0

        Repeater {
            model: root.steps.length

            Item {
                id: stepItem
                required property int index
                readonly property int stepNumber: index + 1
                readonly property bool active: root.currentStep === stepNumber
                readonly property bool completed: root.currentStep > stepNumber
                readonly property string label: root.steps[index] || ("Step " + stepNumber)

                width: Math.max(22, (strip.width - Math.max(0, root.steps.length - 1) * 18) / Math.max(1, root.steps.length))
                height: 28

                Rectangle {
                    id: circle
                    width: 22
                    height: 22
                    radius: 11
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    color: stepItem.active
                        ? theme.alpha(theme.accent, 0.20)
                        : stepItem.completed
                            ? theme.alpha(theme.accent, 0.12)
                            : theme.alpha(theme.foreground, 0.065)
                    border.width: 1
                    border.color: stepItem.active || stepItem.completed
                        ? theme.alpha(theme.accent, stepItem.active ? 0.42 : 0.22)
                        : theme.alpha(theme.foreground, 0.08)

                    Text {
                        anchors.centerIn: parent
                        text: stepItem.completed ? "✓" : String(stepItem.stepNumber)
                        color: stepItem.active || stepItem.completed ? theme.accent : theme.alpha(theme.textSecondary, 0.72)
                        font.family: "Inter"
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }

                Text {
                    anchors.left: circle.right
                    anchors.leftMargin: 7
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    text: stepItem.label
                    color: stepItem.active ? theme.textPrimary : theme.alpha(theme.textSecondary, stepItem.completed ? 0.86 : 0.62)
                    font.family: "Inter"
                    font.pixelSize: 10
                    font.weight: stepItem.active ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                    opacity: 0.92
                }

                Rectangle {
                    visible: index < root.steps.length - 1
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 1
                    color: theme.alpha(theme.foreground, 0.10)
                }

                TapHandler {
                    onTapped: {
                        if (stepItem.completed || stepItem.active)
                            root.stepClicked(stepItem.stepNumber)
                    }
                }
            }
        }
    }
}
