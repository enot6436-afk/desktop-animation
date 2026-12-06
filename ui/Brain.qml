import QtQuick
import Quickshell
import Quickshell.Io

// QML side of the local brain. It owns no model and no prompt logic: it opens
// the Unix socket, sends questions, and turns newline-delimited JSON into
// incremental text for the panel. If the brain is not running it stays quiet
// and the panel shows a plain instruction instead of a fake answer.
Item {
    id: root
    visible: false
    width: 0
    height: 0

    readonly property string socketPath: Quickshell.env("DESKTOP_ANIMATION_SOCKET")
        || ((Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/desktop-animation/brain.sock")

    readonly property bool online: sock.connected

    property bool busy: false
    property string answer: ""
    property string question: ""
    property string error: ""
    property string pending: ""

    property string model: ""
    property bool installed: false
    property bool ollamaUp: false
    property bool statusKnown: false

    property string requestId: ""
    property int seq: 0

    signal finished()
    signal failed(string message)

    function statusLine() {
        if (!root.online)
            return "Мозг не запущен — запусти ./start.sh"
        if (!root.statusKnown)
            return "Проверяю связь с Ollama…"
        if (!root.ollamaUp)
            return "Ollama не отвечает — systemctl status ollama"
        if (!root.installed)
            return "Модель не скачана — ollama pull " + root.model
        return "Готов · " + root.model
    }

    function ask(text) {
        if (root.busy)
            return
        const t = String(text || "").trim()
        if (t.length === 0)
            return
        if (!sock.connected) {
            root.error = "Мозг не подключён. Запусти ./start.sh и попробуй снова."
            root.failed(root.error)
            return
        }
        root.question = t
        root.answer = ""
        root.pending = ""
        root.error = ""
        root.busy = true
        root.requestId = "q" + (++root.seq) + "-" + Date.now()
        root.send({ t: "ask", id: root.requestId, text: t })
    }

    // Stop a reply that is already streaming; the panel is closing.
    function cancel() {
        if (root.busy)
            root.send({ t: "cancel", id: root.requestId })
    }

    // Fresh conversation for every time the panel opens.
    function reset() {
        root.send({ t: "reset" })
        root.answer = ""
        root.pending = ""
        root.question = ""
        root.error = ""
        root.busy = false
    }

    function refreshStatus() {
        root.send({ t: "status" })
    }

    function send(obj) {
        if (!sock.connected)
            return
        sock.write(JSON.stringify(obj) + "\n")
        sock.flush()
    }

    // Tokens arrive far faster than text needs to be re-laid out. Batch them
    // at ~14 Hz so a long answer does not turn into a layout storm.
    function drain() {
        if (root.pending.length > 0) {
            root.answer += root.pending
            root.pending = ""
        }
    }

    function apply(line) {
        let msg
        try {
            msg = JSON.parse(line)
        } catch (e) {
            return
        }
        if (!msg || typeof msg !== "object")
            return

        if (msg.type === "status") {
            root.model = msg.model || ""
            root.installed = msg.installed === true
            root.ollamaUp = msg.ollama === true
            root.statusKnown = true
            return
        }
        if (msg.id && root.requestId && msg.id !== root.requestId)
            return

        if (msg.type === "delta") {
            root.pending += (msg.text || "")
        } else if (msg.type === "done") {
            root.drain()
            root.busy = false
            root.finished()
        } else if (msg.type === "cancelled") {
            root.drain()
            root.busy = false
            root.finished()
        } else if (msg.type === "error") {
            root.drain()
            root.busy = false
            root.error = msg.message || "Неизвестная ошибка мозга."
            root.failed(root.error)
        }
    }

    Timer {
        id: flush
        interval: 70
        repeat: true
        running: root.pending.length > 0
        onTriggered: root.drain()
    }

    Socket {
        id: sock
        path: root.socketPath
        parser: SplitParser { onRead: line => root.apply(line) }
        Component.onCompleted: connected = true
        onConnectionStateChanged: {
            if (sock.connected) {
                root.error = ""
                root.refreshStatus()
            } else {
                root.statusKnown = false
                root.ollamaUp = false
                root.installed = false
                if (root.busy) {
                    root.busy = false
                    root.drain()
                    root.error = "Связь с мозгом потеряна. Запусти ./start.sh и повтори вопрос."
                }
            }
        }
    }

    // The brain may start after the shell, restart, or be killed while we are
    // idle: keep trying quietly in the background.
    Timer {
        interval: 2000
        repeat: true
        running: !sock.connected
        onTriggered: if (!sock.connected) sock.connected = true
    }
}
