// model.mjs — pure logic for the nikos.llmgateway plugin (no QML, no IO).
//
// Every function is plain data in → plain data out, so model.test.mjs can pin it with node
// asserts. LlmGatewayService calls in here to turn raw probe text into state; the views call
// in here for tone, glyph and text. Nothing in this file reads a setting or runs a process.

// ============================================================
// SECTION: Constants
// ============================================================

// The systemd user unit the gateway runs as, and the address its HTTP door listens on.
// Both are plugin settings (manifest.json, read by LlmGatewayService.configure): the
// gateway must stay portable, so nothing here is hardcoded — another machine is another
// value in Settings ▸ Plugins. The defaults are this machine's: the unit omni-nix
// installs, and the address the gateway has used since the autostart deploy.
export const DEFAULT_UNIT_NAME = "llm-gateway";
export const DEFAULT_BASE_URL = "http://127.0.0.1:24681";

// Floor for the poll interval: a faster cadence would be an idle-time CPU cost for nothing.
export const MIN_INTERVAL_SEC = 2;

// ============================================================
// SECTION: Settings values
// ============================================================

// Settings arrive as whatever Settings holds — possibly empty, possibly a typo. These
// bring a value back to a safe shape before the service uses it: anything unusable falls
// back to the default, so a bad value in Settings can never take the probe down.

// A unit name goes to systemctl as one argv entry, so it must be a single word: systemd's
// own alphabet (letters, digits, and -_.: @, where @ marks a template instance). It also
// needs at least one letter or digit — names made only of punctuation (".", "..", "-")
// are systemd rejects too, so they fall back instead of reading NOT INSTALLED.
export function normalizeUnitName(value) {
  const name = String(value || "").trim();
  const shaped = /^[A-Za-z0-9_.:@-]+$/.test(name);
  const hasWord = /[A-Za-z0-9]/.test(name);
  return shaped && hasWord ? name : DEFAULT_UNIT_NAME;
}

// The base URL loses surrounding whitespace and any trailing slashes, so
// "http://host:24681/" and "http://host:24681" behave the same. It must name an http(s)
// address; anything else falls back to the default.
export function normalizeBaseUrl(value) {
  const url = String(value || "").trim().replace(/\/+$/, "");
  return /^https?:\/\/[^\s]+$/.test(url) ? url : DEFAULT_BASE_URL;
}

// The two endpoints under the base URL: the health probe — the only request the bar ever
// makes, and it never carries the admin token (the dashboard page asks for it in the
// browser) — and the dashboard link, which only ever goes to the browser.
export function healthUrl(baseUrl) {
  return normalizeBaseUrl(baseUrl) + "/healthz";
}

export function dashboardUrl(baseUrl) {
  return normalizeBaseUrl(baseUrl) + "/dashboard";
}

// ============================================================
// SECTION: Unit status parsing
// ============================================================

// `systemctl show` prints one `KEY=value` per line. A value can itself contain "=" (unit
// descriptions do), so every line splits on the FIRST "=" only.
export function parseStatus(text) {
  const status = { loadState: "", activeState: "", subState: "", startedAt: 0 };
  const lines = String(text || "").split("\n");
  for (const line of lines) {
    const separator = line.indexOf("=");
    if (separator <= 0) continue;
    const key = line.slice(0, separator);
    const value = line.slice(separator + 1);
    if (key === "LoadState") status.loadState = value;
    else if (key === "ActiveState") status.activeState = value;
    else if (key === "SubState") status.subState = value;
    else if (key === "ExecMainStartTimestamp") status.startedAt = parseTimestamp(value);
  }
  return status;
}

// systemd prints wall-clock timestamps in the unit's local zone, e.g.
// "Thu 2026-12-24 12:44:13 EST": a leading weekday, a trailing zone abbreviation. The pattern
// is therefore NOT anchored — it finds the date-time inside whatever wraps it — and the
// constructor below builds LOCAL time too, which is why the zone can be left out.
// An empty value (the unit never started) yields 0.
const TIMESTAMP_PATTERN = /(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})/;

function parseTimestamp(value) {
  const match = TIMESTAMP_PATTERN.exec(value);
  if (!match) return 0;
  const startedAt = new Date(
    Number(match[1]), Number(match[2]) - 1, Number(match[3]),
    Number(match[4]), Number(match[5]), Number(match[6]),
  ).getTime();
  return Number.isFinite(startedAt) ? startedAt : 0;
}

