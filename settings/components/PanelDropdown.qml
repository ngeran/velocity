// =============================================================================
// PanelDropdown.qml — Dropdown control (square hairline field, our theme)
// =============================================================================
// Keyboard-accessible dropdown with hover states and auto-positioning.
//
// S7c restyle — the look, nothing else:
//   trigger  a square field on the pane fill (`colors.surface`). One 1 px
//            edge: `outline` at rest (a thing inside a container), `accent`
//            while the list is open — the focus edge. Hover and press are
//            tonal washes of `text` (6 % / 10 %); the open trigger keeps the
//            hover wash.
//   list     a pane (`colors.surface`) closed by one 1 px `border` edge. No
//            second edge, no glow, no effects import. Rows are square and
//            edge-less — hover and press washes only; the chosen option is
//            said in ink (`accent`, bold).
// Every fade runs on MotionConfig.snap, so reduce-motion and motion-scale
// cover the control by construction.
//
// PUBLIC API:
//   property string label           eyebrow above the trigger (showLabel)
//   property string value           the chosen value; callers may set it
//   property var options            [{value, label}] objects, or plain strings
//   property bool showLabel         false = trigger only
//   readonly property bool popupOpen
//   signal changed(string value)   a row was picked
//   function toggle() / close()    the list, from outside
//
// All colors resolve through ThemeConfig (surface / text / outline /
// border / accent) — no hardcoded rgb anywhere, so the control
// repaints correctly on theme switches.
// =============================================================================

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../config" as Config

Item {
    id: root
    width: parent ? parent.width : 140
    implicitHeight: showLabel && label !== "" ? 26 + Config.ControlConfig.space1 : 26

    property string label: ""
    property string value: ""
    property var options: []
    property bool showLabel: true

    signal changed(string value)

    readonly property bool popupOpen: menu.opened

    function optionValue(option) {
        return option && typeof option === "object" ? String(option.value) : String(option)
    }
    function optionLabel(option) {
        return option && typeof option === "object" ? String(option.label) : String(option)
    }
    function currentLabel() {
        for (var i = 0; i < options.length; i++) {
            if (optionValue(options[i]) === value) return optionLabel(options[i])
        }
        return value
    }
    function menuPosition() {
        var popupHeight = options.length * 30 + 8
        var belowY = trigger.height + 4
        if (belowY + popupHeight <= parent.height) return Qt.point(0, belowY)
        return Qt.point(0, -popupHeight - 4)
    }

    Column {
        anchors.fill: parent
        spacing: Config.ControlConfig.space1

        // Label (optional) — eyebrow style
        Text {
            visible: root.showLabel && root.label !== ""
            text: root.label
            font.family: Config.ControlConfig.fontSans
            font.pixelSize: 10
            font.bold: true
            font.letterSpacing: 1.0
            font.capitalization: Font.AllUppercase
            color: Config.ThemeConfig.colors.textDim
            elide: Text.ElideRight
        }

        // Trigger button — a square hairline field on the pane fill
        Rectangle {
            id: trigger
            width: parent.width
            height: 26
            // Square Rule: the field is a rectangle.
            radius: 0
            // Pane fill at rest. Hover, and the open state, are a tonal wash
            // of `text`; a press deepens it. Accent is never a fill here: it
            // is the focus edge.
            color: mouseArea.pressed
                   ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.10)
                   : mouseArea.containsMouse || menu.opened
                     ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
                     : Config.ThemeConfig.colors.surface
            // One 1 px edge: `outline` at rest, `accent` while the list is
            // open. Hover never changes the edge.
            border.color: menu.opened ? Config.ThemeConfig.colors.accent
                                      : Config.ThemeConfig.colors.outline
            border.width: 1
            Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }
            Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }

            Text {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.right: chevron.left; anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                text: root.currentLabel()
                font.family: Config.ControlConfig.fontMono
                font.pixelSize: 10
                color: Config.ThemeConfig.colors.text
                elide: Text.ElideRight
            }

            Text {
                id: chevron
                anchors.right: parent.right; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                // Astral PUA code points: "\u{…}", never a 4-digit "\uXXXX".
                text: menu.opened ? "\u{F0143}" : "\u{F0140}"
                font.family: Config.ControlConfig.fontNerd
                font.pixelSize: 9
                // Accent says "open", the same state as the focus edge; a
                // hover only lifts the chevron to `text`.
                color: menu.opened ? Config.ThemeConfig.colors.accent
                                   : mouseArea.containsMouse ? Config.ThemeConfig.colors.text
                                                             : Config.ThemeConfig.colors.textDim
            }

            MouseArea {
                id: mouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggle()
            }
        }
    }

    // Popup menu — an opaque pane closed by one hairline
    Popup {
        id: menu
        parent: root
        x: 0
        y: root.menuPosition().y
        width: trigger.width
        padding: 4

        background: Rectangle {
            // Square Rule. The surface fill is opaque, so the list covers
            // what is under it; the single `border` edge is all that
            // separates the pane — no second edge, no glow.
            radius: 0
            color: Config.ThemeConfig.colors.surface
            border.color: Config.ThemeConfig.colors.border
            border.width: 1
        }

        contentItem: Column {
            spacing: 0

            Repeater {
                model: root.options
                Rectangle {
                    width: trigger.width - 8
                    height: 30
                    // Square Rule. A row is a thing inside the pane: no edge,
                    // only the hover / press washes of `text`.
                    radius: 0
                    color: optionMA.pressed
                           ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.10)
                           : optionMA.containsMouse
                             ? Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.06)
                             : "transparent"
                    Behavior on color { ColorAnimation { duration: Config.MotionConfig.snap } }

                    Text {
                        anchors.left: parent.left; anchors.leftMargin: 10
                        anchors.right: parent.right; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: optionLabel(modelData)
                        font.family: Config.ControlConfig.fontMono
                        font.pixelSize: 10
                        // The chosen option is said in ink: accent, bold.
                        color: optionValue(modelData) === root.value
                               ? Config.ThemeConfig.colors.accent
                               : Config.ThemeConfig.colors.text
                        font.bold: optionValue(modelData) === root.value
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: optionMA
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.value = optionValue(modelData)
                            root.changed(root.value)
                            menu.close()
                        }
                    }
                }
            }
        }

        onOpenedChanged: if (!opened) menu.close()
    }

    function toggle() {
        menu.opened ? menu.close() : menu.open()
    }

    function close() {
        menu.close()
    }
}
