// =============================================================================
// SettingsConfig.qml — the settings app's type scale, ground and corner radius
// =============================================================================
//
// Draft §3.6: roles and sizes live here — the documented type source
// (DESIGN.md). Six steps and the one word face; a step stays even where
// nothing reads it today, because the scale is the contract, not a reader
// count. Weights are the engine's (`Font.Bold`) or nothing: DESIGN.md allows
// regular and bold only.
//
// Everything else this file once held moved or died (S21): colours are
// ThemeConfig's (the theme is the SSOT), spacing is Tokens', motion is
// MotionConfig's, and 72 members nobody read were deleted.
// =============================================================================

pragma Singleton

import QtQuick

QtObject {
    // =========================================================================
    // GROUND
    // =========================================================================

    // The ground: pure black under EVERY theme (owner's rule, 2026-12-25, Q21).
    // The window card, the dim behind it and the page roots read this — they
    // never take the theme's background. Group surfaces and controls stay on
    // the theme tokens.
    readonly property color ground:           "#000000"

    // =========================================================================
    // TYPOGRAPHY — the type scale
    // =========================================================================

    readonly property string fontFamily: "Space Grotesk"
    readonly property int fontSizeDisplay: 32
    readonly property int fontSizeHeadline: 24
    readonly property int fontSizeTitle: 18
    readonly property int fontSizeBody: 14
    readonly property int fontSizeLabel: 12
    readonly property int fontSizeSmall: 11

    // =========================================================================
    // BORDER RADIUS
    // =========================================================================

    // Corner radius — driven by SettingsConfigService.cornerRadius (set from the
    // Settings tab). Default 0 = OLED-sharp.
    property int cornerRadius: 0

    // ANIMATION durations moved to Config.MotionConfig (C1c unification) —
    // same bases, same tier mapping (fast 0.5 · normal 1.0 · slow 1.7), read
    // from settings-config.json's animationSpeed by MotionConfig's own intake.
}
