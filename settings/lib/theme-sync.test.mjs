// theme-sync.test.mjs — app-config text generators (I8 split)
// The full-literal assertions are the contract: users diff these files, so
// any transcription slip must fail here, not in a running ghostty.
import * as T from "./theme-sync.mjs"

let n = 0
function ok(cond, label) {
    n++
    if (!cond) { console.error("FAIL: " + label); process.exitCode = 1 }
}
function eq(got, want, label) {
    n++
    if (got !== want) {
        console.error("FAIL: " + label)
        const a = want.split("\n"), b = got.split("\n")
        for (let i = 0; i < Math.max(a.length, b.length); i++)
            if (a[i] !== b[i]) console.error(`  line ${i + 1}: want=${JSON.stringify(a[i])} got=${JSON.stringify(b[i])}`)
        process.exitCode = 1
    }
}

// 16-token fixture palette
const C = {
    background: "#000000", surface: "#0a0a0a", surfaceVariant: "#111111",
    surfaceContainer: "#161616", text: "#e0e0e0", textDim: "#808080",
    border: "#222222", outline: "#333333", outlineVariant: "#1a1a1a",
    primary: "#00dce5", secondary: "#007f85", accent: "#00b3ba",
    success: "#4caf50", warning: "#ff9800", error: "#f44336", info: "#00dce5"
}

// ── ghostty block ───────────────────────────────────────────────────────────
eq(T.ghosttyBlock(C),
   "# >>> quickshell-theme >>>\n" +
   "background = #000000\n" +
   "foreground = #e0e0e0\n" +
   "cursor-color = #00dce5\n" +
   "selection-background = #00dce5\n" +
   "selection-foreground = #000000\n" +
   "palette = 0=#000000\npalette = 1=#f44336\npalette = 2=#4caf50\n" +
   "palette = 3=#ff9800\npalette = 4=#00dce5\npalette = 5=#00b3ba\n" +
   "palette = 6=#00dce5\npalette = 7=#e0e0e0\npalette = 8=#333333\n" +
   "palette = 9=#f44336\npalette = 10=#4caf50\npalette = 11=#ff9800\n" +
   "palette = 12=#808080\npalette = 13=#007f85\npalette = 14=#00dce5\n" +
   "palette = 15=#e0e0e0\n" +
   "# <<< quickshell-theme <<<",
   "ghostty block exact")
ok(!T.ghosttyBlock(C).endsWith("\n"), "ghostty block has no trailing newline")

// ── ghostty theme file ──────────────────────────────────────────────────────
eq(T.ghosttyTheme("OLED Pure Black", C),
   "# OLED Pure Black - exported from Velocity\n" +
   "background = #000000\n" +
   "foreground = #e0e0e0\n" +
   "cursor-color = #00dce5\n" +
   "selection-background = #00dce5\n" +
   "selection-foreground = #000000\n" +
   "palette = 0=#000000\npalette = 1=#f44336\npalette = 2=#4caf50\n" +
   "palette = 3=#ff9800\npalette = 4=#00dce5\npalette = 5=#00b3ba\n" +
   "palette = 6=#00dce5\npalette = 7=#e0e0e0\npalette = 8=#333333\n" +
   "palette = 9=#f44336\npalette = 10=#4caf50\npalette = 11=#ff9800\n" +
   "palette = 12=#808080\npalette = 13=#007f85\npalette = 14=#00dce5\n" +
   "palette = 15=#e0e0e0\n",
   "ghostty theme exact")
ok(!T.ghosttyTheme("x", C).includes("quickshell-theme"), "ghostty theme carries no managed-block markers")
eq(T.ghosttyTheme("", C).split("\n")[0], "# velocity theme - exported from Velocity", "ghostty theme names a fallback")

