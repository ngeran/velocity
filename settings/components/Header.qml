// =============================================================================
// Header.qml — the masthead (the card's top strip, right of the index)
// =============================================================================
// 34 px, after the Ryoku hub's sheet masthead (draft §3.2):
//
//   04.3  CONTROL / AUDIO          P 05/07 · SUMI · 18:40   [power strip]
//  |    .    |    .    |    .    |    .    |    .    |    .    |
//
// LEFT: the page numeral in the value face, accent — the sub-page's own
//   ("04.3") while one is shown; then the page name in the word face, bold
//   caps; then "/ <sub-page or subtitle>" in textDim. Every string comes
//   from the nav registry: the masthead keeps no key table of its own.
// RIGHT: the facts row — P <page>/<pages> · <theme> · HH:MM — in the value
//   face, 10 px, textDim, a 3 px dot between facts. It hides the moment it
//   would crowd the lead, long before the power strip would have to move.
// FAR RIGHT: the PowerStrip, unchanged.
// BOTTOM: the TickRule — a hairline with a tick every 8 px — from the left
//   edge up to the strip; the plain hairline under the strip. A 24 × 3 px
//   accent read marker rides the rule at the page's scroll position while
//   the page scrolls and fades 1.2 s after the scroll rests (README burn-in
//   doctrine: nothing transient outlives 1.5 s of idle). A tab switch moves
//   the number without a scroll, so the marker does not flash then.
//
// The masthead owns no clock. SettingsWindowShell runs the card's one 1 s
// clock (gated on the window being shown) and hands `now` down.
//
// Retired here (S5): the pulsing LIVE pill and its infinite loop, the
// operator badge and its `sh -c cat` identity probe — the operator's name
// and role live on SYS INFO now, read through a FileView.
//
// PUBLIC API:
//   property var registry       nav registry entries
//   property string contextKey  the current tab key
//   property string subKey      the current sub-page key ("" = the tab itself)
//   property date now           the shell's clock
//   property real pageProgress  where the current page is scrolled, 0..1;
//                                below 0 = the page reports none
//   signal logsActivated()      kept: SettingsWindowShell connects it
// =============================================================================

import QtQuick
import "../config" as Config
import "../lib/nav-registry.mjs" as NavRegistry

