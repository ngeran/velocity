// =============================================================================
// ControlSeg.qml — the segment tab (one segment of a two- or multi-state switch)
// =============================================================================
// Replaces Seg + FilterSeg. Provides two usage patterns:
//   • Signal mode: set chosen() callback, emits on click when not active
//   • Direct mode: set value property, onTarget + targetProperty for direct
//                 assignment (e.g. onTarget: view, targetProperty: "minSignal")
//
// Look — the documented segment tab (DESIGN.md "Segment tab"), restyled S7a:
// square, 20 px tall, as wide as its text plus 16 px, no resting fill.
//   • Selected: tint(accent, 0.12) behind + a 1 px accent edge + caption in text
//   • Hover:    tint(text, 0.06)     • Press: tint(text, 0.10)
//   • Idle:     no fill, 1 px outline edge, caption in textDim
// The accent edge replaces the resting edge; nothing is ever thickened.
//
// PUBLIC API:
//   property string text           the caption (typed in caps)
//   property bool active           the selected state
//   property int value             optional: value for direct assignment
//   signal chosen()                a click on a segment that is not active
//   property var onTarget          direct mode: the target object
//   property string targetProperty direct mode: the property name to assign
//   property color accent          the selection ink (the theme's `accent`)
//   property color segColor        alias of `accent` (kept for compatibility)
// =============================================================================

import QtQuick
import "../config" as Config

Rectangle {
    id: root

    // -------------------------------------------------------------------------
    // PUBLIC API
    // -------------------------------------------------------------------------
    property string text: ""           // Label text (use this, not "label")
    property bool active: false        // Selected state
    property int value: 0              // Optional: value for direct assignment

    // Signal mode: emitted when clicked (only if not active)
    signal chosen()

    // Direct mode: target object + property to assign on click
    property var onTarget: null        // Target object (e.g. view)
    property string targetProperty: "" // Property name (e.g. "minSignal")

    // Optional accent color override (defaults to the theme's accent)
    property color accent: Config.ThemeConfig.colors.accent
    property color segColor: accent  // Alias for compatibility with DisplayControlView

    // -------------------------------------------------------------------------
    // DIMENSIONS
    // -------------------------------------------------------------------------
    height: 20
    width: segLbl.implicitWidth + Config.Tokens.spacingLg

    // -------------------------------------------------------------------------
    // APPEARANCE
    // -------------------------------------------------------------------------
    radius: 0

    color: root.active
           ? Config.ThemeConfig.tint(root.accent, 0.12)
           : (segMA.pressed ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.10)
                            : segMA.containsMouse ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
                                                  : "transparent")

    border.color: root.active ? root.accent : Config.ThemeConfig.colors.outline
    border.width: 1

    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
    Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }

    // -------------------------------------------------------------------------
    // LABEL
    // -------------------------------------------------------------------------
    Text {
        id: segLbl
        anchors.centerIn: parent
        text: root.text
        font.family: Config.SettingsConfig.fontFamily
        font.pixelSize: Config.SettingsConfig.fontSizeSmall
        font.bold: true
        font.letterSpacing: 1
        font.features: { "tnum": 1 }
        color: root.active ? Config.ThemeConfig.colors.text : Config.ThemeConfig.colors.textDim
    }

    // -------------------------------------------------------------------------
    // INTERACTION
    // -------------------------------------------------------------------------
    MouseArea {
        id: segMA
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (root.active) return

            // Signal mode: emit chosen()
            root.chosen()

            // Direct mode: assign value to target property
            if (root.onTarget && root.targetProperty !== "") {
                root.onTarget[root.targetProperty] = root.value
            }
        }
    }
}
