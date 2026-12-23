import QtQuick

BaseDialog {
    id: root

    property string confirmText: "Confirm"
    property string subject: ""

    title: root.subject.length ? root.subject : "Confirm"
    primaryText: root.confirmText
    cancelText: "Cancel"
    danger: true
}