// ── kitty ───────────────────────────────────────────────────────────────────
eq(T.kittyConf(C),
   "background #000000\nforeground #e0e0e0\ncursor #00dce5\n" +
   "selection_background #00dce5\nselection_foreground #000000\n" +
   "color0 #000000\ncolor1 #f44336\ncolor2 #4caf50\ncolor3 #ff9800\n" +
   "color4 #00dce5\ncolor5 #007f85\ncolor6 #00dce5\ncolor7 #e0e0e0\n" +
   "color8 #808080\ncolor9 #f44336\ncolor10 #4caf50\ncolor11 #ff9800\n" +
   "color12 #00dce5\ncolor13 #007f85\ncolor14 #00dce5\ncolor15 #e0e0e0\n",
   "kitty exact")
ok(T.kittyConf(C).endsWith("\n"), "kitty trailing newline")

// ── tmux ────────────────────────────────────────────────────────────────────
const tmux = T.tmuxConf(C)
ok(tmux.startsWith("# Managed by QuickShell ThemeService — sourced at END of tmux.conf.\n"), "tmux header")
eq(tmux.split("\n")[2],
   "set -g status-style \"bg=default,fg=#e0e0e0\"", "tmux status-style")
ok(tmux.includes("set -g status-left \"#[fg=#000000,bg=#00dce5,bold] #S #[bg=default] \"\n"), "tmux status-left")
ok(tmux.includes("#{?pane_in_mode,COPY ,}#{?client_prefix,PREFIX ,}#{?window_zoomed_flag,ZOOM ,}"), "tmux status-right conditionals")
ok(tmux.includes("setw -g clock-mode-colour \"#00dce5\"\n"), "tmux clock colour")
ok(tmux.split("\n").length === 14, "tmux line count (2 comments + 11 sets + trailing)")

// ── hyprlock ────────────────────────────────────────────────────────────────
const hl = T.hyprlockConf(C)
ok(hl.includes("background {\n    color = rgba(000000ff)\n}\n"), "hyprlock bg rgba (strip # + ff)")
ok(hl.includes("inner_color = rgba(161616ff)"), "hyprlock inner = surfaceContainer")
ok(hl.includes("outer_color = rgba(007f85ff)"), "hyprlock outer = secondary")
ok(hl.includes("font_color = rgba(e0e0e0ff)"), "hyprlock font = text")
ok(hl.includes("fail_text = <i>$FAIL ($ATTEMPTS)</i>"), "hyprlock fail_text placeholders intact")

// ── nvim ────────────────────────────────────────────────────────────────────
eq(T.nvimLua(C),
   "return {\n" +
   "  base00 = \"#000000\",\n  base01 = \"#0a0a0a\",\n  base02 = \"#111111\",\n" +
   "  base03 = \"#808080\",\n  base04 = \"#808080\",\n  base05 = \"#e0e0e0\",\n" +
   "  base06 = \"#e0e0e0\",\n  base07 = \"#e0e0e0\",\n  base08 = \"#f44336\",\n" +
   "  base09 = \"#ff9800\",\n  base0A = \"#ff9800\",\n  base0B = \"#4caf50\",\n" +
   "  base0C = \"#007f85\",\n  base0D = \"#00dce5\",\n  base0E = \"#00b3ba\",\n" +
   "  base0F = \"#f44336\"\n}",
   "nvim lua exact")

// ── rofi ────────────────────────────────────────────────────────────────────
eq(T.rofiRasi(C),
   "* {\n" +
   "    bg:          #000000;\n" +
   "    surface:     #0a0a0a;\n" +
   "    surfacevar:  #111111;\n" +
   "    text:        #e0e0e0;\n" +
   "    textdim:     #808080;\n" +
   "    primary:     #00dce5;\n" +
   "    secondary:   #007f85;\n" +
   "    accent:      #00b3ba;\n" +
   "    border:      #222222;\n" +
   "    outline:     #333333;\n" +
   "    outlinealt:  #1a1a1a;\n" +
   "    success:     #4caf50;\n" +
   "    warning:     #ff9800;\n" +
   "    error:       #f44336;\n" +
   "    info:        #00dce5;\n" +
   "}",
   "rofi rasi exact (unquoted hex)")

