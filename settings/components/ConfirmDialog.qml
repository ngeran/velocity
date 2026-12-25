// =============================================================================
// ConfirmDialog.qml — inline destructive-action confirm chip.
// =============================================================================
// Click once → arms ("CONFIRM?" in error color, 4s). Click again → executes.
// Timeout or moving on disarms. Emits confirmed() only on the armed click.
//
// S7c restyle — the look, nothing else. A square chip on the pane fill
// (`colors.surface`) with one 1 px edge: `outline` at rest, `accent` while
// armed (the confirm edge). Hover and press are tonal washes of `text`
// (6 % / 10 %). The armed chip carries the selection wash — `tint(accent,
// 0.12)` — and keeps the error ink that says the action destroys. The fades
// run on MotionConfig.snap. The one Timer is as it was: single-shot, started
// by the first click only.
//
// PUBLIC API:
//   property string label          resting label ("DEL")
//   property string confirmLabel   label while armed ("CONFIRM?")
//   property int resetMs           ms an armed chip stays armed (4000)
//   property bool armed            true between the first click and the second
//                                  click, the timeout or an outside reset
//   signal confirmed()             the armed click only
// =============================================================================
import QtQuick
import "../config" as Config

Rectangle {
    id: root

    property string label: ""
    property string confirmLabel: "CONFIRM?"
    property int resetMs: 4000

    signal confirmed()

    property bool armed: false

    width: confirmLbl.implicitWidth + 18
    height: 22
    // Square Rule: the chip is a rectangle.
    radius: 0
    // Pane fill at rest; hover and press washes. Armed is a severity state,
    // not a selection: a destructive confirm shows `error` as a 12 % wash and
    // a 1 px edge — an edge and a wash only, never a bright fill.
    color: root.armed
           ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.error, 0.12)
           : confirmMa.pressed
             ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.10)
             : confirmMa.containsMouse
               ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
               : Config.ThemeConfig.colors.surface
    // One 1 px edge: `outline` at rest (a thing inside a container), the
    // `error` confirm edge while armed.
    border.color: root.armed ? Config.ThemeConfig.colors.error
                             : Config.ThemeConfig.colors.outline
    border.width: 1
    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }

    Text {
        id: confirmLbl
        anchors.centerIn: parent
        text: root.armed ? root.confirmLabel : root.label
        font.family: Config.ControlConfig.fontMono
        font.pixelSize: 9
        font.bold: true
        color: root.armed ? Config.ThemeConfig.colors.error : Config.ThemeConfig.colors.text
        Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
    }

    MouseArea {
        id: confirmMa
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (root.armed) {
                root.armed = false
                armTimer.stop()
                root.confirmed()
            } else {
                root.armed = true
                armTimer.restart()
            }
        }
    }

    Timer {
        id: armTimer
        interval: root.resetMs
        onTriggered: root.armed = false
    }
}
