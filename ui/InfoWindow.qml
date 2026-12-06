import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Facts panel for the three direct buttons. For monitors it also offers one
// action per output; an action never runs on click: it shows the exact command
// and waits for "Выполнить". The command and the backup are done by
// tools/actions.py, so the panel only renders what the script returns.
PanelWindow {
    id: win

    required property var theme
    property string toolRoot: ""
    property var targetScreen: null
    property bool opened: false
    property bool loading: false
    property string json: ""
    property string error: ""

    signal dismissed()
    signal refreshRequested()
    signal aboutToDisable(string outputName)
    signal layoutSwitchRequested(int index)

    // Confirmation flow. Only one of these stages is visible at a time.
    property var plan: null
    property string planError: ""
    property bool planning: false
    property bool applying: false
    property var result: null
    property string resultError: ""

    readonly property bool hasOverlay: planning || plan !== null
        || planError.length > 0 || applying || result !== null
        || resultError.length > 0

    // Parsing in a binding keeps a half-written payload from crashing the
    // panel: on a bad parse there is simply no document yet.
    readonly property var doc: {
        if (!json)
            return null
        try {
            return JSON.parse(json)
        } catch (e) {
            return null
        }
    }
    readonly property var sections: doc && doc.sections ? doc.sections : []
    readonly property var actions: doc && doc.actions ? doc.actions : []
    readonly property string actionNote: doc && doc.actionNote ? doc.actionNote : ""
    readonly property string problem: win.error.length > 0
        ? win.error
        : (doc && doc.error ? String(doc.error) : "")
    readonly property string heading: doc && doc.title
        ? doc.title
        : (loading ? "Читаю…" : "Сведения")
    readonly property string note: doc && doc.note ? doc.note : ""

    screen: targetScreen
    visible: opened && targetScreen !== null
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "desktop-animation:info"
    WlrLayershell.keyboardFocus: (win.visible && win.opened)
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    readonly property int outputWidth: win.targetScreen && win.targetScreen.width
        ? win.targetScreen.width : 1920
    readonly property int outputHeight: win.targetScreen && win.targetScreen.height
        ? win.targetScreen.height : 1080
    readonly property int bottomGap: Math.min(232, Math.round(win.outputHeight * 0.3))
    readonly property int panelMax: Math.max(190,
        Math.min(620, win.outputHeight - win.bottomGap - 24))

    anchors {
        right: true
        bottom: true
    }
    margins {
        right: 24
        bottom: win.bottomGap
    }
    implicitWidth: Math.min(460, Math.max(300, win.outputWidth - 48))
    implicitHeight: Math.min(win.panelMax, Math.max(190, 64 + column.implicitHeight
        + (actionFooter.visible ? actionFooter.height + 12 : 0) + 40))

    onOpenedChanged: {
        if (win.opened) {
            reset()
            Qt.callLater(function() { keyCatcher.forceActiveFocus() })
        } else {
            reset()
        }
    }

    function reset() {
        win.plan = null
        win.planError = ""
        win.planning = false
        win.applying = false
        win.result = null
        win.resultError = ""
    }

    function runPlan(actionId) {
        const parts = String(actionId).split(":")
        if (parts.length !== 2 || parts[0] === "" || parts[1] === "")
            return
        win.plan = null
        win.planError = ""
        win.planning = true
        win.applying = false
        win.result = null
        win.resultError = ""
        planProc.actionName = parts[0]
        planProc.targetOutput = parts[1]
        planProc.running = false
        planProc.running = true
    }

    function cancelOverlay() {
        if (win.applying)
            return
        win.plan = null
        win.planError = ""
        win.planning = false
        win.result = null
        win.resultError = ""
    }

    function confirm() {
        if (!win.plan || win.applying)
            return
        // Disabling the output this panel sits on would take the panel with it.
        // The shell moves it before the command runs.
        if (win.plan.action === "disable")
            win.aboutToDisable(win.plan.output)
        win.applying = true
        applyProc.actionName = win.plan.action
        applyProc.targetOutput = win.plan.output
        applyProc.running = false
        applyProc.running = true
    }

    Rectangle {
        anchors.fill: parent
        radius: win.theme.cornerRadius
        color: win.theme.alpha("surfaceContainer", 0.98)
        border.width: 1
        border.color: win.theme.alpha("outlineVariant", 0.9)

        Text {
            x: 18
            y: 12
            width: parent.width - 56
            text: win.heading
            color: win.theme.color("onSurface")
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(11, Math.round(win.theme.fontPixelSize * 1.08))
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        Text {
            x: 18
            y: 36
            width: parent.width - 56
            visible: win.note.length > 0
            text: win.note
            color: win.theme.alpha("onSurfaceVariant", 0.72)
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.72))
            elide: Text.ElideRight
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

        Text {
            x: 18
            y: 64
            width: parent.width - 36
            visible: !win.hasOverlay && win.loading
            text: "Читаю данные…"
            color: win.theme.alpha("onSurfaceVariant", 0.8)
            font.family: win.theme.fontFamily
            font.pixelSize: win.theme.fontPixelSize
        }

        Text {
            x: 18
            y: 64
            width: parent.width - 36
            visible: !win.hasOverlay && !win.loading && win.problem.length > 0
            text: win.problem
            color: win.theme.color("error")
            wrapMode: Text.WordWrap
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(10, win.theme.fontPixelSize)
        }

        Flickable {
            id: view
            x: 18
            y: 64
            width: parent.width - 36
            height: parent.height - 64 - 34
                - (actionFooter.visible ? actionFooter.height + 12 : 0)
            clip: true
            visible: !(!win.hasOverlay && win.loading)
                && !(!win.hasOverlay && win.problem.length > 0)
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: column.implicitHeight

            Column {
                id: column
                width: view.width
                spacing: 18

                // --- read-only sections -----------------------------------
                Repeater {
                    model: win.hasOverlay ? [] : win.sections

                    delegate: Column {
                        required property var modelData
                        width: column.width
                        spacing: 8

                        Text {
                            text: modelData.title
                            color: win.theme.color("primary")
                            font.family: win.theme.fontFamily
                            font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.76))
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.6
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: win.theme.alpha("outlineVariant", 0.45)
                        }

                        Repeater {
                            model: modelData.rows

                            delegate: Row {
                                required property var modelData
                                width: column.width
                                spacing: 12

                                Text {
                                    id: label
                                    width: Math.round(parent.width * 0.38)
                                    text: modelData.label
                                    color: win.theme.alpha("onSurfaceVariant", 0.86)
                                    wrapMode: Text.WordWrap
                                    font.family: win.theme.fontFamily
                                    font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.84))
                                }

                                Column {
                                    width: parent.width - label.width - 12
                                    spacing: 2

                                    Text {
                                        width: parent.width
                                        text: modelData.value
                                        color: win.theme.color("onSurface")
                                        wrapMode: Text.WordWrap
                                        font.family: win.theme.fontFamily
                                        font.pixelSize: Math.max(10, win.theme.fontPixelSize)
                                    }

                                    Text {
                                        width: parent.width
                                        visible: text.length > 0
                                        text: modelData.note || ""
                                        color: win.theme.alpha("onSurfaceVariant", 0.66)
                                        wrapMode: Text.WordWrap
                                        font.family: win.theme.fontFamily
                                        font.pixelSize: Math.max(8, Math.round(win.theme.fontPixelSize * 0.7))
                                    }
                                }
                            }
                        }
                    }
                }

                // --- confirmation -----------------------------------------
                Column {
                    width: column.width
                    spacing: 10
                    visible: win.planning

                    Text {
                        text: "Готовлю команду…"
                        color: win.theme.alpha("onSurfaceVariant", 0.8)
                        font.family: win.theme.fontFamily
                        font.pixelSize: win.theme.fontPixelSize
                    }
                }

                Column {
                    width: column.width
                    spacing: 10
                    visible: !win.planning && win.planError.length > 0

                    Text {
                        width: parent.width
                        text: "Нельзя выполнить"
                        color: win.theme.color("error")
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(11, win.theme.fontPixelSize)
                        font.weight: Font.Medium
                    }
                    Text {
                        width: parent.width
                        text: win.planError
                        color: win.theme.alpha("onSurfaceVariant", 0.9)
                        wrapMode: Text.WordWrap
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.86))
                    }
                    ConfirmButton {
                        theme: win.theme
                        label: "Назад"
                        primary: false
                        onAct: win.cancelOverlay()
                    }
                }

                Column {
                    width: column.width
                    spacing: 10
                    visible: !win.planning && win.plan !== null && !win.applying
                        && win.result === null && win.resultError.length === 0

                    Text {
                        width: parent.width
                        text: win.plan ? win.plan.title : ""
                        color: win.theme.color("onSurface")
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(11, Math.round(win.theme.fontPixelSize * 1.04))
                        font.weight: Font.Medium
                        wrapMode: Text.WordWrap
                    }

                    Repeater {
                        model: win.plan ? win.plan.effects : []

                        delegate: Text {
                            required property var modelData
                            width: column.width
                            text: "• " + modelData
                            color: win.theme.alpha("onSurfaceVariant", 0.9)
                            wrapMode: Text.WordWrap
                            font.family: win.theme.fontFamily
                            font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.86))
                        }
                    }

                    Text {
                        width: parent.width
                        text: "Точная команда"
                        color: win.theme.color("primary")
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(8, Math.round(win.theme.fontPixelSize * 0.7))
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.5
                    }

                    Rectangle {
                        width: parent.width
                        height: cmdLabel.implicitHeight + 16
                        radius: win.theme.cornerRadius
                        color: win.theme.alpha("surfaceContainerHighest", 0.9)
                        border.width: 1
                        border.color: win.theme.alpha("outlineVariant", 0.7)

                        Text {
                            id: cmdLabel
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            text: win.plan ? win.plan.command : ""
                            color: win.theme.color("onSurfaceVariant")
                            wrapMode: Text.WrapAnywhere
                            font.family: win.theme.fontFamily
                            font.pixelSize: Math.max(8, Math.round(win.theme.fontPixelSize * 0.7))
                        }
                    }

                    Text {
                        width: parent.width
                        text: win.plan && win.plan.backupsNote
                            ? win.plan.backupsNote
                            : (win.plan && win.plan.backups
                                && win.plan.backups.length > 0
                                ? "Сначала сохраню копии: "
                                    + win.plan.backups.join(", ")
                                    + " (" + win.plan.backupSuffix + ")"
                                : "Копировать нечего: конфиг ещё не создан.")
                        color: win.theme.alpha("onSurfaceVariant", 0.62)
                        wrapMode: Text.WordWrap
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(8, Math.round(win.theme.fontPixelSize * 0.68))
                    }

                    Text {
                        width: parent.width
                        visible: win.plan !== null
                            && win.plan.warning !== undefined
                            && win.plan.warning.length > 0
                        text: win.plan ? win.plan.warning : ""
                        color: win.theme.color("error")
                        wrapMode: Text.WordWrap
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.82))
                    }

                    Item { width: 1; height: 2 }

                    Row {
                        spacing: 10
                        width: parent.width

                        ConfirmButton {
                            theme: win.theme
                            width: Math.round((column.width - 10) / 2)
                            label: win.plan && win.plan.confirmLabel
                                ? win.plan.confirmLabel
                                : (win.plan && win.plan.action === "disable"
                                    ? "Выключить" : "Включить")
                            danger: win.plan !== null && win.plan.action === "disable"
                            primary: true
                            onAct: win.confirm()
                        }
                        ConfirmButton {
                            theme: win.theme
                            width: Math.round((column.width - 10) / 2)
                            label: "Отмена"
                            primary: false
                            onAct: win.cancelOverlay()
                        }
                    }
                }

                // --- applying ---------------------------------------------
                Column {
                    width: column.width
                    spacing: 10
                    visible: win.applying

                    Text {
                        text: "Выполняю команду…"
                        color: win.theme.color("primary")
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(11, win.theme.fontPixelSize)
                        font.weight: Font.Medium
                    }
                    Text {
                        width: parent.width
                        text: win.plan ? win.plan.command : ""
                        color: win.theme.alpha("onSurfaceVariant", 0.7)
                        wrapMode: Text.WrapAnywhere
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(8, Math.round(win.theme.fontPixelSize * 0.7))
                    }
                }

                // --- result -----------------------------------------------
                Column {
                    width: column.width
                    spacing: 10
                    visible: !win.applying && (win.result !== null
                        || win.resultError.length > 0)

                    Text {
                        width: parent.width
                        text: win.result
                            ? win.result.message
                            : "Не получилось"
                        color: win.result ? win.theme.color("primary")
                            : win.theme.color("error")
                        wrapMode: Text.WordWrap
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(11, win.theme.fontPixelSize)
                        font.weight: Font.Medium
                    }

                    Text {
                        width: parent.width
                        text: win.result ? win.result.note : win.resultError
                        color: win.theme.alpha("onSurfaceVariant", 0.9)
                        wrapMode: Text.WordWrap
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.86))
                    }

                    Text {
                        width: parent.width
                        visible: win.result !== null
                            && win.result.backups
                            && win.result.backups.length > 0
                        text: win.result
                            ? "Копии: " + win.result.backups.join(", ")
                            : ""
                        color: win.theme.alpha("onSurfaceVariant", 0.6)
                        wrapMode: Text.WordWrap
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(8, Math.round(win.theme.fontPixelSize * 0.68))
                    }

                    ConfirmButton {
                        theme: win.theme
                        label: "Закрыть"
                        primary: true
                        onAct: win.dismissed()
                    }
                }
            }
        }

        // Actions sit in a fixed footer so "выключить монитор" is visible
        // without scrolling past the facts list.
        Column {
            id: actionFooter
            x: 18
            width: parent.width - 36
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 34
            spacing: 8
            visible: !win.hasOverlay && win.actions.length > 0

            Text {
                text: "Действия"
                color: win.theme.color("primary")
                font.family: win.theme.fontFamily
                font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.76))
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
            }

            Text {
                width: parent.width
                visible: win.actionNote.length > 0
                text: win.actionNote
                color: win.theme.alpha("onSurfaceVariant", 0.66)
                wrapMode: Text.WordWrap
                font.family: win.theme.fontFamily
                font.pixelSize: Math.max(8, Math.round(win.theme.fontPixelSize * 0.7))
            }

            Repeater {
                model: win.actions

                delegate: Rectangle {
                    required property var modelData
                    width: actionFooter.width
                    height: 38
                    radius: win.theme.cornerRadius
                    color: win.theme.alpha(
                        modelData.kind === "danger"
                            ? "surfaceContainerHigh" : "primaryContainer", 0.8)
                    border.width: 1
                    border.color: win.theme.alpha(
                        modelData.kind === "danger" ? "error" : "primary", 0.5)

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: modelData.kind === "danger"
                            ? win.theme.color("error")
                            : win.theme.color("onPrimaryContainer")
                        font.family: win.theme.fontFamily
                        font.pixelSize: Math.max(10, win.theme.fontPixelSize)
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const id = String(modelData.id)
                            const parts = id.split(":")
                            // Layout switching is instant, like Alt+Shift:
                            // no command overlay, no extra click. Everything
                            // that edits a file still goes through runPlan().
                            if (parts.length === 2 && parts[0] === "layout") {
                                win.layoutSwitchRequested(parseInt(parts[1]))
                                return
                            }
                            win.runPlan(id)
                        }
                    }
                }
            }
        }

        Text {
            x: 18
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 10
            text: win.applying ? "Ждём ответа…"
                : win.hasOverlay ? "Esc — назад" : "Esc — закрыть"
            color: win.theme.alpha("onSurfaceVariant", 0.6)
            font.family: win.theme.fontFamily
            font.pixelSize: Math.max(9, Math.round(win.theme.fontPixelSize * 0.72))
        }

        // Keyboard focus lives here so Esc works without a text field.
        Item {
            id: keyCatcher
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: {
                if (win.applying)
                    return
                if (win.result !== null || win.resultError.length > 0)
                    win.dismissed()
                else if (win.hasOverlay)
                    win.cancelOverlay()
                else
                    win.dismissed()
            }
        }
    }

    Process {
        id: planProc
        property string actionName: ""
        property string targetOutput: ""
        running: false
        command: ["python3", win.toolRoot + "/tools/actions.py",
            "plan", planProc.actionName, planProc.targetOutput]

        stdout: StdioCollector {
            onStreamFinished: {
                if (!win.planning)
                    return
                const text = this.text.trim()
                try {
                    const reply = JSON.parse(text)
                    if (reply && reply.ok) {
                        win.plan = reply
                        win.planError = ""
                    } else {
                        win.planError = reply && reply.error
                            ? reply.error : "Скрипт отказался без причины."
                    }
                } catch (e) {
                    win.planError = "Не удалось разобрать ответ: " + text
                }
                win.planning = false
            }
        }
        stderr: StdioCollector {
            id: planErr
        }
        onExited: (exitCode) => {
            if (win.planning && exitCode !== 0) {
                const detail = planErr.text.trim()
                win.planError = detail.length > 0
                    ? detail : "Скрипт завершился с кодом " + exitCode
                win.planning = false
            }
        }
    }

    Process {
        id: applyProc
        property string actionName: ""
        property string targetOutput: ""
        running: false
        command: ["python3", win.toolRoot + "/tools/actions.py",
            "apply", applyProc.actionName, applyProc.targetOutput]

        stdout: StdioCollector {
            onStreamFinished: {
                if (!win.applying)
                    return
                const text = this.text.trim()
                try {
                    const reply = JSON.parse(text)
                    if (reply && reply.ok) {
                        win.result = reply
                        win.resultError = ""
                    } else if (reply && reply.error) {
                        win.resultError = reply.error
                        win.result = null
                    } else {
                        win.result = reply
                        win.resultError = reply && reply.message ? "" : "Пустой ответ."
                    }
                } catch (e) {
                    win.resultError = "Не удалось разобрать ответ: " + text
                    win.result = null
                }
                win.applying = false
                win.refreshRequested()
            }
        }
        stderr: StdioCollector {
            id: applyErr
        }
        onExited: (exitCode) => {
            if (win.applying && exitCode !== 0) {
                const detail = applyErr.text.trim()
                win.resultError = detail.length > 0
                    ? detail : "Скрипт завершился с кодом " + exitCode
                win.result = null
                win.applying = false
                win.refreshRequested()
            }
        }
    }
}
