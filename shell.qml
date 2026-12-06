import QtQuick
import Quickshell
import Quickshell.Io
import "ui"

// Standalone desktop companion. It is its own Quickshell config and does not
// touch Ryoku's shipped files; the palette and shape tokens are read from the
// files the Ryoku daemon already owns.
ShellRoot {
    id: root

    property bool inputOpen: false
    property var inputScreen: null

    // Read-only facts panel behind the three action buttons.
    property bool infoOpen: false
    property var infoScreen: null
    property string infoTopic: ""
    property string infoJson: ""
    property string infoError: ""
    property bool infoLoading: false

    readonly property var outputs: Quickshell.screens
    // start.sh always exports this. For a manual `qs -p`, resolve the config
    // directory from this file, so a git clone works from any folder.
    readonly property string projectDir: {
        const env = Quickshell.env("DESKTOP_ANIMATION_HOME")
        if (env)
            return env
        const url = String(Qt.resolvedUrl("."))
        const path = decodeURIComponent(url.replace(/^file:\/\//, ""))
        return path.length > 1 ? path.replace(/\/+$/, "") : path
    }
    readonly property string infoTool: root.projectDir + "/tools/info.py"

    // Used by the debug IPC and as the default target for a synthetic question.
    // The figure itself is built once per connected output below.
    readonly property var targetScreen: {
        const list = Quickshell.screens
        const want = Quickshell.env("DESKTOP_ANIMATION_SCREEN")
        if (want) {
            const hit = list.find(s => s.name === want)
            if (hit)
                return hit
        }
        return list.find(s => s.x === 0 && s.y === 0) ?? list[0] ?? null
    }

    onOutputsChanged: console.log("[shell] outputs = "
        + root.outputs.map(s => s.name).join(", "))
    onTargetScreenChanged: console.log("[shell] debug target = "
        + (targetScreen ? targetScreen.name : "none"))

    // Each opening starts a clean conversation, so a new question is not
    // haunted by the previous one. Only one panel is open at a time.
    function openInput(screen) {
        const s = screen || root.targetScreen
        if (!s)
            return
        root.closeInfo()
        brainClient.reset()
        // The model may have been pulled while the shell was already running,
        // so refresh the cached status before the panel says "не скачана".
        brainClient.refreshStatus()
        root.inputScreen = s
        root.inputOpen = true
    }

    function closeInput() {
        brainClient.cancel()
        root.inputOpen = false
    }

    // Read-only topics: system, monitors, layout. Runs a local script; no
    // network, no model, no confirmation needed because nothing changes.
    function openInfo(topic, screen) {
        const s = screen || root.targetScreen
        if (!s)
            return
        root.closeInput()
        root.infoTopic = topic
        root.infoScreen = s
        root.infoJson = ""
        root.infoError = ""
        root.infoLoading = true
        root.infoOpen = true
        infoProc.topic = topic
        infoProc.running = false
        infoProc.running = true
    }

    function reloadInfo() {
        if (!root.infoOpen || root.infoTopic.length === 0)
            return
        root.infoJson = ""
        root.infoError = ""
        root.infoLoading = true
        infoProc.running = false
        infoProc.running = true
    }

    function closeInfo() {
        root.infoOpen = false
        root.infoLoading = false
        root.infoError = ""
    }

    // A disable action on the output that hosts the panel would take the panel
    // with it mid-command. Move the panel to the other output first; the
    // applying/result state lives in the window, not in the screen.
    function moveInfoAwayFrom(name) {
        if (!root.infoScreen || root.infoScreen.name !== name)
            return
        const other = root.outputs.find(s => s.name !== name)
        if (other)
            root.infoScreen = other
    }

    function dismissOn(screen) {
        if (root.inputOpen && root.inputScreen === screen)
            root.closeInput()
        if (root.infoOpen && root.infoScreen === screen)
            root.closeInfo()
    }

    function figureOn(screen) {
        const list = figures.instances
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].targetScreen === screen)
                return list[i]
        }
        return null
    }

    PaletteStore {
        id: store
    }

    Brain {
        id: brainClient
    }

    // Live keyboard layout. One instance feeds every figure's badge and the
    // quick-switch buttons in the layout panel.
    LayoutState {
        id: keyLayout
    }

    Connections {
        target: keyLayout
        function onSwitched(command, name) {
            if (root.infoOpen && root.infoTopic === "layout")
                root.reloadInfo()
        }
    }

    // Switching a layout is the same kind of action as Alt+Shift: it changes
    // the session, not a file, so it does not need the confirmation overlay.
    function switchLayout(index) {
        keyLayout.switchTo(index)
    }

    // One figure per enabled output. Variants is the Quickshell type for models
    // of windows; a Repeater only handles ordinary items. Disable a monitor in
    // Ryoku and its figure leaves with the output, enable it and it returns.
    Variants {
        id: figures
        model: root.outputs

        delegate: FigureWindow {
            required property var modelData

            theme: store
            targetScreen: modelData
            layoutState: keyLayout
            outputCount: root.outputs.length
            busy: brainClient.busy
            panelOpen: root.inputOpen && root.inputScreen === modelData
            infoOpen: root.infoOpen && root.infoScreen === modelData

            onInputRequested: root.openInput(modelData)
            onActionRequested: function(actionId) {
                root.openInfo(actionId, modelData)
            }
            onDismissRequested: root.dismissOn(modelData)
        }
    }

    InputWindow {
        theme: store
        brain: brainClient
        targetScreen: root.inputScreen
        opened: root.inputOpen && root.inputScreen !== null

        onDismissed: root.closeInput()
        onSubmitted: function(text) {
            console.log("[input] " + text)
        }
    }

    InfoWindow {
        id: infoWin
        theme: store
        toolRoot: root.projectDir
        targetScreen: root.infoScreen
        opened: root.infoOpen && root.infoScreen !== null
        loading: root.infoLoading
        json: root.infoJson
        error: root.infoError

        onDismissed: root.closeInfo()
        onRefreshRequested: root.reloadInfo()
        onAboutToDisable: (name) => root.moveInfoAwayFrom(name)
        onLayoutSwitchRequested: (index) => root.switchLayout(index)
    }

    // A click anywhere outside a panel closes it. One catcher per output, on
    // the layer between normal windows and the panels.
    Variants {
        model: root.outputs

        delegate: Scrim {
            required property var modelData

            targetScreen: modelData
            opened: root.inputOpen || root.infoOpen
            onClicked: {
                root.closeInput()
                root.closeInfo()
            }
        }
    }

    // The facts script is read-only and finishes in milliseconds. Keeping the
    // Process declared once avoids spawning a shell per button press.
    Process {
        id: infoProc
        property string topic: ""
        running: false
        command: ["python3", root.infoTool, infoProc.topic]

        stdout: StdioCollector {
            onStreamFinished: {
                if (root.infoLoading) {
                    root.infoJson = this.text
                    root.infoLoading = false
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const t = this.text.trim()
                if (t.length > 0)
                    console.log("[info] " + t)
            }
        }
        onExited: (exitCode) => {
            if (exitCode !== 0) {
                root.infoError = "Не удалось прочитать данные (код " + exitCode + ")."
                root.infoJson = ""
                root.infoLoading = false
            } else if (root.infoJson.length === 0) {
                root.infoError = "Скрипт вернул пустой ответ."
                root.infoLoading = false
            }
        }
    }

    // Small control surface for hotkeys and for testing without a mouse.
    IpcHandler {
        target: "desktopAnimation"

        function status(): string {
            const figure = root.figureOn(root.targetScreen)
            return "screens=" + figures.instances.length
                + " inputOpen=" + root.inputOpen
                + " inputScreen=" + (root.inputScreen ? root.inputScreen.name : "none")
                + " infoOpen=" + root.infoOpen
                + " infoTopic=" + root.infoTopic
                + " infoScreen=" + (root.infoScreen ? root.infoScreen.name : "none")
                + " brain=" + (brainClient.online ? "online" : "offline")
                + " model=" + (brainClient.installed ? "installed" : "missing")
                + " busy=" + brainClient.busy
                + " " + (figure ? figure.statusText() : "no figure")
        }

        // Opens or closes the fan on every output, so a two-monitor check is
        // one command instead of two.
        function fan(): string {
            const list = figures.instances
            const anyOpen = list.length > 0 && list[0].fanOpen
            for (let i = 0; i < list.length; i++) {
                if (!list[i])
                    continue
                if (anyOpen)
                    list[i].closeFan()
                else
                    list[i].openFan()
            }
            return "figures=" + list.length + " fan=" + !anyOpen
        }

        function input(): string {
            if (root.inputOpen)
                root.closeInput()
            else
                root.openInput()
            return "inputOpen=" + root.inputOpen
        }

        // Test hook: ask without typing.
        function ask(text: string): string {
            if (!root.inputOpen)
                root.openInput()
            brainClient.ask(text)
            return "asked"
        }

        // Test hook for the read-only buttons: info system|monitors|layout.
        function info(topic: string): string {
            root.openInfo(topic)
            return "info=" + root.infoTopic + " loading=" + root.infoLoading
        }

        // Same panel, but explicitly on one output. The real buttons pass the
        // screen they were clicked on; this is the headless equivalent.
        function infoOn(topic: string, screenName: string): string {
            const hit = root.outputs.find(s => s.name === screenName)
            root.openInfo(topic, hit || null)
            return "info=" + root.infoTopic
                + " screen=" + (root.infoScreen ? root.infoScreen.name : "none")
        }

        // Test hook for the confirmation flow: action disable:HDMI-A-2
        function action(id: string): string {
            if (!root.infoOpen)
                root.openInfo("monitors")
            infoWin.runPlan(id)
            return "planning=" + infoWin.planning
        }

        function actionState(): string {
            return "planning=" + infoWin.planning
                + " applying=" + infoWin.applying
                + " title=" + JSON.stringify(infoWin.plan ? infoWin.plan.title : "")
                + " command=" + JSON.stringify(infoWin.plan ? infoWin.plan.command : "")
                + " planError=" + JSON.stringify(infoWin.planError)
                + " result=" + JSON.stringify(infoWin.result ? infoWin.result.message : "")
                + " resultError=" + JSON.stringify(infoWin.resultError)
        }

        // Every figure, not only the debug target.
        function figuresState(): string {
            const list = figures.instances
            let out = []
            for (let i = 0; i < list.length; i++)
                out.push((list[i].screen ? list[i].screen.name : "none")
                    + " target=" + (list[i].targetScreen ? list[i].targetScreen.name : "none")
                    + "{" + list[i].statusText() + "}")
            return out.join(" || ")
        }

        function layoutInfo(): string {
            return "ready=" + keyLayout.ready
                + " usable=" + keyLayout.usable
                + " device=" + keyLayout.device
                + " codes=" + keyLayout.codes.join(",")
                + " active=" + keyLayout.activeIndex
                + " code=" + keyLayout.activeCode
                + " keymap=" + keyLayout.keymap
                + " busy=" + keyLayout.busy
        }

        function layoutNext(): string {
            keyLayout.next()
            return "busy=" + keyLayout.busy
        }

        function layoutTo(index: int): string {
            root.switchLayout(index)
            return "busy=" + keyLayout.busy
        }

        function kick(name: string): string {
            const hit = root.outputs.find(s => s.name === name)
            const fig = hit ? root.figureOn(hit) : null
            if (!fig)
                return "no figure for " + name
            fig.kick()
            return "kicked " + name
        }

        // Test hook: press the confirm button without a mouse.
        function confirmAction(): string {
            infoWin.confirm()
            return "applying=" + infoWin.applying
        }

        function infoState(): string {
            let title = ""
            try {
                const doc = JSON.parse(root.infoJson)
                if (doc && doc.title)
                    title = doc.title
                if (doc && doc.error && !root.infoError)
                    title = "ERROR: " + doc.error
            } catch (e) {}
            return "open=" + root.infoOpen
                + " topic=" + root.infoTopic
                + " screen=" + (root.infoScreen ? root.infoScreen.name : "none")
                + " loading=" + root.infoLoading
                + " bytes=" + root.infoJson.length
                + " title=" + JSON.stringify(title)
                + " error=" + JSON.stringify(root.infoError)
        }

        function close(): string {
            root.closeInput()
            root.closeInfo()
            const list = figures.instances
            for (let i = 0; i < list.length; i++) {
                if (list[i])
                    list[i].closeFan()
            }
            return "closed"
        }

        // Test hook: inspect the streaming state without OCR-ing the screen.
        function brainState(): string {
            return "online=" + brainClient.online
                + " busy=" + brainClient.busy
                + " question=" + JSON.stringify(brainClient.question)
                + " answer=" + JSON.stringify(brainClient.answer)
                + " error=" + JSON.stringify(brainClient.error)
        }
    }
}