// ── btop ────────────────────────────────────────────────────────────────────
const bt = T.btopTheme(C)
ok(bt.startsWith("# velocity.theme — generated by Quickshell ThemeService. DO NOT EDIT.\n"), "btop header")
ok(bt.includes("theme[main_bg]=\"#000000\"\n"), "btop main_bg")
ok(bt.includes("theme[selected_fg]=\"#000000\"\n"), "btop selected_fg uses local bg var")
ok(bt.includes("theme[temp_start]=\"#007f85\"\ntheme[temp_mid]=\"#ff9800\"\ntheme[temp_end]=\"#f44336\"\n"), "btop temp gradient")
ok(bt.includes("theme[download_end]=\"#00dce5\"\ntheme[upload_start]=\"#00dce5\"\n"), "btop network gradients")
ok(bt.endsWith("theme[process_end]=\"#f44336\"\n"), "btop last line + trailing newline")
ok((bt.match(/^theme\[/gm) || []).length === 48, "btop key count (line-anchored; comment mention excluded)")

// ── gtk ─────────────────────────────────────────────────────────────────────
// GTK4/libadwaita and GTK3 use different named-color dialects; the service
// writes each to its own root (gtk.css is GTK's user-CSS entry point). The
// GTK3 file carries both: adw-gtk3's rules read the libadwaita names, Chromium
// looks the legacy `theme_*` ones up itself.
const gtk4 = T.gtk4ColorsCss(C)
ok(gtk4.startsWith("/* Managed by QuickShell ThemeService — do not edit. */\n"), "gtk4 css header")
ok(gtk4.includes("@define-color card_bg_color #161616;\n"), "gtk4 card = surfaceContainer")
ok(gtk4.includes("@define-color accent_fg_color #000000;\n"), "gtk4 accent_fg = background")
ok(gtk4.includes("@define-color insensitive_fg_color #808080;\n") && gtk4.endsWith("\n"), "gtk4 last line + newline")
ok((gtk4.match(/@define-color/g) || []).length === 27, "gtk4 define count")

const gtk3 = T.gtk3ColorsCss(C)
ok(gtk3.startsWith("/* Managed by QuickShell ThemeService — do not edit. */\n"), "gtk3 css header")
ok(gtk3.includes("@define-color theme_bg_color #000000;\n"), "gtk3 theme_bg = background")
ok(gtk3.includes("@define-color theme_base_color #0a0a0a;\n"), "gtk3 theme_base = surface")
ok(gtk3.includes("@define-color theme_selected_bg_color #00dce5;\n"), "gtk3 selected_bg = primary")
ok(gtk3.includes("@define-color theme_selected_fg_color #000000;\n"), "gtk3 selected_fg = background")
ok(gtk3.includes("@define-color insensitive_fg_color #808080;\n"), "gtk3 insensitive_fg = textDim")
ok(gtk3.includes("@define-color window_bg_color #000000;\n"), "gtk3 window_bg = background (adw-gtk3)")
ok(gtk3.includes("@define-color card_bg_color #161616;\n"), "gtk3 card = surfaceContainer")
ok(gtk3.includes("@define-color sidebar_backdrop_color #000000;\n"), "gtk3 unfocused sidebar = background")
ok(gtk3.endsWith("@define-color error_bg_color #f44336;\n"), "gtk3 last line + newline")
ok((gtk3.match(/@define-color/g) || []).length === 45, "gtk3 define count")
const gtk3Names = [...gtk3.matchAll(/@define-color (\w+) /g)].map(m => m[1])
ok(new Set(gtk3Names).size === 45, "gtk3 names are unique")
ok(!gtk4.includes("theme_bg_color"), "gtk4 stays libadwaita-only")
eq(gtk3,
    "/* Managed by QuickShell ThemeService — do not edit. */\n" +
    "@define-color theme_fg_color #e0e0e0;\n" +
    "@define-color theme_text_color #e0e0e0;\n" +
    "@define-color theme_bg_color #000000;\n" +
    "@define-color theme_base_color #0a0a0a;\n" +
    "@define-color theme_selected_bg_color #00dce5;\n" +
    "@define-color theme_selected_fg_color #000000;\n" +
    "@define-color insensitive_bg_color #111111;\n" +
    "@define-color insensitive_fg_color #808080;\n" +
    "@define-color insensitive_base_color #0a0a0a;\n" +
    "@define-color theme_unfocused_fg_color #808080;\n" +
    "@define-color theme_unfocused_text_color #e0e0e0;\n" +
    "@define-color theme_unfocused_bg_color #000000;\n" +
    "@define-color theme_unfocused_base_color #0a0a0a;\n" +
    "@define-color theme_unfocused_selected_bg_color #00dce5;\n" +
    "@define-color theme_unfocused_selected_fg_color #000000;\n" +
    "@define-color borders #222222;\n" +
    "@define-color unfocused_borders #222222;\n" +
    "@define-color warning_color #ff9800;\n" +
    "@define-color error_color #f44336;\n" +
    "@define-color success_color #4caf50;\n" +
    "@define-color content_view_bg #0a0a0a;\n" +
    "@define-color text_view_bg #0a0a0a;\n" +
    "@define-color window_bg_color #000000;\n" +
    "@define-color window_fg_color #e0e0e0;\n" +
    "@define-color view_bg_color #0a0a0a;\n" +
    "@define-color view_fg_color #e0e0e0;\n" +
    "@define-color headerbar_bg_color #000000;\n" +
    "@define-color headerbar_fg_color #e0e0e0;\n" +
    "@define-color sidebar_bg_color #0a0a0a;\n" +
    "@define-color sidebar_fg_color #e0e0e0;\n" +
    "@define-color sidebar_backdrop_color #000000;\n" +
    "@define-color dialog_bg_color #0a0a0a;\n" +
    "@define-color dialog_fg_color #e0e0e0;\n" +
    "@define-color card_bg_color #161616;\n" +
    "@define-color card_fg_color #e0e0e0;\n" +
    "@define-color popover_bg_color #0a0a0a;\n" +
    "@define-color popover_fg_color #e0e0e0;\n" +
    "@define-color accent_color #00dce5;\n" +
    "@define-color accent_bg_color #00dce5;\n" +
    "@define-color accent_fg_color #000000;\n" +
    "@define-color destructive_color #f44336;\n" +
    "@define-color destructive_bg_color #f44336;\n" +
    "@define-color success_bg_color #4caf50;\n" +
    "@define-color warning_bg_color #ff9800;\n" +
    "@define-color error_bg_color #f44336;\n",
    "gtk3 css exact")

// ── opencode ────────────────────────────────────────────────────────────────
const ocThemeText = T.opencodeTheme(C)
ok(ocThemeText.endsWith("\n"), "opencode theme trailing newline")
const ocTheme = JSON.parse(ocThemeText)
ok(ocTheme.$schema === "https://opencode.ai/theme.json", "opencode theme schema url")
ok(ocTheme.base.text.base === C.text && ocTheme.base.text.muted === C.textDim,
   "opencode text base/muted")
ok(ocTheme.base.text.selection === C.text, "opencode text selection uses foreground")
ok(ocTheme.base.background.selection === "#004245",
   "opencode background selection mixes background with primary")
ok(ocTheme.base.background.base === C.background &&
   ocTheme.base.background.raised.base === C.surface &&
   ocTheme.base.background.raised.high === C.surfaceContainer &&
   ocTheme.base.background.raised.max === C.surfaceVariant,
   "opencode background + raised surfaces")
ok(ocTheme.base.text.feedback.error.base === C.error &&
   ocTheme.base.text.feedback.warning.base === C.warning &&
   ocTheme.base.text.feedback.success.base === C.success &&
   ocTheme.base.text.feedback.info.base === C.info,
   "opencode feedback tokens")
ok(ocTheme.base.text.action.primary.base === C.primary &&
   ocTheme.base.text.action.secondary.base === C.secondary &&
   ocTheme.base.text.action.destructive.base === C.error,
   "opencode text actions")
ok(ocTheme.base.syntax.keyword === C.primary && ocTheme.base.syntax.variable === C.accent &&
   ocTheme.base.syntax.string === C.success && ocTheme.base.syntax.number === C.warning,
   "opencode syntax mapping")
ok(ocTheme.base.markdown.heading === C.primary && ocTheme.base.markdown.link === C.secondary &&
   ocTheme.base.markdown.code === C.success && ocTheme.base.markdown.codeBlock === C.text,
   "opencode markdown mapping")
ok(ocTheme.base["@dialog"].background.base === C.surface &&
   ocTheme.base["@dialog"]["@footer"].text.muted === C.textDim,
   "opencode dialog tokens")
ok(ocTheme.base.categorical.includes("blue") && ocTheme.base.categorical.includes("red"),
   "opencode categorical hues")
const ocHues = ocTheme.dark.hue
ok(ocHues.accent === "$hue.blue" && ocHues.interactive === "$hue.blue" &&
   ocHues.neutral === "$hue.gray", "opencode required semantic hues")
let ocScalesOk = true
for (const name of ["gray", "blue", "orange", "purple", "red", "green"]) {
    const scale = ocHues[name]
    for (const step of ["100", "200", "300", "400", "500", "600", "700", "800", "900"])
        if (!scale || !/^#[0-9a-f]{6}$/i.test(scale[step])) ocScalesOk = false
}
ok(ocScalesOk, "opencode dark hue scales complete (9 hex steps × 6 hues)")
ok(ocHues.blue["400"] === C.primary, "opencode hue 400 anchors to palette token")
const ocBad = T.opencodeTheme(Object.assign({}, C, { background: "junk", primary: "#12" }))
ok(!ocBad.includes("NaN"), "opencode malformed tokens never emit NaN")

// Fills and labels are separate tokens: OpenCode paints background.action.*
// behind text.action.*, so every filled state must be readable — both with
// its own label and with plain text (the primary hover fill doubles as the
// generic hover backdrop under ordinary rows).
function ocContrast(a, b) {
    const lum = (hex) => {
        const rgb = [1, 3, 5].map((i) => parseInt(hex.substring(i, i + 2), 16) / 255)
            .map((s) => (s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4)))
        return 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
    }
    const x = lum(a), y = lum(b)
    return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05)
}
const ocActionStates = ["$hovered", "$focused", "$selected", "$pressed", "$disabled"]
let ocRestOk = true, ocPairOk = true, ocPlainOk = true, ocDiffOk = true
for (const v of ["primary", "secondary", "destructive"]) {
    const bg = ocTheme.base.background.action[v], fg = ocTheme.base.text.action[v]
    if (bg.base !== "transparent") ocRestOk = false
    for (const s of ocActionStates) {
        if (bg[s] !== "transparent" && bg[s] === fg[s]) ocDiffOk = false
        if (bg[s] !== "transparent" && ocContrast(fg[s], bg[s]) < 4.5) ocPairOk = false
        if (bg[s] !== "transparent" && ocContrast(C.text, bg[s]) < 4.5) ocPlainOk = false
    }
}
ok(ocRestOk, "opencode action fills are transparent at rest")
ok(ocDiffOk, "opencode action label never equals its fill")
ok(ocPairOk, "opencode action labels reach 4.5:1 on their fill")
ok(ocPlainOk, "opencode action fills stay readable under plain text")
ok(ocTheme.base.text.action.primary.$selected === C.primary, "opencode selected label keeps accent colour")
ok(ocTheme.base["@dialog"].text.action.primary.$hovered === C.text &&
    ocContrast(C.text, C.surfaceContainer) >= 4.5,
    "opencode dialog hover label contrasts with its hover fill")
