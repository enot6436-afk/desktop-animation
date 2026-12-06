import QtQuick
import Quickshell
import Quickshell.Wayland

// Invisible full-screen catcher that lives one layer below the panels. A click
// anywhere outside a panel closes it; clicks on the panel itself never reach
// here because the panels are on the Overlay layer.
//
// Top (not Overlay) is what makes it safe: normal windows are below it, the
// figure is below it, and the input/info panels are above it.
PanelWindow {
    id: scrim

    property var targetScreen: null
    property bool opened: false

    signal clicked()

    screen: targetScreen
    visible: opened && targetScreen !== null
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "desktop-animation:scrim"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
        left: true
        right: true
        bottom: true
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: scrim.clicked()
    }
}
