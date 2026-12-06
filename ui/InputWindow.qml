import QtQuick
import Quickshell
import Quickshell.Wayland

// Free-form input and the model's answer. This is the only surface that wakes
// Ollama; the action buttons never touch the network. The panel floats above
// the figure on the overlay layer and takes exclusive keyboard focus.
PanelWindow {
    id: win

    required property var theme
    required property var brain
    property var targetScreen: null
    property bool opened: false

    signal submitted(string text)
    signal dismissed()

    readonly property bool busy: brain.busy
    readonly property string question: brain.question

    screen: targetScreen
    visible: opened && targetScreen !== null
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "desktop-animation:input"
    WlrLayershell.keyboardFocus: (win.visible && win.opened)
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    readonly property int outputWidth: win.targetScreen && win.targetScreen.width
        ? win.targetScreen.width : 1920
    readonly property int outputHeight: win.targetScreen && win.targetScreen.height
        ? win.targetScreen.height : 1080
    readonly property int bottomGap: Math.min(232, Math.round(win.outputHeight * 0.3))

    anchors {
        right: true
        bottom: true
    }
    margins {
        right: 24
        bottom: win.bottomGap
    }
    implicitWidth: Math.min(420, Math.max(300, win.outputWidth - 48))
    implicitHeight: Math.min(384, Math.max(240, win.outputHeight - win.bottomGap - 24))

    function submit() {
        if (win.busy)
            return
        const t = field.text.trim()
        if (t.length === 0)
            return
        field.text = ""
        win.submitted(t)
        win.brain.ask(t)
    }

    onOpenedChanged: {
        if (win.opened) {
            field.text = ""
            Qt.callLater(function() { field.forceActiveFocus() })
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: win.theme.cornerRadius
        color: win.theme.alpha("surfaceContainer", 0.98)
        border.width: 1
        border.color: win.theme.alpha("outlineVariant", 0.9)

        Text {
            x: 16
            y: 12
            text: "Свободный ввод"
            color: win.theme.color("onSurfaceVariant")
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(10, Math.round(win.theme.fontPixelSize * 0.82))
            font.weight: Font.Medium
        }

        Item {
            id: closeHit
            width: 30
            height: 30
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.top: parent.top
            anchors.topMargin: 5

            Rectangle {
                anchors.fill: parent
                radius: 15
                color: closeMouse.containsMouse
                    ? win.theme.alpha("surfaceContainerHighest", 0.9)
                    : "transparent"
            }
            Glyph {
                anchors.centerIn: parent
                width: 22
                height: 22
                kind: "close"
                tint: win.theme.color("onSurfaceVariant")
            }
            MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.dismissed()
            }
        }

        Rectangle {
            id: fieldBox
            x: 16
            y: 38
            width: parent.width - 32
            height: 50
            radius: win.theme.cornerRadius
            color: win.theme.alpha("surfaceContainerHigh", 0.95)
            border.width: 1
            border.color: win.theme.alpha("outlineVariant", 0.8)

            TextInput {
                id: field
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                selectByMouse: true
                color: win.theme.color("onSurface")
                selectionColor: win.theme.alpha("primary", 0.35)
                selectedTextColor: win.theme.color("onSurface")
                font.family: win.theme.fontFamily
                font.pixelSize: win.theme.fontPixelSize

                cursorDelegate: Rectangle {
                    width: 2
                    color: win.theme.color("primary")
                }

                onAccepted: win.submit()
                Keys.onEscapePressed: win.dismissed()
            }

            Text {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: Text.AlignVCenter
                visible: field.text.length === 0
                text: win.busy ? "Пока отвечаю — подожди…" : "Напиши, что сделать…"
                color: win.theme.alpha("onSurfaceVariant", 0.7)
                font.family: win.theme.fontFamily
                font.pixelSize: win.theme.fontPixelSize
                elide: Text.ElideRight
            }
        }

        Text {
            x: 16
            y: 96
            width: parent.width - 32
            text: win.brain.statusLine()
            color: (win.brain.online && win.brain.statusKnown
                    && (!win.brain.installed || !win.brain.ollamaUp))
                ? win.theme.color("error")
                : win.theme.alpha("onSurfaceVariant", 0.75)
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.72))
            elide: Text.ElideRight
        }

        Text {
            x: 16
            y: 114
            text: "Enter — отправить · Esc — закрыть"
            color: win.theme.alpha("onSurfaceVariant", 0.65)
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.72))
        }

        Text {
            x: 16
            y: 136
            width: parent.width - 32
            height: 18
            visible: win.question.length > 0
            text: win.question.length > 0 ? "Ты: " + win.question : ""
            color: win.theme.alpha("onSurfaceVariant", 0.9)
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(10, Math.round(win.theme.fontPixelSize * 0.86))
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        Flickable {
            id: answerView
            x: 16
            y: 160
            width: parent.width - 32
            height: parent.height - 160 - 16
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: answerText.height

            onContentHeightChanged: contentY = Math.max(0, contentHeight - height)

            Text {
                id: answerText
                width: answerView.width
                text: win.brain.error.length > 0
                    ? win.brain.error
                    : (win.brain.answer.length > 0
                        ? win.brain.answer
                        : (win.busy ? "Думаю…" : "Спроси что-нибудь о системе…"))
                color: (win.brain.error.length > 0)
                    ? win.theme.color("error")
                    : (win.brain.answer.length > 0
                        ? win.theme.color("onSurface")
                        : win.theme.alpha("onSurfaceVariant", 0.75))
                font.family: win.theme.fontFamily
                font.pixelSize: Math.max(10, win.theme.fontPixelSize)
                lineHeight: 1.18
                wrapMode: Text.WordWrap
            }
        }

        // Thin hairline along the bottom edge while the model speaks. It only
        // animates during a reply, never at idle.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 2
            visible: win.busy
            color: win.theme.alpha("primary", 0.75)

            SequentialAnimation on opacity {
                running: win.busy
                loops: Animation.Infinite
                NumberAnimation {
                    from: 0.30
                    to: 0.85
                    duration: 700
                    easing.type: Easing.InOutQuad
                }
                NumberAnimation {
                    from: 0.85
                    to: 0.30
                    duration: 700
                    easing.type: Easing.InOutQuad
                }
            }
        }
    }
}