// An accent that is already readable under the palette's text is kept untouched.
const ocDarkAccent = JSON.parse(T.opencodeTheme(Object.assign({}, C, { primary: "#343d41" })))
ok(ocDarkAccent.base.background.action.primary.$focused === "#343d41",
    "opencode readable accent is not dimmed")
// The same rules hold on a light palette.
const ocLightPalette = Object.assign({}, C, {
    background: "#ffffff", surface: "#ffffff", surfaceVariant: "#f0f0f0",
    surfaceContainer: "#e8e8e8", text: "#111111", textDim: "#666666"
})
const ocLight = JSON.parse(T.opencodeTheme(ocLightPalette))
let ocLightOk = true
for (const v of ["primary", "destructive"]) {
    const bg = ocLight.base.background.action[v], fg = ocLight.base.text.action[v]
    for (const s of ["$hovered", "$focused", "$pressed"])
        if (ocContrast(fg[s], bg[s]) < 4.5 || ocContrast(ocLightPalette.text, bg[s]) < 4.5) ocLightOk = false
}
ok(ocLightOk, "opencode action pairs stay readable on a light palette")
// Degenerate palette (grey on grey): the most readable label wins and nothing breaks.
const ocDegeneratePalette = Object.assign({}, C, { text: "#777777", primary: "#555555" })
const ocDegenerate = JSON.parse(T.opencodeTheme(ocDegeneratePalette))
const ocDegenerateFill = ocDegenerate.base.background.action.primary.$focused
ok(/^#[0-9a-f]{6}$/i.test(ocDegenerateFill) &&
    ocContrast(ocDegenerate.base.text.action.primary.$focused, ocDegenerateFill) >= 4.5,
    "opencode degenerate palette still picks a readable label")
