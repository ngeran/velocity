// artcraft.test.mjs — pure status/progress normalization + row state.
import { strict as assert } from "node:assert"
import {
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
} from "./artcraft.mjs"

let n = 0
const ok = (name, fn) => { fn(); n++; console.log("  ok " + name) }

ok("normalizeStatus tolerates junk", () => {
    const s = normalizeStatus(null)
    assert.deepEqual(s.apps, [])
    assert.deepEqual(s.outdated, [])
    assert.equal(s.count, 0)
    assert.equal(s.checked, 0)
})

ok("normalizeStatus keeps app rows and count", () => {
    const s = normalizeStatus({
        checked: 100,
        count: 1,
        errors: 2,
        error: "one repo failed",
        apps: [{ app: "photocraft", displayName: "PhotoCraft", installed: "1", latest: "2", state: "outdated" }],
        outdated: [{ app: "photocraft", installed: "1", latest: "2" }]
    })
    assert.equal(s.count, 1)
    assert.equal(s.errors, 2)
    assert.equal(s.apps[0].displayName, "PhotoCraft")
    assert.equal(s.outdated[0].app, "photocraft")
})

ok("normalizeProgress coerces phase/percent and ignores junk", () => {
    const p = normalizeProgress({
        running: true,
        active: "photocraft",
        overall: 142,
        apps: { photocraft: { phase: "download", percent: 41.7 }, bad: null }
    })
    assert.equal(p.running, true)
    assert.equal(p.overall, 100)
    assert.equal(p.apps.photocraft.phase, "download")
    assert.equal(p.apps.photocraft.percent, 42)
    assert.equal(p.apps.bad.phase, "pending")
})

ok("appProgress returns null for unknown app", () => {
    assert.equal(appProgress(normalizeProgress({}), "photocraft"), null)
    assert.equal(appProgress(normalizeProgress({ apps: { photocraft: { phase: "done" } } }), "photocraft").phase, "done")
})

ok("rowState prefers live progress over status", () => {
    const app = { app: "photocraft", state: "outdated" }
    assert.equal(rowState(app, {}), "update")
    assert.equal(rowState(app, { apps: { photocraft: { phase: "download" } } }), "download")
    assert.equal(rowState(app, { apps: { photocraft: { phase: "done" } } }), "done")
    assert.equal(rowState({ app: "x", state: "current" }, {}), "current")
    assert.equal(rowState({ app: "x", state: "waiting" }, {}), "waiting")
    assert.equal(rowState({ app: "x", state: "error" }, {}), "error")
    // A finished run does not override a newer "current" from status.json…
    assert.equal(rowState({ app: "rust-anything", state: "current" },
        { apps: { "rust-anything": { phase: "error" } } }), "current")
    // …but a live run always does.
    assert.equal(rowState({ app: "rust-anything", state: "current" },
        { running: true, apps: { "rust-anything": { phase: "error" } } }), "retry")
})

ok("a finished failure stops showing once the apps it named read current", () => {
    const failed = { error: "rebuild failed", apps: { "rust-anything": { phase: "error" } } }
    assert.equal(errorText({}, {}), "")
    assert.equal(errorText({ apps: [{ app: "rust-anything", state: "outdated" }] }, failed), "rebuild failed")
    assert.equal(errorText({ apps: [{ app: "rust-anything", state: "current" }] }, failed), "")
    // A live run reports through its row, not the banner.
    assert.equal(errorText({ apps: [{ app: "rust-anything", state: "outdated" }] },
        { ...failed, running: true }), "")
    // No status to judge against: stay loud.
    assert.equal(errorText({}, failed), "rebuild failed")
    // A run that named nothing (it never started) has nothing to retire it:
    // it stays until the next run replaces the file.
    assert.equal(errorText({ apps: [{ app: "rust-anything", state: "current" }] },
        { error: "upgrade did not start", apps: {} }), "upgrade did not start")
    // A named app status.json does not know is not evidence of a fix.
    assert.equal(errorText({ apps: [{ app: "other", state: "current" }] }, failed), "rebuild failed")
})

ok("phaseLabel covers every wire phase", () => {
    assert.equal(phaseLabel("download"), "DOWNLOADING")
    assert.equal(phaseLabel("switch"), "REBUILDING")
    assert.equal(phaseLabel("done"), "DONE")
    assert.equal(phaseLabel("nonsense"), "")
})

