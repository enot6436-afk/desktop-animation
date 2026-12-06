import QtQuick
import QtQuick.Shapes

// Tiny geometric glyphs drawn from the palette colour. No icon theme, no
// image assets: the shape follows the tint, so it retints with the wallpaper.
Item {
    id: root
    property string kind: "system"
    property color tint: "white"
    property real strokeWidth: 1.6

    implicitWidth: 24
    implicitHeight: 24

    Item {
        id: canvas
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: Math.min(root.width, root.height) / 24
        transformOrigin: Item.Center

        // Monitor: screen body, stand, foot.
        Shape {
            anchors.fill: parent
            visible: root.kind === "monitor"
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                PathRectangle { x: 3; y: 4; width: 18; height: 12; radius: 2 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 12
                startY: 16
                PathLine { x: 12; y: 20 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 8
                startY: 20
                PathLine { x: 16; y: 20 }
            }
        }

        // Layout: four cells.
        Shape {
            anchors.fill: parent
            visible: root.kind === "layout"
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                PathRectangle { x: 3; y: 3; width: 8; height: 8; radius: 1.5 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                PathRectangle { x: 13; y: 3; width: 8; height: 8; radius: 1.5 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                PathRectangle { x: 3; y: 13; width: 8; height: 8; radius: 1.5 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                PathRectangle { x: 13; y: 13; width: 8; height: 8; radius: 1.5 }
            }
        }

        // System: information mark.
        Shape {
            anchors.fill: parent
            visible: root.kind === "system"
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                PathAngleArc {
                    centerX: 12; centerY: 12
                    radiusX: 9; radiusY: 9
                    startAngle: 0; sweepAngle: 360
                }
            }
            ShapePath {
                fillColor: root.tint
                strokeColor: "transparent"
                startX: 12
                startY: 6.4
                PathAngleArc {
                    centerX: 12; centerY: 7
                    radiusX: 1.4; radiusY: 1.4
                    startAngle: 0; sweepAngle: 360
                }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 12
                startY: 11
                PathLine { x: 12; y: 16.5 }
            }
        }

        // Input: chat bubble with two text lines and a tail.
        Shape {
            anchors.fill: parent
            visible: root.kind === "chat"
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                PathRectangle { x: 3; y: 4; width: 18; height: 13; radius: 3 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 7
                startY: 9
                PathLine { x: 17; y: 9 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 7
                startY: 12.5
                PathLine { x: 13; y: 12.5 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 8
                startY: 17
                PathLine { x: 6; y: 21 }
            }
        }

        // Close: cross.
        Shape {
            anchors.fill: parent
            visible: root.kind === "close"
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 7
                startY: 7
                PathLine { x: 17; y: 17 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.tint
                strokeWidth: root.strokeWidth
                capStyle: ShapePath.RoundCap
                startX: 17
                startY: 7
                PathLine { x: 7; y: 17 }
            }
        }
    }
}
