// =============================================================================
// HudDotRing.qml — dot-matrix ring gauge with a Doto numeral core
// =============================================================================
// The cluster's ring instrument, per the Doto reference mock: a circle of
// dots (lit fraction = value, accent on dim-LED track) around a big
// dot-matrix numeral (Doto) with a mono caption underneath — e.g. "23" over
// "GPU · 40°". Pure vector + text; repaints on value/colour/size change only,
// never per frame (OLED/CPU discipline).
//
// Restyled in place (draft §3.9): flat ink from the theme. The lit dots take
// the caller's accent at full strength, the track is a wash of `text`, the
// numeral is `text` and the caption `textDim` — every ink a ThemeConfig token
// or a tint of one, so the ring retints with the palette. Nothing here glows,
// layers or blends. The dots stay round: they are indicators, the one shape
// the Square Rule keeps. The core numeral is bold (regular and bold are the
// only weights) and never under Tokens.minDisplayPx.
//
// PUBLIC API:
//   property real value        0..100 — lit fraction of the ring
//   property string valueText  the big Doto numeral inside
//   property string caption    mono caption under the numeral ("" hides it)
//   property color accent      ink of the lit dots
//   property color trackColor  ink of the unlit dots
// =============================================================================

import QtQuick
import "../config" as Config

Item {
    id: root

    property real value: 0              // 0..100 — lit fraction of the ring
    property string valueText: "0"      // the big Doto numeral inside
    property string caption: ""         // mono caption under the numeral
    // The theme's accent by default: a gauge takes its ink from the active
    // scheme (owner's rule, 2026-12-24); a caller passes a tier token only
    // to show a severity.
    property color accent: Config.ThemeConfig.colors.accent
    property color trackColor: Config.ThemeConfig.tint(Config.ThemeConfig.colors.text, 0.20)

    onValueChanged: canvas.requestPaint()
    onAccentChanged: canvas.requestPaint()
    onTrackColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            var d = Math.min(width, height)
            if (d <= 24) return
            var cx = width / 2, cy = height / 2
            var r = d / 2 - 6
            var N = 40
            var dotR = Math.max(1.6, d / 68)
            var lit = Math.round(N * Math.max(0, Math.min(100, root.value)) / 100)
            for (var i = 0; i < N; i++) {
                var ang = -Math.PI / 2 + 2 * Math.PI * i / N
                ctx.beginPath()
                ctx.arc(cx + r * Math.cos(ang), cy + r * Math.sin(ang), dotR, 0, 2 * Math.PI)
                ctx.fillStyle = i < lit ? root.accent : root.trackColor
                ctx.fill()
            }
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: Math.round(root.height * 0.02)

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.valueText
            color: Config.ThemeConfig.colors.text
            font.family: Config.Tokens.fontDisplay
            font.bold: true
            font.pixelSize: Math.max(Config.Tokens.minDisplayPx, Math.round(root.height * 0.24))
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.caption !== ""
            text: root.caption
            color: Config.ThemeConfig.colors.textDim
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: Math.max(10, Math.round(root.height * 0.052))   // the 10 px value-face floor
            font.bold: true
            font.letterSpacing: 1.0
        }
    }
}