// ============================================================
// SECTION: State
// ============================================================

// The states systemd reports that this plugin tells apart. Everything else (nothing parsed
// yet, "reloading", a probe that failed) folds into "unknown"; a unit systemd does not know
// is "not-found" whatever ActiveState says.
const UNIT_STATES = ["active", "activating", "deactivating", "inactive", "failed"];

export function stateOf(status) {
  if (!status) return "unknown";
  if (status.loadState === "not-found") return "not-found";
  return UNIT_STATES.includes(status.activeState) ? status.activeState : "unknown";
}

// ============================================================
// SECTION: State → presentation
// ============================================================

// Each maps a unit state to what the pill shows. Token names are keys of
// ctx.theme.colors; glyph names are keys of lib/glyphs.mjs — model.mjs touches neither, it
// only names them, which is what keeps this file free of QML.

const TONE_BY_STATE = {
  active: "success",
  activating: "warning",
  deactivating: "warning",
  failed: "error",
};

const GLYPH_BY_STATE = {
  active: "serverNetwork",
  activating: "restart",
  deactivating: "restart",
  failed: "alert",
};

const LABEL_BY_STATE = {
  active: "ACTIVE",
  activating: "STARTING",
  deactivating: "STOPPING",
  inactive: "INACTIVE",
  failed: "FAILED",
  "not-found": "NOT INSTALLED",
};

export function toneFor(state) {
  return TONE_BY_STATE[state] || "textDim";
}

export function glyphFor(state) {
  return GLYPH_BY_STATE[state] || "serverOff";
}

export function stateLabel(state) {
  return LABEL_BY_STATE[state] || "UNKNOWN";
}

// ============================================================
// SECTION: Actions
// ============================================================

// Start brings back a unit that is down; a missing unit cannot be started, so not-found is
// left out. Restart is offered only while the unit is up — restarting a stopped unit is
// just Start.
export function canStart(state) {
  return state === "inactive" || state === "failed";
}

export function canStop(state) {
  return state === "active" || state === "activating";
}

export function canRestart(state) {
  return state === "active";
}

// ============================================================
// SECTION: Formatting
// ============================================================

// Two units at most, the larger two that fit: "45s", "3m 5s", "2h 5m", "1d 2h".
export function fmtUptime(ms) {
  const total = Math.max(0, Math.floor(Number.isFinite(ms) ? ms / 1000 : 0));
  if (total < 60) return `${total}s`;
  const minutes = Math.floor(total / 60);
  if (minutes < 60) return `${minutes}m ${total % 60}s`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h ${minutes % 60}m`;
  const days = Math.floor(hours / 24);
  return `${days}d ${hours % 24}h`;
}

// "" when there is no reading (null, undefined, or the service's -1 sentinel).
export function fmtLatency(ms) {
  if (ms === null || ms === undefined) return "";
  const value = Number(ms);
  if (!Number.isFinite(value) || value < 0) return "";
  return `${Math.round(value)} ms`;
}

// The popup's health cell: probed only while the unit is active.
export function healthText(unitState, isHealthy, latencyMs) {
  if (unitState !== "active") return "NOT PROBED";
  return isHealthy ? fmtLatency(latencyMs) : "NOT ANSWERING";
}

export function clampIntervalSec(value, fallback = 5) {
  if (typeof value !== "number" || !Number.isFinite(value)) return fallback;
  return Math.max(MIN_INTERVAL_SEC, Math.floor(value));
}

// ============================================================
// SECTION: IPC payload
// ============================================================

// The `status` IPC verb returns ONE string. Callers (`velocity-plugin call`, QA scenarios)
// parse it as JSON, so every key is always present and the key order never changes.
export function statusJson(fields) {
  const source = fields || {};
  return JSON.stringify({
    unit: source.unit || DEFAULT_UNIT_NAME,
    state: source.state || "unknown",
    loadState: source.loadState || "",
    activeState: source.activeState || "",
    subState: source.subState || "",
    startedAt: source.startedAt || 0,
    uptimeMs: source.uptimeMs || 0,
    isHealthy: source.isHealthy === true,
    healthMs: typeof source.healthMs === "number" ? source.healthMs : -1,
    lastError: source.lastError || "",
  });
}