ok(!T.opencodeTheme(Object.assign({}, C, { text: "junk", primary: "#zz", error: "" })).includes("NaN"),
    "opencode unusable accents never emit NaN")

const ocCliIn = JSON.stringify({
    "$schema": "https://opencode.ai/v2/cli.json",
    "theme": { "name": "system", "mode": "system", "custom": "keep" },
    "diffs": { "wrap": "word" },
    "session": { "sidebar": "auto", "scrollbar": false },
    "animations": true,
    "vendor": { "x": 1 }
}, null, 2)
const ocCliText = T.opencodeCli(ocCliIn)
ok(ocCliText.endsWith("\n"), "opencode cli trailing newline")
const ocCli = JSON.parse(ocCliText)
ok(ocCli.theme.name === "velocity" && ocCli.theme.mode === "dark",
   "opencode cli selects managed velocity dark theme")
ok(ocCli.theme.custom === "keep", "opencode cli preserves unknown theme field")
ok(ocCli.$schema === "https://opencode.ai/v2/cli.json" && ocCli.diffs.wrap === "word" &&
   ocCli.session.scrollbar === false && ocCli.animations === true && ocCli.vendor.x === 1,
   "opencode cli preserves unrelated settings")
const ocFresh = JSON.parse(T.opencodeCli(""))
ok(ocFresh.theme.name === "velocity" && ocFresh.theme.mode === "dark" &&
   Object.keys(ocFresh).length === 1, "opencode cli empty input fallback")
