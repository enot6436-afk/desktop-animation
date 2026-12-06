import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Live keyboard layout: which layouts are configured, which one is active and
// which device to talk to. Hyprland's own event socket keeps this in sync even
// when the layout is changed with Alt+Shift, so the badge never lies.
//
// Switching is deliberately separate from editing the list: this item only
// calls `hyprctl switchxkblayout`, which changes the session, not any file.
Item {
    id: root
    visible: false
    width: 0
    height: 0

    property var codes: []
    property var names: []
    property int activeIndex: -1
    property string device: ""
    property string keymap: ""
    // The keyboard Hyprland last reported a layout change for. Used so the
    // badge follows the keyboard a person actually uses when there are two.
    property string lastDevice: ""
    property bool ready: false
    property bool busy: false
    property string lastCommand: ""

    readonly property int count: codes.length
    readonly property bool usable: ready && count > 1 && device.length > 0
    readonly property string activeCode: {
        if (activeIndex < 0 || activeIndex >= codes.length)
            return ""
        return String(codes[activeIndex]).toUpperCase()
    }

    signal switched(string command, string name)
    signal failed(string message)

    // Small, honest map for captions. The panel gets full names from
    // tools/info.py; this is only for the one-line toast next to the badge.
    readonly property var displayNames: ({
        "us": "English (US)", "gb": "English (UK)", "ru": "Русский",
        "ua": "Українська", "by": "Беларуская", "kz": "Қазақша",
        "de": "Deutsch", "fr": "Français", "es": "Español",
        "it": "Italiano", "pt": "Português", "br": "Português (BR)",
        "pl": "Polski", "cz": "Čeština", "tr": "Türkçe", "jp": "日本語",
        "cn": "中文", "kr": "한국어"
    })

    function displayName(code) {
        const key = String(code || "").split("-")[0]
        return root.displayNames[key] || String(code || "").toUpperCase()
    }

    // Hyprland lists media and power buttons as keyboards too. They can never
    // be the keyboard someone types on and one of them can even become
    // `main`, so they must not drive the badge.
    function isRealKeyboard(name) {
        const n = String(name || "")
        if (n.length === 0 || n.indexOf("power-button") === 0)
            return false
        if (n.endsWith("-system-control") || n.endsWith("-consumer-control"))
            return false
        return true
    }

    function applyDevices(text) {
        let data = null
        try {
            data = JSON.parse(text)
        } catch (e) {
            root.ready = false
            return
        }
        const all = data && data.keyboards ? data.keyboards : []
        const boards = all.filter(b => root.isRealKeyboard(b.name))
        let main = null
        // Prefer the device the last activelayout event came from, then the
        // real `main`, then simply the first real keyboard.
        if (root.lastDevice.length > 0) {
            main = boards.find(b => String(b.name) === root.lastDevice) || null
        }
        if (main === null)
            main = boards.find(b => b.main) || null
        if (main === null && boards.length > 0)
            main = boards[0]
        if (main === null) {
            root.ready = false
            return
        }
        const nextCodes = String(main.layout || "")
            .split(",").map(s => s.trim()).filter(s => s.length > 0)
        const nextNames = nextCodes.map(c => root.displayName(c))
        const nextIndex = Number.isInteger(main.active_layout_index)
            ? main.active_layout_index
            : -1
        // Assign only real changes: every assignment retints the badge.
        if (root.device !== String(main.name || ""))
            root.device = String(main.name || "")
        if (root.codes.join(",") !== nextCodes.join(","))
            root.codes = nextCodes
        if (root.names.join(",") !== nextNames.join(","))
            root.names = nextNames
        if (root.activeIndex !== nextIndex)
            root.activeIndex = nextIndex
        if (root.keymap !== String(main.active_keymap || ""))
            root.keymap = String(main.active_keymap || "")
        root.ready = nextCodes.length > 0
    }

    function refresh() {
        if (devProc.running)
            return
        devProc.running = true
    }

    function switchTo(index) {
        if (!root.usable || root.busy)
            return
        if (index < 0 || index >= root.count || index === root.activeIndex)
            return
        swProc.target = index
        root.lastCommand = "hyprctl switchxkblayout "
            + root.device + " " + index
        root.busy = true
        swProc.running = false
        swProc.running = true
    }

    // One click on the badge = the next layout, like Alt+Shift.
    function next() {
        if (!root.usable)
            return
        if (root.activeIndex < 0) {
            root.refresh()
            return
        }
        root.switchTo((root.activeIndex + 1) % root.count)
    }

    Component.onCompleted: root.refresh()

    // Hyprland pushes `activelayout>>...` on every switch, including ones made
    // with the keyboard, so the badge stays correct for free.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!event || String(event.name || "") !== "activelayout")
                return
            const data = String(event.data || "")
            const dev = data.split(",")[0]
            if (dev.length > 0 && root.isRealKeyboard(dev)
                    && dev !== root.lastDevice)
                root.lastDevice = dev
            debounce.restart()
        }
    }

    // Safety net in case the event socket is unavailable. Cheap: twice a
    // minute, and only when the badge is actually usable.
    Timer {
        interval: 30000
        repeat: true
        running: root.usable
        onTriggered: root.refresh()
    }

    Timer {
        id: debounce
        interval: 120
        repeat: false
        onTriggered: root.refresh()
    }

    Process {
        id: devProc
        command: ["hyprctl", "devices", "-j"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: root.applyDevices(this.text)
        }
    }

    Process {
        id: swProc
        property int target: -1
        command: ["hyprctl", "switchxkblayout", root.device,
            String(swProc.target)]
        running: false
        stdout: StdioCollector { id: swOut }
        stderr: StdioCollector { id: swErr }
        onExited: (exitCode) => {
            root.busy = false
            const wanted = swProc.target
            root.refresh()
            if (exitCode === 0) {
                const name = wanted >= 0 && wanted < root.count
                    ? root.names[wanted] : ""
                root.switched(root.lastCommand, name)
            } else {
                const detail = String(swErr.text || "").trim()
                root.failed(detail.length > 0 ? detail
                    : "hyprctl завершился с кодом " + exitCode)
            }
        }
    }
}