Rectangle {
    id: headerRoot

    // =========================================================================
    // PUBLIC API
    // =========================================================================
    signal logsActivated()

    property var registry: []
    property string contextKey: ""
    property string subKey: ""
    property date now: new Date()
    property real pageProgress: -1

    // =========================================================================
    // GEOMETRY AND TOKENS (draft §3.2; spacing reads Config.Tokens)
    // =========================================================================
    readonly property int mastheadHeight: 34
    // The lead and the facts row share one 14 px band, 8 px below the top:
    // the tick rule owns the bottom 7 px.
    readonly property int wordsTop: 8
    readonly property int wordsHeight: 14
    readonly property int markerWidth: 24
    readonly property int markerHeight: 3
    // How long the read marker outlives the last scroll event. The README's
    // burn-in doctrine caps transient overlays at 1.5 s of idle.
    readonly property int restFadeMs: 1200

    implicitHeight: mastheadHeight
    color: "transparent"
    radius: 0

    // =========================================================================
    // DERIVED STRINGS — every word from the nav registry
    // =========================================================================
    readonly property var entry: NavRegistry.entryOf(registry, contextKey)
    // The sub-page named after the tab, when its key is the current one.
    readonly property var sub: (entry && entry.subs)
        ? (entry.subs.find(function (s) { return s.key === headerRoot.subKey }) || null)
        : null
    readonly property string numeralText: sub ? sub.numeral : (entry ? entry.numeral : "")
    readonly property string labelText: entry ? entry.label : ""
    readonly property string whereText: "/ " + (sub ? sub.label : (entry ? entry.subtitle : ""))
    // "P 04/07" — the page's numeral over the count of pages.
    readonly property string pageFact: "P " + (entry ? entry.numeral : "--") + "/" + pad2(registry.length)
    readonly property string themeFact: ("" + (Config.ThemeConfig.metadata.name || "")).toUpperCase()
    readonly property string timeFact: Qt.formatDateTime(now, "HH:mm")

    function pad2(n) {
        return n < 10 ? "0" + n : "" + n
    }

    function clamp01(value) {
        return Math.max(0, Math.min(1, value))
    }

    // =========================================================================
    // FAR RIGHT — the power strip (unchanged)
    // =========================================================================
    PowerStrip {
        id: powerStrip
        anchors {
            right: parent.right
            rightMargin: Config.Tokens.spacingXl
            verticalCenter: parent.verticalCenter
        }
    }

    // =========================================================================
    // BOTTOM — the tick rule up to the strip, the hairline under it
    // =========================================================================
    TickRule {
        id: ruler
        anchors {
            left: parent.left
            right: powerStrip.left
            rightMargin: Config.Tokens.spacingMd
            bottom: parent.bottom
        }
    }

    // The end room (under the strip) keeps the plain 1 px hairline. The
    // Canvas paints its own baseline, so this one starts where it ends.
    Rectangle {
        id: endHairline
        anchors {
            left: ruler.right
            right: parent.right
            bottom: parent.bottom
        }
        height: 1
        radius: 0
        color: Config.ThemeConfig.colors.outlineVariant
    }

    // Read marker — transient accent, never lit at rest.
    Rectangle {
        id: readMarker
        y: ruler.y + 3
        x: ruler.x + headerRoot.clamp01(pageProgress) * Math.max(0, ruler.width - width)
        width: headerRoot.markerWidth
        height: headerRoot.markerHeight
        radius: 0
        color: Config.ThemeConfig.colors.accent
        opacity: 0
        visible: headerRoot.pageProgress >= 0

        Behavior on opacity {
            NumberAnimation {
                duration: Config.MotionConfig.move
                easing.type: Config.MotionConfig.ease
            }
        }
    }

    // =========================================================================
    // READ MARKER STATE
    // =========================================================================
    // A scroll lights the marker and restarts a single-shot rest timer; idle,
    // the timer never runs. (Visibility-gated by construction: a page only
    // scrolls while the card is shown.)
    Timer {
        id: restTimer
        interval: headerRoot.restFadeMs
        onTriggered: readMarker.opacity = 0
    }

    // False for the event-loop turn in which the tab changes, so the marker
    // ignores the progress jump a tab switch produces.
    property bool _pageSteady: true
    // The last progress value delivered. A page that only now reports its
    // position (it finished loading, or it was switched to) is not a scroll:
    // the marker lights only when a position moves between two valid values.
    property real _lastProgress: -1

    onPageProgressChanged: {
        var was = headerRoot._lastProgress
        headerRoot._lastProgress = headerRoot.pageProgress
        if (!headerRoot._pageSteady || headerRoot.pageProgress < 0 || was < 0)
            return
        readMarker.opacity = 1
        restTimer.restart()
    }

    onContextKeyChanged: {
        headerRoot._pageSteady = false
        restTimer.stop()
        readMarker.opacity = 0
        Qt.callLater(function () { headerRoot._pageSteady = true })
    }

    // =========================================================================
    // LEFT — numeral · name · / where
    // =========================================================================
    Row {
        id: lead
        anchors {
            left: parent.left
            leftMargin: Config.Tokens.spacingXl
            top: parent.top
            topMargin: headerRoot.wordsTop
        }
        height: headerRoot.wordsHeight
        spacing: Config.Tokens.spacingSm

        Text {
            // "04.3" — the page numeral, or the sub-page's while one is shown
            id: numeral
            anchors.verticalCenter: parent.verticalCenter
            text: headerRoot.numeralText
            color: Config.ThemeConfig.colors.accent
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: Config.ControlConfig.fontSmall
            font.letterSpacing: 1
            font.features: { "tnum": 1 }
        }

        Text {
            id: name
            anchors.verticalCenter: parent.verticalCenter
            text: headerRoot.labelText
            color: Config.ThemeConfig.colors.text
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
            font.bold: true
            font.letterSpacing: 1
        }

        Text {
            id: where
            anchors.verticalCenter: parent.verticalCenter
            text: headerRoot.whereText
            color: Config.ThemeConfig.colors.textDim
            font.family: Config.SettingsConfig.fontFamily
            font.pixelSize: Config.SettingsConfig.fontSizeSmall
            font.letterSpacing: 1
        }
    }

    // =========================================================================
    // RIGHT — P 04/07 · THEME · HH:MM
    // =========================================================================
    Row {
        id: facts
        anchors {
            right: powerStrip.left
            rightMargin: Config.Tokens.spacingMd
            top: parent.top
            topMargin: headerRoot.wordsTop
        }
        height: headerRoot.wordsHeight
        spacing: Config.Tokens.spacingMd
        // Hides the moment it would crowd the lead — the strip never moves.
        visible: x >= lead.x + lead.width + Config.Tokens.spacingMd

        Fact { text: headerRoot.pageFact; head: true }
        Fact { text: headerRoot.themeFact }
        Fact { text: headerRoot.timeFact }
    }

    // One fact: a 3 px dot when it follows another, then the value in the
    // value face.
    component Fact: Row {
        id: fact

        // The fact's value, and whether it opens the row (no dot before it).
        property string text: ""
        property bool head: false

        spacing: Config.Tokens.spacingMd

        Rectangle {
            visible: !fact.head
            width: 3
            height: 3
            radius: 0
            color: Config.ThemeConfig.colors.textDim
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: fact.text
            color: Config.ThemeConfig.colors.textDim
            font.family: Config.ControlConfig.fontNerd
            font.pixelSize: Config.ControlConfig.fontSmall
            font.letterSpacing: 1
            font.features: { "tnum": 1 }
        }
    }
}
