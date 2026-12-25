// =============================================================================
// ActiveWallpaperCard.qml — the hero figure: the live wallpaper, flat
// =============================================================================
// Recovered from the deleted bento OverviewTab (user request: bring the active
// wallpaper back), and since S9a the right half of the SYS INFO hero row
// (PLAN "SYS INFO first screen"): the live wallpaper as a flat figure — no
// card chrome, no header, radius 0, no tilt and no shader — with its
// name · PATH · CYCLE as the caption underneath. The caller sizes it: a
// fixed column, as tall as the hero row; the figure takes what the caption
// leaves.
//
// Data: SharedState.wallpaperPath / wallpaperName, pushed by
// WallpaperService.applyWallpaper(), so it updates the moment a wallpaper is
// set from the Wallpaper tab or externally. Video (live-library) wallpapers
// can't be decoded by Qt — previewSourceFor() resolves them to the service's
// cached poster frame. Clicking the figure deep-links to the Wallpaper tab
// (changeRequested → shell.openWallpapersTab()); the OPEN pill says so while
// the pointer rests on it, and leaves with the pointer. CYCLE still acts — it
// advances to a random wallpaper now, the same call as the service's own
// cycle tick — and carries the cycling state in its ink: the theme accent
// while the auto-cycle is on, a dim label while it is off.
//
// Burn-in: under the OLED SAFE clamp (ThemeConfig.metadata.oledClamp) the
// figure sits at 0.70 opacity, the caption ink is the clamped `text` token
// or dimmer, and the resting edge is an outlineVariant hairline. The accent
// edge and the OPEN pill exist only under the pointer.
//
// PUBLIC API:
//   signal changeRequested()      the figure was clicked — open WALLPAPERS
//   function previewSource()      what the Image shows ("" = nothing to show)
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../services" as Services

ColumnLayout {
    id: root

    signal changeRequested()

    // ── theme (every ink a ThemeConfig token or a tint of one) ──────────────
    readonly property color cText:  Config.ThemeConfig.colors.text
    readonly property color cBody:  Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.70)
    readonly property color cDim:   Config.ThemeConfig.colors.textDim
    readonly property color cRule:  Config.ThemeConfig.colors.outlineVariant
    readonly property color cEdge:  Config.ThemeConfig.colors.outline
    readonly property color cAccent: Config.ThemeConfig.colors.accent
    // The one bright plate on the page: 0.70 under the OLED SAFE clamp
    readonly property real figureOpacity: Config.ThemeConfig.metadata.oledClamp === false ? 1 : 0.70
    readonly property bool hasWallpaper: Config.SharedState.wallpaperPath !== ""

    function previewSource() {
        return Services.WallpaperService.previewSourceFor(Config.SharedState.wallpaperPath)
    }

    function cycleNow() {
        var svc = Services.WallpaperService
        var next = svc.selectRandomWallpaper()
        if (next) svc.applyWallpaper(next)
    }

    spacing: Config.Tokens.spacingSm

    // ── the figure ──────────────────────────────────────────────────────────
    Rectangle {
        id: figure
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: Config.Tokens.spacingXxl * 5   // never a mere strip
        radius: 0
        color: "transparent"
        border.color: previewMa.containsMouse ? root.cAccent : root.cRule
        border.width: 1
        clip: true
        Behavior on border.color { ColorAnimation { duration: Config.MotionConfig.snap } }

        Image {
            // Inside the hairline: a child draws over its parent's border
            anchors { fill: parent; margins: figure.border.width }
            source: root.previewSource()
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            // Decode at the rendered size — crisp on the QD-OLED at whatever
            // the column gives us, no oversized decode. (A 0 would mean "the
            // image's own size", i.e. a full 4K decode before the first layout.)
            sourceSize.width: Math.max(1, Math.round(figure.width))
            sourceSize.height: Math.max(1, Math.round(figure.height))
            opacity: root.figureOpacity
            Behavior on opacity {
                NumberAnimation { duration: Config.MotionConfig.swap; easing.type: Config.MotionConfig.ease }
            }
        }

        // Nothing set: the box says so (the caption says what to do)
        Text {
            anchors.centerIn: parent
            visible: !root.hasWallpaper
            text: "NO WALLPAPER"
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
            font.bold: true
            font.letterSpacing: 1
            color: root.cDim
        }

        // OPEN — where a click goes; a hover pill, gone with the pointer
        Rectangle {
            anchors { right: parent.right; bottom: parent.bottom; margins: Config.Tokens.spacingSm }
            width: openLbl.implicitWidth + 2 * Config.Tokens.spacingMd
            height: openLbl.implicitHeight + Config.Tokens.spacingSm
            radius: 0
            color: Config.ThemeConfig.colors.background
            border.color: root.cEdge
            border.width: 1
            visible: opacity > 0.01
            opacity: previewMa.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Config.MotionConfig.snap } }

            Text {
                id: openLbl
                anchors.centerIn: parent
                text: "OPEN"
                font.family: Config.ControlConfig.fontNerd
                font.pixelSize: Config.ControlConfig.fontSmall
                font.bold: true
                font.letterSpacing: 1
                color: root.cText
            }
        }

        MouseArea {
            id: previewMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.changeRequested()
        }
    }

    // ── the caption: name, then PATH · CYCLE ────────────────────────────────
    Text {
        Layout.fillWidth: true
        text: root.hasWallpaper ? Config.SharedState.wallpaperName : "WALLPAPER"
        font.family: Config.SettingsConfig.fontFamily
        font.pixelSize: Config.SettingsConfig.fontSizeLabel
        font.bold: true
        color: root.hasWallpaper ? root.cText : root.cDim
        elide: Text.ElideRight
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.Tokens.spacingSm

        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.hasWallpaper ? Config.SharedState.wallpaperPath
                                    : "CHOOSE ONE IN WALLPAPERS"
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: Config.ControlConfig.fontSmall
            color: root.cDim
            elide: root.hasWallpaper ? Text.ElideMiddle : Text.ElideRight
        }

        HudChip {
            text: "CYCLE"
            clickable: true
            accent: Services.WallpaperService.cyclingEnabled ? root.cAccent : root.cBody
            onPicked: root.cycleNow()
        }
    }
}
