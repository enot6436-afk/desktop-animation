import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland

// The abstract companion: a bottom-layer, click-through-except-the-figure
// surface in the bottom-right corner. Collapsed it is one breathing ring;
// a click unfolds four direct-action buttons around it. No network here.
PanelWindow {
    id: win

    required property var theme
    property var targetScreen: null
    property bool panelOpen: false
    property bool infoOpen: false

    // How many outputs are enabled right now. The shell passes the live count
    // to every figure, so the fan adapts: with one screen there is nothing to
    // toggle and the "Мониторы" button simply is not there. No count is baked
    // into the layout.
    property int outputCount: 1

    // The local model is working right now. The figure uses it as one more
    // mood: a slightly faster, brighter core while the answer streams.
    property bool busy: false

    // Shared live keyboard state. The language entry in the fan appears only
    // when there really is more than one layout to switch between.
    property var layoutState: null

    readonly property bool layoutUsable: win.layoutState !== null
        && win.layoutState.usable

    Connections {
        target: win.layoutState
        function onFailed(message) {
            console.log("[layout] switch failed: " + message)
        }
    }

    readonly property bool anyPanelOpen: win.panelOpen || win.infoOpen

    signal inputRequested()
    signal actionRequested(string actionId)
    signal dismissRequested()

    // Nothing is animated under a fullscreen window: the surface is invisible
    // anyway and the compositor should keep the GPU free for the game.
    readonly property bool fullscreenHere: {
        const tops = ToplevelManager.toplevels.values
        const s = win.screen
        if (!s)
            return false
        for (let i = 0; i < tops.length; i++) {
            const t = tops[i]
            if (!t || !t.fullscreen)
                continue
            const ss = t.screens || []
            for (let j = 0; j < ss.length; j++) {
                if (ss[j] && ss[j].name === s.name)
                    return true
            }
        }
        return false
    }

    // 24 fps at idle, 30 while the pointer or a panel is on it.
    readonly property int fps: (fan.progress > 0.01 || win.anyPanelOpen
        || orbMouse.containsMouse || win.busy) ? 30 : 24
    readonly property bool animating: win.visible && win.targetScreen !== null && !win.fullscreenHere
    readonly property real breath: Math.sin(win.breathPhase * Math.PI * 2)
    // Slow enough to read as alive, not busy: one breath ~4.2 s, one turn ~34 s.
    property real breathPhase: 0
    property real spin: 0

    // Pointer over the figure or the fan open: rings brighten, dust drifts a
    // little faster, the whole instrument "wakes up". Animated so it is a
    // mood change, not a switch.
    property real wake: (orbMouse.containsMouse || fan.progress > 0.01
        || win.busy) ? 1 : 0
    Behavior on wake {
        NumberAnimation { duration: 380; easing.type: Easing.OutCubic }
    }

    // One-shot halo that leaves the hub when the fan unfolds.
    property real pulse: 0

    // Ambient radar wave, independent of the fan pulse. Slow, quiet, and the
    // only thing that happens on its own while the desktop is idle.
    property real ping: 0

    // The figure is drawn on a 600x600 canvas. On smaller outputs the canvas
    // shrinks so the companion does not eat a laptop screen; k scales the
    // corner distance, the orbit and the click mask together.
    readonly property int canvas: {
        const out = win.targetScreen
        const edge = (out && out.width && out.height)
            ? Math.min(out.width, out.height) : 1080
        return Math.max(320, Math.min(600, Math.round(edge * 0.56)))
    }
    readonly property real k: win.canvas / 600
    readonly property real hubX: win.canvas - 110 * win.k
    readonly property real hubY: win.canvas - 110 * win.k

    // A layer surface created in the same instant the output appears can stay
    // empty forever: Quickshell builds the surface before the screen is ready,
    // Hyprland maps it, and no frame is ever committed to it. Waiting until the
    // output has settled, then creating the surface, paints reliably.
    property bool adapted: false

    screen: targetScreen
    visible: targetScreen !== null && theme.ready && adapted
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "desktop-animation:figure"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        right: true
        bottom: true
    }
    margins {
        right: 0
        bottom: 0
    }
    implicitWidth: win.canvas
    implicitHeight: win.canvas

    // Input only where the figure and its open fan actually are. Painting stays
    // free, input is what is clipped, so the fan keeps working even where its
    // glow spills outside the clickable circles.
    mask: Region {
        Region {
            shape: RegionShape.Ellipse
            x: win.hubX - 118 * win.k
            y: win.hubY - 118 * win.k
            width: 236 * win.k
            height: 236 * win.k
        }
        Region {
            x: win.hubX - 205 * win.k
            y: win.hubY - 205 * win.k
            width: fan.progress > 0.05 ? 260 * win.k : 0
            height: fan.progress > 0.05 ? 260 * win.k : 0
        }
    }

    readonly property bool fanOpen: fan.opened

    function openFan() { fan.open() }
    function closeFan() { fan.close() }
    function toggleFan() { fan.toggle() }

    // Rebuild the surface for this output after the screen has settled, so a
    // monitor that came back does not stay blank until the next pointer move.
    function kick() {
        win.adapted = false
        if (win.targetScreen !== null)
            settleTimer.restart()
    }

    Component.onCompleted: win.kick()
    onTargetScreenChanged: win.kick()
    function statusText() {
        return "fan=" + fan.opened
            + " progress=" + fan.progress.toFixed(2)
            + " panel=" + win.panelOpen
            + " info=" + win.infoOpen
            + " fps=" + win.fps
            + " size=" + win.canvas
            + " buttons=" + fan.buttons.length
            + " layout=" + (win.layoutUsable ? win.layoutState.activeCode : "-")
            + " visible=" + win.visible
            + " ready=" + win.theme.ready
            + " animating=" + win.animating
            + " fullscreen=" + win.fullscreenHere
            + " screen=" + (win.screen ? win.screen.name : "none")
    }

    onVisibleChanged: console.log("[figure] visible=" + visible
        + " screen=" + (win.screen ? win.screen.name : "none")
        + " palette=" + theme.ready
        + " fullscreen=" + fullscreenHere)
    onFullscreenHereChanged: console.log("[figure] fullscreen on output = " + fullscreenHere)
    onAnyPanelOpenChanged: if (anyPanelOpen) fan.close()

    Timer {
        id: settleTimer
        interval: 900
        repeat: false
        onTriggered: {
            win.adapted = true
            win.breathPhase = (win.breathPhase + 0.004) % 1
            win.contentItem.update()
            console.log("[figure] surface ready for "
                + (win.screen ? win.screen.name : "none"))
        }
    }

    Timer {
        interval: Math.max(16, Math.round(1000 / win.fps))
        repeat: true
        running: win.animating
        onTriggered: {
            win.breathPhase = (win.breathPhase + 1.0 / (win.fps * 4.2)) % 1
            // One turn in 34 s at rest, ~18 s when awake. Speeding up the
            // single accumulator keeps every orbit in phase, so nothing snaps.
            const speed = 360.0 / 34.0 * (1 + 0.85 * win.wake)
            win.spin = (win.spin + speed / win.fps) % 360
        }
    }

    NumberAnimation {
        id: pulseAnim
        target: win
        property: "pulse"
        from: 0
        to: 1
        duration: 640
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: pingAnim
        target: win
        property: "ping"
        from: 0
        to: 1
        duration: 2600
        easing.type: Easing.OutQuad
    }

    Timer {
        interval: 9000
        repeat: true
        running: win.animating
        triggeredOnStart: true
        onTriggered: {
            win.ping = 0
            pingAnim.restart()
        }
    }

    // --- the figure -------------------------------------------------------

    Item {
        id: cluster
        // Design box: 240x240 at the hub. `scale` shrinks it to the output,
        // and the same 240-grid is what docs/ART.md describes for custom art.
        width: 240
        height: 240
        x: win.hubX - width / 2
        y: win.hubY - height / 2
        transformOrigin: Item.Center

        property real press: 0
        scale: win.k * (1 + cluster.press * 0.05)
        Behavior on scale {
            NumberAnimation { duration: 130; easing.type: Easing.OutQuad }
        }

        Sigil {
            anchors.fill: parent
            theme: win.theme
            spin: win.spin
            breath: win.breath
            wake: win.wake
            energy: win.busy ? 1 : 0
            press: cluster.press
            ping: win.ping
        }

        MouseArea {
            id: orbMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor

            onPressed: cluster.press = 1
            onReleased: cluster.press = 0
            onCanceled: cluster.press = 0
            onClicked: {
                if (win.anyPanelOpen) {
                    win.dismissRequested()
                } else {
                    fan.toggle()
                    if (fan.opened) {
                        win.pulse = 0
                        pulseAnim.restart()
                    }
                }
            }
        }
    }

    // A single expanding halo on unfold. It is one short animation, not a
    // loop, and it is invisible once it has run.
    Shape {
        anchors.fill: parent
        visible: win.pulse > 0.001 && win.pulse < 0.999
        opacity: 1 - win.pulse
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: win.theme.alpha("primary", 0.55)
            strokeWidth: 1.6
            PathAngleArc {
                centerX: win.hubX; centerY: win.hubY
                radiusX: (72 + 92 * win.pulse) * win.k
                radiusY: (72 + 92 * win.pulse) * win.k
                startAngle: 0; sweepAngle: 360
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: win.theme.alpha("secondary", 0.30)
            strokeWidth: 1
            PathAngleArc {
                centerX: win.hubX; centerY: win.hubY
                radiusX: (72 + 92 * Math.max(0, win.pulse - 0.14)) * win.k
                radiusY: (72 + 92 * Math.max(0, win.pulse - 0.14)) * win.k
                startAngle: 0; sweepAngle: 360
            }
        }
    }

    // --- action fan -------------------------------------------------------

    Item {
        id: fan
        anchors.fill: parent
        property real progress: 0
        property bool opened: false
        visible: progress > 0.001

        Behavior on progress {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }

        function open() {
            opened = true
            progress = 1
        }
        function close() {
            opened = false
            progress = 0
        }
        function toggle() {
            opened ? close() : open()
        }

        // Built from what is actually available: the monitor button appears
        // only when there is more than one output, and the remaining buttons
        // spread evenly over the same 99-degree arc. 1, 2, 3, 4+ screens all
        // get a balanced fan instead of a gap or a fixed layout. Buttons are
        // icon-only: no captions are drawn.
        readonly property var buttons: {
            const defs = []
            // The language entry goes first, so it sits at the bottom of the
            // arc right before "Мониторы". The circle shows the current code;
            // it has no caption of its own.
            if (win.layoutUsable)
                defs.push({ actionId: "layoutNext", text: true })
            if (win.outputCount > 1)
                defs.push({ actionId: "monitors", glyph: "monitor" })
            defs.push({ actionId: "system", glyph: "system" })
            defs.push({ actionId: "input", glyph: "chat" })
            const start = 180
            const end = 279
            const step = defs.length > 1 ? (end - start) / (defs.length - 1) : 0
            for (let i = 0; i < defs.length; i++)
                defs[i].angle = start + step * i
            return defs
        }

        Repeater {
            model: fan.buttons

            delegate: Item {
                required property var modelData
                width: 168 * win.k
                height: 2
                x: win.hubX
                y: win.hubY - height / 2
                rotation: modelData.angle
                transformOrigin: Item.Left
                opacity: 0.9 * fan.progress

                Rectangle {
                    x: 118 * win.k
                    width: 30 * win.k
                    height: 1.4
                    y: (parent.height - height) / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: win.theme.alpha("primary", 0.0) }
                        GradientStop { position: 0.5; color: win.theme.alpha("primary", 0.38) }
                        GradientStop { position: 1.0; color: win.theme.alpha("primary", 0.0) }
                    }
                }
            }
        }

        Repeater {
            model: fan.buttons

            delegate: Item {
                id: button
                required property var modelData
                required property int index

                readonly property real t: Math.max(0, Math.min(1, (fan.progress - button.index * 0.05) / 0.8))
                readonly property real rad: button.modelData.angle * Math.PI / 180
                readonly property real size: Math.max(32, 46 * win.k)
                readonly property real cx: win.hubX + 168 * win.k * Math.cos(button.rad) * button.t
                readonly property real cy: win.hubY + 168 * win.k * Math.sin(button.rad) * button.t
                readonly property bool accent: button.modelData.actionId === "input"

                x: button.cx - button.size / 2
                y: button.cy - button.size / 2
                width: button.size
                height: button.size
                opacity: button.t
                scale: 0.55 + 0.45 * button.t

                // Hairline halo, so a resting button still reads as part of
                // the instrument and lights up on hover.
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width + 10
                    height: parent.width + 10
                    radius: width / 2
                    color: "transparent"
                    border.width: 1
                    border.color: hover.containsMouse
                        ? win.theme.alpha("primary", 0.55)
                        : win.theme.alpha("primary", 0.16)
                    opacity: button.t
                }

                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: button.accent
                        ? win.theme.alpha("primaryContainer", 0.96)
                        : win.theme.alpha("surfaceContainerHigh", 0.96)
                    border.width: 1
                    border.color: button.accent
                        ? win.theme.alpha("primary", 0.7)
                        : win.theme.alpha("outlineVariant", 0.9)
                    scale: hover.containsMouse ? 1.1 : 1.0
                    Behavior on scale {
                        NumberAnimation { duration: 140; easing.type: Easing.OutQuad }
                    }
                }

                Glyph {
                    anchors.centerIn: parent
                    visible: !button.modelData.text
                    width: Math.max(18, 24 * win.k)
                    height: Math.max(18, 24 * win.k)
                    kind: button.modelData.glyph || ""
                    tint: button.accent
                        ? win.theme.color("onPrimaryContainer")
                        : win.theme.color("onSurface")
                }

                Text {
                    anchors.centerIn: parent
                    visible: button.modelData.text === true
                    text: win.layoutState ? win.layoutState.activeCode : ""
                    color: button.accent
                        ? win.theme.color("onPrimaryContainer")
                        : win.theme.color("onSurface")
                    font.family: win.theme.fontFamily
                    font.pixelSize: Math.max(10, Math.round(win.theme.fontPixelSize * 0.86))
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.5
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const id = button.modelData.actionId
                        // Language is a live session state, not a one-shot
                        // action: keep the fan open so the code in the chip
                        // changes in place and another click cycles again.
                        if (id === "layoutNext") {
                            if (win.layoutState)
                                win.layoutState.next()
                            return
                        }
                        fan.close()
                        if (id === "input")
                            win.inputRequested()
                        else
                            win.actionRequested(id)
                    }
                }
            }
        }
    }
}