const ocBroken = JSON.parse(T.opencodeCli("{not json"))
ok(ocBroken.theme.name === "velocity" && ocBroken.theme.mode === "dark",
   "opencode cli invalid JSON fallback")
const ocNonObj = JSON.parse(T.opencodeCli('{"theme":"system","x":1}'))
ok(ocNonObj.theme.name === "velocity" && ocNonObj.x === 1,
   "opencode cli replaces non-object theme while preserving siblings")

// ── matugen mapping ─────────────────────────────────────────────────────────
const D = {
    background: "#000000", surface: "#050505", surfaceVariant: "#0d0d0d",
    surfaceContainer: "#101010", text: "#ffffff", textDim: "#666666",
    border: "#111111", outline: "#222222", outlineVariant: "#0e0e0e",
    primary: "#00dce5", secondary: "#00838f", accent: "#00acc1",
    success: "#2e7d32", warning: "#f57c00", error: "#c62828", info: "#00dce5"
}
const MG = { colors: {
    background:       { dark: { color: "#101010" } },
    surface:          { dark: { color: "#1a1a1a" } },
    surface_variant:  { dark: { color: "#202020" } },
    surface_container:{ dark: { color: "#262626" } },
    on_surface:       { dark: { color: "#e5e5e5" } },
    on_surface_variant: { dark: { color: "#a0a0a0" } },
    outline:          { dark: { color: "#505050" } },
    outline_variant:  { dark: { color: "#303030" } },
    primary:          { dark: { color: "#11ddee" } },
    secondary:        { dark: { color: "#223344" } },
    tertiary:         { dark: { color: "#334455" } },
    error:            { dark: { color: "#ff0000" } }
}}
const b = T.matugenSchemeToBundle(MG, D)
ok(b.background === "#101010" && b.surface === "#1a1a1a", "matugen bg/surface")
ok(b.surfaceVariant === "#202020" && b.surfaceContainer === "#262626", "matugen surface variants")
ok(b.text === "#e5e5e5" && b.textDim === "#a0a0a0", "matugen text (on_surface / on_surface_variant)")
ok(b.outline === "#505050" && b.outlineVariant === "#303030" && b.border === "#303030",
   "matugen outlines (border = outlineVariant)")
