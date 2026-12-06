import QtQuick

// Small confirm/back button shared by the facts panel. It looks like the rest
// of the panel: theme colours, theme radius, no hard-coded palette.
Rectangle {
    id: button

    required property var theme
    property string label: ""
    property bool primary: false
    property bool danger: false

    signal act()

    implicitWidth: actLabel.implicitWidth + 28
    implicitHeight: 34
    radius: button.theme.cornerRadius
    color: button.primary
        ? (button.danger
            ? button.theme.alpha("error", 0.22)
            : button.theme.alpha("primaryContainer", 0.95))
        : button.theme.alpha("surfaceContainerHigh", 0.9)
    border.width: 1
    border.color: button.primary
        ? (button.danger ? button.theme.color("error")
            : button.theme.alpha("primary", 0.7))
        : button.theme.alpha("outlineVariant", 0.8)

    Text {
        id: actLabel
        anchors.centerIn: parent
        text: button.label
        color: button.primary
            ? (button.danger ? button.theme.color("error")
                : button.theme.color("onPrimaryContainer"))
            : button.theme.color("onSurfaceVariant")
        font.family: button.theme.fontFamily
        font.pixelSize: Math.max(10, button.theme.fontPixelSize)
        font.weight: button.primary ? Font.Medium : Font.Normal
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.act()
    }
}
