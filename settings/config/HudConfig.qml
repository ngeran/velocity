// =============================================================================
// HudConfig.qml — instrument-cluster tokens for the HUD dashboard chrome
// =============================================================================
// The HUD follows the theme (owner decision, 2026-12-24): every colour here is
// a ThemeConfig token or a tint of one, so the chrome, the SYS INFO cards and
// the Core cluster move with the palette — cross-fade included — and sit
// under the OLED SAFE clamp by construction (text ≤ 0.70, textDim ≤ 0.25,
// hairlines ≤ 3 %). Nothing is pasted: the mock's fixed amber / cyan / slate
// literals are gone.
//
// The names are kept: every HUD surface reads them here. Non-HUD tab interiors
// (THEMES, CONTROL, …) read ThemeConfig directly; ThemeConfig stays the
// user-theme SSOT.
//
// Derived translucencies go through ThemeConfig.tint() — it takes a token's
// `#rrggbb` string or a color object. Never `withAlpha` on a color object
// (bar law).
// =============================================================================

pragma Singleton

import QtQuick

QtObject {
    // --- Surfaces ---
    // The panel is the theme's ground. The wells are a wash of the theme's
    // text, not a surface token: the clamp flattens the four surface tokens to
    // black, and a gauge well has to keep a step against the panel in every
    // theme. The alphas keep the wells where the old fixed literals sat.
    readonly property color panel:    ThemeConfig.colors.background
    readonly property color well:     ThemeConfig.tint(ThemeConfig.colors.text, 0.12)
    readonly property color wellDeep: ThemeConfig.tint(ThemeConfig.colors.text, 0.06)
    readonly property color ledDim:   ThemeConfig.tint(ThemeConfig.colors.text, 0.20)   // unlit LED segments

    // --- Edges: the theme's weight ladder (DESIGN.md) ---
    // `border` around containers, `outlineVariant` for cards and the quietest
    // lines.
    readonly property color borderHi: ThemeConfig.colors.border          // outer chrome
    readonly property color borderLo: ThemeConfig.colors.outlineVariant  // cards, dividers

    // --- Accents: the theme's tier colours (warm / cool / destructive) ---
    readonly property color amber:    ThemeConfig.colors.warning
    readonly property color cyan:     ThemeConfig.colors.info
    readonly property color red:      ThemeConfig.colors.error

    // --- Text tiers: the theme's two text tokens, stepped by tints ---
    // textHi is the clamped `text` token; the fixed slate it replaces was
    // ≈ 0.91 luminance, above the text clamp. Below `textDim` the tiers are
    // washes of it, faintest last.
    readonly property color textHi:    ThemeConfig.colors.text
    readonly property color textBody:  ThemeConfig.tint(ThemeConfig.colors.text, 0.70)
    readonly property color textMid:   ThemeConfig.colors.textDim
    readonly property color textDim:   ThemeConfig.tint(ThemeConfig.colors.textDim, 0.80)
    readonly property color textFaint: ThemeConfig.tint(ThemeConfig.colors.textDim, 0.60)

    // --- Grid backdrop ---
    readonly property color gridLine: ThemeConfig.tint(ThemeConfig.colors.text, 0.02)
    readonly property int gridStep: 32

    // --- Shape / glow ---
    readonly property int radiusSm: 4
    readonly property int radiusMd: 6
    readonly property real glowAlpha: 0.45

    // --- Typography (all installed on this host) ---
    readonly property string fontUi:   "Space Grotesk"   // labels, eyebrows
    readonly property string fontData: "JetBrains Mono"  // telemetry digits
    readonly property string fontDoto: "Doto"            // dot-matrix gauges

    // --- PCIe link rate: gen N ≈ 2.5 · 2^(N−1) GT/s per lane (gen 5 → 32) ---
    function gtRate(gen) { return Math.round(2.5 * Math.pow(2, gen - 1) * 10) / 10 }
}
