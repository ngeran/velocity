// glyphs.mjs — Nerd Font code points for the nikos.llmgateway plugin.
//
// Names follow nerd-fonts glyphnames.json 3.5.1 (the md-* set). Every code point below was
// probed present in the installed JetBrainsMono Nerd Font (fc-list ":charset=<cp>") and
// rendered for a visual check before it was written here. They are written as \u{…} escapes
// so the file stays ASCII whatever font an editor uses.

// ============================================================
// SECTION: Glyph table
// ============================================================

const GLYPHS = {
  // md-server_network — the gateway is up
  serverNetwork: "\u{f048d}",
  // md-server_off — the gateway is down or not installed
  serverOff: "\u{f048f}",
  // md-restart — the unit is starting or stopping
  restart: "\u{f0709}",
  // md-alert — the unit failed
  alert: "\u{f0026}",
  // md-play / md-stop — the Start and Stop actions
  play: "\u{f040a}",
  stop: "\u{f04db}",
  // md-open_in_new — the dashboard link
  openInNew: "\u{f03cc}",
};

// ============================================================
// SECTION: Lookup
// ============================================================

// A miss returns "" — never a tofu box. Callers hide an empty glyph with `visible:`.
export function glyph(name) {
  return GLYPHS[name] || "";
}
