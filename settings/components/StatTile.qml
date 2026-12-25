// =============================================================================
// StatTile.qml — one live figure: caption, value, chart, proof line
// =============================================================================
// The stat tile of draft §3.4 (Ryoku Home.qml:1030-1075, adapted to our
// primitives). TELEMETRY says what is happening; SYS INFO says what happened,
// and a tile is the "what happened": one figure over its history.
//
//   CPU                              [trailing: a StatusBadge]
//   23 %
//   [synced Sparkline, 44 px, newest sample at the right edge]
//   UPDATED JUST NOW
//
//   caption  word face, 11 px bold caps, textDim, 1 px tracking
//   value    value face, 18 px bold, tabular figures, `text`; the unit after
//            it in 11 px `textDim`
//   chart    the synced Sparkline over `series`. Its stroke is the theme
//            accent — a gauge takes its ink from the active scheme (owner's
//            rule, 2026-12-24) — and there is no area fill: the accent is the
//            line and nothing more. A metric without a history ring shows
//            value and proof only; nothing is invented to fill the band.
//   proof    11 px `textDim`. `UPDATED <AGE>` when the source gives a real
//            last-sample time — the age is measured on the caller's clock
//            against that timestamp, never counted by a timer — else the
//            caller's qualifier, else no line. The line keeps its height
//            while empty, so a grid of tiles stays even and nothing jumps
//            when data arrives.
//
// Nothing here moves on its own. The value snaps on every sample (no
// count-up, no entrance); the only motion is the Sparkline's own one-step
// glide on append, on MotionConfig tokens so reduce-motion and motion-scale
// cover it. No timer and no service: the caller owns the data, the clock and
// the liveness gate — hand an empty `series` while the page is hidden and
// nothing under the tile changes at all.
//
// The grid is the caller's: 4 per row when the width allows (>= 4 x 112 +
// 3 x 8), else 2; 8 px gutters (Config.Tokens.spacingSm).
//
// PUBLIC API:
//   property string caption        typed in caps
//   property string value          the figure (default: an em dash = no reading)
//   property string unit           the suffix after the value ("" = none)
//   property var series            numbers, oldest -> newest; [] = no samples
//   property int capacity          the chart's window: the source's ring
//                                  length (MetricsService.historyMaxSamples).
//                                  X-spacing is constant, so it is the window,
//                                  never the current sample count
//   property real maximum          > 0 pins the chart's ceiling (100 for a
//                                  percentage); 0 = the chart eases to its
//                                  running max
//   property real sampleTime       epoch ms of the last sample, from the source
//                                  (0 = the source exposes no sample time)
//   property date now              the caller's clock (the card's one clock);
//                                  unset, the tile never claims an age
//   property string proof          the tile's real qualifier, drawn while there
//                                  is no sample time ("" = no line)
//   property color ink             the chart's stroke (the theme accent)
//   default property alias trailing   the slot right of the caption (a
//                                  StatusBadge); empty takes no gap
//   readonly property string proofLine   what the proof line says
//   readonly property int chartHeight    the chart's height (44)
// =============================================================================

import QtQuick
import QtQuick.Layouts
import "../config" as Config
import "../lib/age.mjs" as Age

ColumnLayout {
    id: root

    default property alias trailing: trailSlot.data

    property string caption: ""
    property string value: "\u2014"
    property string unit: ""
    property var series: []
    property int capacity: 130
    property real maximum: 0
    property real sampleTime: 0
    property date now
    property string proof: ""
    property color ink: Config.ThemeConfig.colors.accent

    readonly property int chartHeight: 44

    // A real age only: the sample's own timestamp against the caller's
    // clock. The clock can sit one tick behind a sample stamped between two
    // ticks — clamped, so an age is never negative and never missing for
    // that one second.
    readonly property string proofLine: {
        if (root.sampleTime > 0) {
            var at = root.now.getTime()
            if (!isNaN(at)) {
                var age = Age.ageLabel(root.sampleTime, Math.max(at, root.sampleTime))
                if (age !== "")
                    return "UPDATED " + age.toUpperCase()
            }
        }
        return root.proof
    }

    spacing: Config.Tokens.spacingXs

    // Caption, and whatever the caller trails it with
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.Tokens.spacingXs

        Text {
            id: captionText
            text: root.caption
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
            font.bold: true
            font.letterSpacing: 1
            font.capitalization: Font.AllUppercase
            color: Config.ThemeConfig.colors.textDim
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.maximumWidth: captionText.implicitWidth
        }

        // Trailing slot; hidden while empty, so it adds no gap
        Row {
            id: trailSlot
            visible: implicitWidth > 0
            spacing: Config.Tokens.spacingXs
            Layout.alignment: Qt.AlignVCenter
        }
    }

    // The figure and its unit
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.Tokens.spacingXs

        Text {
            text: root.value
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: Config.SettingsConfig.fontSizeTitle
            font.bold: true
            font.features: { "tnum": 1 }
            color: Config.ThemeConfig.colors.text
            Layout.alignment: Qt.AlignBaseline
        }

        Text {
            visible: root.unit !== ""
            text: root.unit
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
            font.bold: true
            font.features: { "tnum": 1 }
            color: Config.ThemeConfig.colors.textDim
            Layout.alignment: Qt.AlignBaseline
        }

        Item { Layout.fillWidth: true }
    }

    // The chart: the synced Sparkline, stroke only
    Sparkline {
        Layout.fillWidth: true
        Layout.preferredHeight: root.chartHeight
        samples: root.series
        capacity: root.capacity
        valueMax: root.maximum
        stroke: root.ink
        fill: "transparent"
        slideDuration: Config.MotionConfig.flap
        maxEaseDuration: Config.MotionConfig.flap
    }

    // The proof line. Its height is kept while empty (grid rows stay even)
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: proofText.implicitHeight

        Text {
            id: proofText
            anchors { left: parent.left; right: parent.right }
            visible: root.proofLine !== ""
            text: root.proofLine
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
            font.features: { "tnum": 1 }
            color: Config.ThemeConfig.colors.textDim
            elide: Text.ElideRight
        }
    }
}
