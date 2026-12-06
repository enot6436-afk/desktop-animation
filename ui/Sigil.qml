import QtQuick
import QtQuick.Shapes

// The companion's body: an astrolabe-like "living sigil" built only from the
// palette roles the Ryoku daemon publishes.
//
// This file is the art seam. Everything the figure looks like lives here;
// FigureWindow.qml only feeds it state. To replace the abstract sigil with
// hand-drawn art, keep the same properties and swap the drawing below (see
// docs/ART.md). The grid is 240x240 with the centre at (120,120) and the
// clickable core around it; the outer rings and the fan start outside.
//
// Properties:
//   theme   PaletteStore   palette + font/radius tokens
//   spin    real           degrees, advanced by one fps timer in FigureWindow
//   breath  real           -1..1, slow calm wave
//   wake    real           0..1, pointer over the figure or the fan open
//   energy  real           0..1, the local model is answering
//   press   real           0..1, the figure is held down
Item {
    id: root

    property var theme
    property real spin: 0
    property real breath: 0
    property real wake: 0
    property real energy: 0
    property real press: 0
    property real ping: 0

    implicitWidth: 240
    implicitHeight: 240

    // Keep derived rotations inside one turn: 359.9 -> 0 must not snap a ring
    // that uses a negative multiplier.
    function deg(v) {
        return ((v % 360) + 360) % 360
    }

    readonly property real tilt: 0.94

    // Flat model for the spiral arms: 2 arms x 18 beads, built once.
    readonly property var wisps: {
        const list = []
        for (let arm = 0; arm < 2; arm++)
            for (let step = 0; step < 18; step++)
                list.push({ arm: arm, step: step })
        return list
    }

    // Everything below is drawn in a fixed 240x240 grid and scaled once, so
    // the geometry stays cheap and the design is easy to reason about.
    Item {
        id: grid
        width: 240
        height: 240
        anchors.centerIn: root
        scale: Math.min(root.width, root.height) / 240 * (1 + 0.03 * root.press)
        transformOrigin: Item.Center
        Behavior on scale {
            NumberAnimation { duration: 150; easing.type: Easing.OutQuad }
        }

        // --- ambient aura -------------------------------------------------
        // One radial gradient, only its opacity and scale animate: no blur,
        // no shader, nothing that re-tessellates every frame.
        Shape {
            anchors.fill: parent
            opacity: 0.55 + 0.16 * (root.breath * 0.5 + 0.5) + 0.14 * root.wake
            scale: 1 + 0.035 * root.breath + 0.05 * root.wake
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: 120; centerY: 120
                    centerRadius: 118
                    focalX: 120; focalY: 120
                    focalRadius: 6

                    GradientStop { position: 0.0; color: root.theme.alpha("primary", 0.18) }
                    GradientStop { position: 0.34; color: root.theme.alpha("primary", 0.08) }
                    GradientStop { position: 0.66; color: root.theme.alpha("secondary", 0.05) }
                    GradientStop { position: 1.0; color: root.theme.alpha("secondary", 0.0) }
                }
                startX: 120
                startY: 120
                PathAngleArc {
                    centerX: 120; centerY: 120
                    radiusX: 118; radiusY: 118
                    startAngle: 0; sweepAngle: 360
                }
            }
        }

        // --- the tilted orbital disc --------------------------------------
        // A tiny vertical squash is enough to read as a disc seen from above
        // instead of a flat circle. The nucleus stays round on top.
        Item {
            id: disc
            anchors.fill: parent
            transform: Scale { xScale: 1.0; yScale: root.tilt; origin.x: 120; origin.y: 120 }

            // Outer hairline: the frame of the instrument.
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: root.theme.alpha("outline", 0.45 + 0.25 * root.wake)
                    strokeWidth: 1
                    PathAngleArc {
                        centerX: 120; centerY: 120
                        radiusX: 104; radiusY: 104
                        startAngle: 0; sweepAngle: 360
                    }
                }
            }

            // Tick ring. 48 hair-thin marks, four of them long and bright:
            // the whole group rotates slowly as one item.
            Item {
                anchors.fill: parent
                rotation: root.deg(root.spin * -0.28)

                Repeater {
                    model: 48

                    delegate: Item {
                        required property int index

                        width: 240
                        height: 240
                        rotation: index * 7.5

                        Rectangle {
                            x: 120 - width / 2
                            y: 120 - 104
                            width: index % 4 === 0 ? 1.8 : 1
                            height: index % 4 === 0 ? 11 : 6
                            radius: width / 2
                            color: index % 4 === 0
                                ? root.theme.alpha("primary", 0.78 + 0.20 * root.wake)
                                : root.theme.alpha("onSurfaceVariant", 0.32 + 0.18 * root.wake)
                        }
                    }
                }
            }

            // Three anchor studs on the frame.
            Repeater {
                model: [0, 120, 240]

                delegate: Rectangle {
                    required property int modelData

                    width: 3
                    height: 3
                    radius: 1.5
                    x: 120 + 104 * Math.cos(modelData * Math.PI / 180) - width / 2
                    y: 120 + 104 * Math.sin(modelData * Math.PI / 180) - height / 2
                    color: root.theme.alpha("primary", 0.85)
                    opacity: 0.5 + 0.5 * root.wake
                }
            }

            // --- orbit A: wide secondary arc with a comet ------------------
            Item {
                anchors.fill: parent
                rotation: root.deg(root.spin * 0.62)

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: root.theme.alpha("secondary", 0.50 + 0.20 * root.wake)
                        strokeWidth: 1.6
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 120; centerY: 120
                            radiusX: 92; radiusY: 92
                            startAngle: -150; sweepAngle: 210
                        }
                    }
                    // Brighter head of the trail, ending at 60 degrees.
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: root.theme.alpha("secondary", 0.80)
                        strokeWidth: 2.6
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 120; centerY: 120
                            radiusX: 92; radiusY: 92
                            startAngle: 18; sweepAngle: 42
                        }
                    }
                }

                // Comet head: a soft 9px halo plus a 3px bright bead.
                Rectangle {
                    width: 10
                    height: 10
                    radius: 5
                    x: 120 + 92 * Math.cos(60 * Math.PI / 180) - width / 2
                    y: 120 + 92 * Math.sin(60 * Math.PI / 180) - height / 2
                    color: root.theme.alpha("secondary", 0.30 + 0.20 * root.wake)
                }
                Rectangle {
                    width: 3.2
                    height: 3.2
                    radius: 1.6
                    x: 120 + 92 * Math.cos(60 * Math.PI / 180) - width / 2
                    y: 120 + 92 * Math.sin(60 * Math.PI / 180) - height / 2
                    color: root.theme.alpha("secondary", 0.95)
                }
            }

            // --- orbit B: counter-rotating primary arc ---------------------
            Item {
                anchors.fill: parent
                rotation: root.deg(root.spin * -0.95)

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: root.theme.alpha("primary", 0.52 + 0.20 * root.wake)
                        strokeWidth: 1.3
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 120; centerY: 120
                            radiusX: 76; radiusY: 76
                            startAngle: -40; sweepAngle: 145
                        }
                    }
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: root.theme.alpha("primary", 0.85)
                        strokeWidth: 2.2
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 120; centerY: 120
                            radiusX: 76; radiusY: 76
                            startAngle: 85; sweepAngle: 20
                        }
                    }
                }

                Rectangle {
                    width: 8
                    height: 8
                    radius: 4
                    x: 120 + 76 * Math.cos(105 * Math.PI / 180) - width / 2
                    y: 120 + 76 * Math.sin(105 * Math.PI / 180) - height / 2
                    color: root.theme.alpha("primary", 0.25)
                }
                Rectangle {
                    width: 2.6
                    height: 2.6
                    radius: 1.3
                    x: 120 + 76 * Math.cos(105 * Math.PI / 180) - width / 2
                    y: 120 + 76 * Math.sin(105 * Math.PI / 180) - height / 2
                    color: root.theme.alpha("primary", 0.95)
                }
            }

            // --- drifting dust ---------------------------------------------
            // Seven motes on independent ellipses. They are just positions on
            // a circle, so the cost is a couple of multiplications per frame.
            Repeater {
                model: [
                    { r: 60, speed: 0.9, phase: 0, size: 2.2 },
                    { r: 72, speed: -0.6, phase: 51, size: 1.5 },
                    { r: 86, speed: 0.45, phase: 103, size: 1.8 },
                    { r: 97, speed: -1.15, phase: 155, size: 2.4 },
                    { r: 66, speed: 1.5, phase: 207, size: 1.4 },
                    { r: 90, speed: -0.35, phase: 259, size: 1.6 },
                    { r: 80, speed: 0.75, phase: 311, size: 1.2 }
                ]

                delegate: Rectangle {
                    required property var modelData
                    readonly property real angle: (root.spin * modelData.speed + modelData.phase) * Math.PI / 180

                    width: modelData.size
                    height: modelData.size
                    radius: width / 2
                    x: 120 + modelData.r * Math.cos(angle) - width / 2
                    y: 120 + modelData.r * Math.sin(angle) - height / 2
                    color: root.theme.alpha(modelData.speed > 0 ? "primary" : "secondary", 0.45)
                    opacity: 0.35 + 0.35 * (Math.sin((angle + root.breath) * 3) * 0.5 + 0.5) + 0.2 * root.wake
                }
            }

            // Two spiral arms of glowing beads. They turn faster than the
            // rings and disappear into the nucleus at the centre, so the
            // instrument reads as possessed by something alive.
            Repeater {
                model: root.wisps

                delegate: Rectangle {
                    required property var modelData
                    readonly property real t: modelData.step / 17
                    readonly property real dir: modelData.arm === 0 ? 1 : -1
                    readonly property real ang:
                        (root.spin * 2.1 * dir + modelData.arm * 180 + t * 250 * dir)
                        * Math.PI / 180
                    readonly property real r:
                        22 + 62 * t + 5 * Math.sin(root.spin * 0.10 * dir + t * 6)

                    width: 1.2 + 2.8 * t
                    height: width
                    radius: width / 2
                    x: 120 + r * Math.cos(ang) - width / 2
                    y: 120 + r * Math.sin(ang) - height / 2
                    color: modelData.arm === 0
                        ? root.theme.alpha("primary", 0.85)
                        : root.theme.alpha("tertiary", 0.75)
                    opacity: (0.10 + 0.80 * t)
                        * (0.72 + 0.28 * Math.sin(t * 9 - root.spin * 0.20))
                }
            }

            // A quiet wave leaves the core every few seconds and dies at the
            // frame. It is the only idle event: one stroked ring, no shader.
            Shape {
                anchors.fill: parent
                visible: root.ping > 0.001 && root.ping < 0.999
                opacity: 1 - root.ping
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: root.theme.alpha("primary", 0.45)
                    strokeWidth: 1.2
                    PathAngleArc {
                        centerX: 120; centerY: 120
                        radiusX: 70 + 46 * root.ping
                        radiusY: 70 + 46 * root.ping
                        startAngle: 0; sweepAngle: 360
                    }
                }
            }
        }

        // --- the nucleus ---------------------------------------------------
        // Glow, plasma ball, specular bead, iris spurs and a lens streak.
        Item {
            anchors.fill: parent

            Shape {
                anchors.fill: parent
                scale: 1 + 0.05 * root.breath + 0.10 * root.wake
                    + 0.04 * root.energy * Math.sin(root.spin * Math.PI / 9)
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: "transparent"
                    fillGradient: RadialGradient {
                        centerX: 120; centerY: 120
                        centerRadius: 62
                        focalX: 120; focalY: 120
                        focalRadius: 4

                        GradientStop { position: 0.0; color: root.theme.alpha("primary", 0.45) }
                        GradientStop { position: 0.34; color: root.theme.alpha("primary", 0.18) }
                        GradientStop { position: 0.68; color: root.theme.alpha("secondary", 0.06) }
                        GradientStop { position: 1.0; color: root.theme.alpha("primary", 0.0) }
                    }
                    startX: 120
                    startY: 120
                    PathAngleArc {
                        centerX: 120; centerY: 120
                        radiusX: 56; radiusY: 56
                        startAngle: 0; sweepAngle: 360
                    }
                }
            }

            // Iris spurs: a ring of short radial hairs that gently rotate and
            // make the core read as a living eye rather than a dot.
            Item {
                anchors.fill: parent
                rotation: root.deg(root.spin * 0.18)
                opacity: 0.55 + 0.35 * root.wake

                Repeater {
                    model: 12

                    delegate: Item {
                        required property int index
                        width: 240
                        height: 240
                        rotation: index * 30

                        Rectangle {
                            x: 120 - width / 2
                            y: 120 - 31
                            width: 1
                            height: index % 3 === 0 ? 9 : 5
                            radius: width / 2
                            color: root.theme.alpha("primary", 0.55)
                        }
                    }
                }
            }

            // Plasma nucleus with a hot, near-white bead in the middle.
            Shape {
                anchors.centerIn: parent
                width: 76
                height: 76
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: "transparent"
                    fillGradient: RadialGradient {
                        centerX: 38; centerY: 38
                        centerRadius: 37
                        focalX: 38; focalY: 38
                        focalRadius: 2

                        GradientStop { position: 0.0; color: root.theme.alpha("onPrimaryContainer", 0.90) }
                        GradientStop { position: 0.30; color: root.theme.alpha("primary", 0.96) }
                        GradientStop { position: 0.66; color: root.theme.alpha("primary", 0.70) }
                        GradientStop { position: 0.88; color: root.theme.alpha("primary", 0.22) }
                        GradientStop { position: 1.0; color: root.theme.alpha("primary", 0.0) }
                    }
                    startX: 38
                    startY: 38
                    PathAngleArc {
                        centerX: 38; centerY: 38
                        radiusX: 37; radiusY: 37
                        startAngle: 0; sweepAngle: 360
                    }
                }
            }

            // Specular highlight, offset up-left like a glass bead.
            Rectangle {
                readonly property real a: root.spin * 0.45 * Math.PI / 180
                width: 9
                height: 9
                radius: 4.5
                x: 120 + 6 * Math.cos(a) - width / 2 - 1.5
                y: 120 + 6 * Math.sin(a) - height / 2 - 1.5
                color: root.theme.alpha("onPrimaryContainer", 0.80)
                opacity: 0.65 + 0.25 * root.wake
            }
        }

        // --- orbit C: the near side, drawn in front of the nucleus ---------
        // This single layer is what sells the 3D read: a comet that passes
        // between the viewer and the core.
        Item {
            anchors.fill: parent
            transform: Scale { xScale: 1.0; yScale: root.tilt; origin.x: 120; origin.y: 120 }
            rotation: root.deg(root.spin * 1.35)

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: root.theme.alpha("tertiary", 0.55 + 0.20 * root.wake)
                    strokeWidth: 1.4
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: 120; centerY: 120
                        radiusX: 48; radiusY: 48
                        startAngle: 6; sweepAngle: 104
                    }
                }
            }

            Rectangle {
                width: 9
                height: 9
                radius: 4.5
                x: 120 + 48 * Math.cos(110 * Math.PI / 180) - width / 2
                y: 120 + 48 * Math.sin(110 * Math.PI / 180) - height / 2
                color: root.theme.alpha("tertiary", 0.30)
            }
            Rectangle {
                width: 3
                height: 3
                radius: 1.5
                x: 120 + 48 * Math.cos(110 * Math.PI / 180) - width / 2
                y: 120 + 48 * Math.sin(110 * Math.PI / 180) - height / 2
                color: root.theme.alpha("onTertiaryContainer", 0.95)
            }
        }

        // --- anamorphic streak ---------------------------------------------
        // A thin horizontal flare across the core. Cheap, and it makes the
        // whole thing feel lit rather than painted.
        Rectangle {
            width: 172
            height: 1.6
            radius: 0.8
            x: 120 - width / 2
            y: 120 - height / 2
            rotation: 16 + 5 * root.breath
            opacity: 0.55 + 0.30 * root.wake
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: root.theme.alpha("primary", 0.0) }
                GradientStop { position: 0.36; color: root.theme.alpha("primary", 0.30) }
                GradientStop { position: 0.5; color: root.theme.alpha("onPrimaryContainer", 0.55) }
                GradientStop { position: 0.64; color: root.theme.alpha("primary", 0.30) }
                GradientStop { position: 1.0; color: root.theme.alpha("primary", 0.0) }
            }
        }
    }
}
