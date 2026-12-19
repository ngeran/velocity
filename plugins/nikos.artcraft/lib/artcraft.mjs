// Pure ArtCraft status/progress helpers.
// No QML, no processes, no Date.now()/Math.random() (both are unreliable in
// the Quickshell JS engine). The service and panel only format data here, so
// node can exercise the edge cases in artcraft.test.mjs.

const EMPTY_STATUS = {
    checked: 0,
    count: 0,
    errors: 0,
    error: "",
    apps: [],
    outdated: []
};

const EMPTY_PROGRESS = {
    running: false,
    active: "",
    overall: 0,
    message: "",
    error: "",
    updated: 0,
    apps: {}
};

function obj(v) {
    return v && typeof v === "object" && !Array.isArray(v) ? v : {};
}

function arr(v) {
    return Array.isArray(v) ? v : [];
}

function str(v) {
    return v === null || v === undefined ? "" : String(v);
}

function num(v, fallback) {
    const n = Number(v);
    return Number.isFinite(n) ? n : fallback;
}

function clampPct(v) {
    return Math.max(0, Math.min(100, Math.round(num(v, 0))));
}

function normalizeApp(raw) {
    const a = obj(raw);
    // kind: "appimage" (default): built from versions.json, UPDATE downloads it.
    //       "flake": pinned as a flake input (rust-anything), UPDATE rewrites its tag.
    // updatable: whether artcraft-upgrade may act on the row. It comes from
    // versions.json through artcraft-check and the script reads the same flag;
    // a flake row without it (older status.json included) stays check-only.
    const kind = str(a.kind || "appimage");
    return {
        app: str(a.app),
        displayName: str(a.displayName || a.app),
        repo: str(a.repo),
        kind: kind,
        updatable: a.updatable === undefined ? kind !== "flake" : a.updatable === true,
        installed: str(a.installed),
        latest: str(a.latest),
        url: str(a.url),
        state: str(a.state || "unknown")
    };
}

function normalizeStatus(raw) {
    const s = obj(raw);
    const apps = arr(s.apps).map(normalizeApp);
    const outdated = arr(s.outdated).map(normalizeApp);
    return {
        checked: num(s.checked, 0),
        count: num(s.count, outdated.length),
        errors: num(s.errors, 0),
        error: str(s.error),
        apps: apps,
        outdated: outdated
    };
}

function normalizeProgress(raw) {
    const p = obj(raw);
    const apps = {};
    const source = obj(p.apps);
    for (const key of Object.keys(source)) {
        const a = obj(source[key]);
        apps[key] = {
            phase: str(a.phase || "pending"),
            percent: clampPct(a.percent),
            message: str(a.message)
        };
    }
    return {
        running: p.running === true,
        active: str(p.active),
        overall: clampPct(p.overall),
        message: str(p.message),
        error: str(p.error),
        updated: num(p.updated, 0),
        apps: apps
    };
}

function appProgress(progress, app) {
    const p = normalizeProgress(progress);
    return p.apps[str(app)] || null;
}

// Whether artcraft-upgrade can act on this row. The shell reads the same
// `updatable` flag, so the button and the script can never disagree.
function canUpgrade(app) {
    return normalizeApp(app).updatable;
}

// The panel lists the rows one section per kind, under a caption. The order is
// fixed so sections never swap places when status.json is rewritten; a kind
// with no row gets no section, and a kind without a title shows its own name.
const SECTION_ORDER = ["appimage", "flake"];
const SECTION_TITLES = { appimage: "APPLICATIONS", flake: "FLAKE-PINNED" };

function sections(apps) {
    // No prototype: a kind spelled like an Object member ("toString",
    // "__proto__") must still get a bucket of its own.
    const byKind = Object.create(null);
    arr(apps).map(normalizeApp).forEach(function(a) {
        if (!byKind[a.kind]) byKind[a.kind] = [];
        byKind[a.kind].push(a);
    });
    const known = SECTION_ORDER.filter(function(k) { return byKind[k]; });
    const extra = Object.keys(byKind)
        .filter(function(k) { return SECTION_ORDER.indexOf(k) === -1; })
        .sort();
    return known.concat(extra).map(function(k) {
        const titled = Object.prototype.hasOwnProperty.call(SECTION_TITLES, k);
        return { kind: k, title: titled ? SECTION_TITLES[k] : k.toUpperCase(), apps: byKind[k] };
    });
}

function rowState(app, progress) {
    const a = normalizeApp(app);
    const p = appProgress(progress, a.app);
    // A finished run's last phase is history once a newer check (or the manual
    // bump a failure asked for) reports the app current — otherwise a single
    // failed rebuild would keep the row red forever. While the run is live its
    // phase always wins.
    const live = normalizeProgress(progress).running === true;
    if (p && p.phase !== "pending" && (live || a.state !== "current")) {
        if (p.phase === "done") return "done";
        if (p.phase === "error") return "retry";
        return p.phase;
    }
    if (a.state === "outdated") return a.updatable ? "update" : "manual";
    if (a.state === "current") return "current";
    if (a.state === "waiting") return "waiting";
    if (a.state === "error") return "error";
    return "unknown";
}

// The failure worth showing right now: the last finished run's error while one
// of the apps it touched is still not current. Once every one of them reads
// current (the fix the error asked for landed and was re-checked), the error is
// history and must stop tinting the pill and the panel.
function errorText(status, progress) {
    const p = normalizeProgress(progress);
    if (p.error === "" || p.running) return "";
    const rows = normalizeStatus(status).apps;
    const names = Object.keys(p.apps);
    if (rows.length === 0 || names.length === 0) return p.error;
    const allCurrent = names.every(function(name) {
        const row = rows.filter(function(a) { return a.app === name; })[0];
        return row ? row.state === "current" : false;
    });
    return allCurrent ? "" : p.error;
}

function phaseLabel(phase) {
    switch (str(phase)) {
        case "download": return "DOWNLOADING";
        case "hash": return "HASHING";
        case "pin": return "PINNING";
        case "switch": return "REBUILDING";
        case "check": return "CHECKING";
        case "done": return "DONE";
        case "error": return "FAILED";
        case "pending": return "QUEUED";
        default: return "";
    }
}

function versionLabel(v) {
    const s = str(v);
    return s === "" ? "—" : s;
}

function relativeTime(epoch, now) {
    const then = num(epoch, 0);
    const current = num(now, 0);
    if (then <= 0) return "never";
    const seconds = Math.max(0, Math.floor(current - then));
    if (seconds < 45) return "just now";
    const minutes = Math.floor(seconds / 60);
    if (minutes < 60) return minutes + "m ago";
    const hours = Math.floor(minutes / 60);
    if (hours < 24) return hours + "h ago";
    return Math.floor(hours / 24) + "d ago";
}

function formatPercent(v) {
    return clampPct(v) + "%";
}

export {
    EMPTY_STATUS,
    EMPTY_PROGRESS,
    normalizeApp,
    normalizeStatus,
    normalizeProgress,
    appProgress,
    rowState,
    errorText,
    canUpgrade,
    sections,
    phaseLabel,
    versionLabel,
    relativeTime,
    formatPercent,
    clampPct
};