ok("versionLabel blanks render as an em dash", () => {
    assert.equal(versionLabel(""), "—")
    assert.equal(versionLabel("0.20.1"), "0.20.1")
    assert.equal(versionLabel(null), "—")
})

ok("relativeTime boundaries", () => {
    assert.equal(relativeTime(0, 1000), "never")
    assert.equal(relativeTime(1000, 1000), "just now")
    assert.equal(relativeTime(1000, 1000 + 60), "1m ago")
    assert.equal(relativeTime(1000, 1000 + 3600), "1h ago")
    assert.equal(relativeTime(1000, 1000 + 86400), "1d ago")
})

ok("percent helpers clamp", () => {
    assert.equal(clampPct(-5), 0)
    assert.equal(clampPct(105), 100)
    assert.equal(clampPct("42.6"), 43)
    assert.equal(formatPercent(42.6), "43%")
})

ok("normalizeApp keeps kind (appimage by default)", () => {
    assert.equal(normalizeApp({ app: "photocraft" }).kind, "appimage")
    assert.equal(normalizeApp({ app: "rust-anything", kind: "flake" }).kind, "flake")
    assert.equal(normalizeStatus({ apps: [{ app: "rust-anything", kind: "flake" }] }).apps[0].kind, "flake")
})

ok("a row is an update target only when it is marked updatable", () => {
    // Older status.json / a flake pin with no update path: still UPDATE BY HAND.
    const manualFlake = { app: "rust-anything", kind: "flake", state: "outdated" }
    assert.equal(rowState(manualFlake, {}), "manual")
    assert.equal(canUpgrade(manualFlake), false)
    // versions.json marks rust-anything updatable -> artcraft-upgrade rewrites its tag.
    const flake = { app: "rust-anything", kind: "flake", updatable: true, state: "outdated" }
    assert.equal(rowState(flake, {}), "update")
    assert.equal(canUpgrade(flake), true)
    assert.equal(rowState({ app: "rust-anything", kind: "flake", updatable: true, state: "current" }, {}), "current")
    assert.equal(rowState({ app: "rust-anything", kind: "flake", updatable: true, state: "error" }, {}), "error")
    assert.equal(rowState({ app: "photocraft", state: "outdated" }, {}), "update")
    assert.equal(canUpgrade({ app: "photocraft", state: "outdated" }), true)
    // The flag wins over the kind default in both directions.
    assert.equal(canUpgrade({ app: "photocraft", updatable: false }), false)
})

ok("sections group rows by kind in a fixed order, empty kinds left out", () => {
    const apps = [
        { app: "photocraft" },
        { app: "rust-anything", kind: "flake" },
        { app: "vectorcraft" }
    ];
    const s = sections(apps);
    assert.deepEqual(s.map(x => x.title), ["APPLICATIONS", "FLAKE-PINNED"]);
    assert.deepEqual(s.map(x => x.kind), ["appimage", "flake"]);
    assert.deepEqual(s[0].apps.map(x => x.app), ["photocraft", "vectorcraft"]);
    assert.deepEqual(s[1].apps.map(x => x.app), ["rust-anything"]);
    assert.deepEqual(sections([]), []);
    assert.deepEqual(sections(null), []);
    assert.deepEqual(sections([{ app: "rust-anything", kind: "flake" }]).map(x => x.title), ["FLAKE-PINNED"]);
    // A kind nobody has titled yet still gets its own section, after the known ones.
    const extra = sections([
        { app: "zeta", kind: "zeta" },
        { app: "alpha", kind: "alpha" },
        { app: "rust-anything", kind: "flake" }
    ]);
    assert.deepEqual(extra.map(x => x.title), ["FLAKE-PINNED", "ALPHA", "ZETA"]);
    // A kind spelled like an Object member is still just a kind.
    const odd = sections([{ app: "x", kind: "constructor" }, { app: "y", kind: "__proto__" }]);
    assert.deepEqual(odd.map(x => x.title), ["__PROTO__", "CONSTRUCTOR"]);
    // normalizeApp is idempotent: the panel feeds it rows it already normalized.
    const once = normalizeApp({ app: "rust-anything", kind: "flake", state: "outdated" });
    assert.deepEqual(normalizeApp(once), once);
})

console.log(`artcraft.test: ${n} passed`)