ok(b.primary === "#11ddee" && b.secondary === "#223344" && b.accent === "#334455", "matugen primaries")
ok(b.error === "#ff0000", "matugen error")
ok(b.success === "#2e7d32" && b.warning === "#f57c00", "MY has no success/warning → defaults")
ok(b.info === "#11ddee", "info follows the resolved primary")

// fallbacks
const b2 = T.matugenSchemeToBundle({ colors: {
    on_background: { dark: { color: "#f0f0f0" } },
    surface_variant: { dark: { color: "#202020" } }
}}, D)
ok(b2.text === "#f0f0f0", "text falls back to on_background")
ok(b2.surfaceContainer === "#202020", "surface_container falls back to surface_variant")
ok(b2.surface === D.surface && b2.primary === D.primary, "missing keys → defaults")
ok(T.matugenSchemeToBundle({}, D).background === D.background, "no colors block → all defaults")
ok(T.matugenSchemeToBundle(null, D).text === D.text, "null parsed → all defaults")
const b3 = T.matugenSchemeToBundle({ colors: {
    background: { dark: { color: 12345 } }   // non-string → treated absent
}}, D)
ok(b3.background === D.background, "non-string color rejected")
const b4 = T.matugenSchemeToBundle({ colors: {
    background: { light: { color: "#ffffff" } }   // only light → absent (dark required)
}}, D)
ok(b4.background === D.background, "light-only variant ignored (dark scheme contract)")

console.log(`theme-sync.test: ${n} asserts`)

// ── dominant color (P5) ─────────────────────────────────────────────────────
// 2×2 image: three #64B2CB-ish blue pixels, one #F87171 red → blue wins on
// count, red loses; quantization folds near-identical neighbors together.
const two = "64b2cb" + "66b4c9" + "62b0c7" + "f87171"
ok(T.dominantHexFromRgbBytes(two) === "#60B0C0", "dominant: mode count wins (quantized)")
// tie 1-1 → darkest wins (matugen --prefer darkness intent)
const tie = "f87171" + "201830"
ok(T.dominantHexFromRgbBytes(tie) === "#201030", "dominant: tie breaks darkest")
// odd junk tolerated
ok(T.dominantHexFromRgbBytes("zz64b2c") === "", "dominant: non-hex/short → empty")
ok(T.dominantHexFromRgbBytes("") === "", "dominant: empty → empty")
