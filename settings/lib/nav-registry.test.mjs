// nav-registry.test.mjs — pins the tab contract the shell is built on:
// keys, order (index-significant), numerals, search facts, sub-pages.
import { strict as assert } from "node:assert"
import { SETTINGS_SECTIONS, buildNavRegistry, entryOf } from "./nav-registry.mjs"

let n = 0
const ok = (name, fn) => { fn(); n++; console.log("  ok " + name) }

const CONTROL = [
    { key: "network",   label: "NETWORK",   icon: "n" },
    { key: "bluetooth", label: "BLUETOOTH", icon: "b" },
    { key: "audio",     label: "AUDIO",     icon: "a" },
    { key: "display",   label: "DISPLAY",   icon: "d" },
    { key: "plugins",   label: "PLUGINS",   icon: "p" }
]
const reg = buildNavRegistry({ controlSections: CONTROL })

ok("keys and order are the contract", () => {
    assert.deepEqual(reg.map(t => t.key), [
        "dashboard", "telemetry", "themes", "wallpapers", "control", "logs", "settings"
    ])
})

ok("numerals derive from order", () => {
    assert.deepEqual(reg.map(t => t.numeral), ["00", "01", "02", "03", "04", "05", "06"])
})

ok("row labels and icons are the sidebar's", () => {
    assert.deepEqual(reg.map(t => t.label), [
        "SYS INFO", "TELEMETRY", "THEMES", "WALLPAPERS", "CONTROL", "LOGS", "SETTINGS"
    ])
    assert.deepEqual(reg.map(t => t.icon), [
        "\u229E", "\u25C8", "\u25D1", "\u2B1A", "\u22EE", "\u2261", "\u2699"
    ])
    for (const t of reg) assert.match(t.label, /^[A-Z0-9 ]+$/)   // ASCII caps
})

ok("each row's tail names the live state its page owns", () => {
    assert.deepEqual(reg.map(t => t.tail), [
        "live", "cpu", "theme", "wallpaper", "count", "", "count"
    ])
    // "count" rows are exactly the folders; a folder with no sub-pages
    // (controlSections not injected) still names the count and shows none.
    assert.deepEqual(reg.filter(t => t.tail === "count").map(t => t.key), ["control", "settings"])
    assert.equal(buildNavRegistry().find(t => t.key === "control").tail, "count")
    for (const t of reg) assert.equal(typeof t.tail, "string", t.key + " tail")
})

ok("heavy tabs unload, light tabs stay sticky", () => {
    assert.deepEqual(reg.filter(t => t.heavy).map(t => t.key),
        ["dashboard", "telemetry", "wallpapers", "logs"])
    assert.deepEqual(reg.filter(t => !t.heavy).map(t => t.key), ["themes", "control", "settings"])
})

ok("inset is the page margin inside the content area", () => {
    assert.deepEqual(reg.map(t => t.inset), [0, 0, 24, 0, 0, 24, 0])
})

ok("Header pair per tab", () => {
    assert.deepEqual(reg.map(t => t.crumb), [
        "SYSTEM", "TELEMETRY", "APPEARANCE", "APPEARANCE", "CONTROL", "JOURNAL", "SETTINGS"
    ])
    assert.deepEqual(reg.map(t => t.subtitle), [
        "SYSTEM DASHBOARD", "INSTRUMENT CLUSTER", "THEME ENGINE", "WALLPAPERS",
        "CONSOLE", "SYSTEM LOGS", "PREFERENCES"
    ])
})

ok("search facts: a title and a unique dedupe id per tab", () => {
    const keys = reg.map(t => t.searchKey)
    assert.equal(new Set(keys).size, reg.length)
    for (const t of reg) {
        assert.ok(t.title.length > 0, t.key + " title")
        assert.ok(t.searchKey.length > 0, t.key + " searchKey")
        assert.equal(typeof t.keywords, "string")
    }
    // The ids other files' comments and the seeded entries are named by.
    assert.equal(entryOf(reg, "telemetry").searchKey, "telemetry:cluster")
    assert.equal(entryOf(reg, "logs").searchKey, "logs-tab")
    assert.equal(entryOf(reg, "themes").title, "Theme Switcher")
})

ok("CONTROL sub-pages come from the injected sections", () => {
    assert.deepEqual(entryOf(reg, "control").subs, [
        { key: "network",   numeral: "04.1", label: "NETWORK",   icon: "n" },
        { key: "bluetooth", numeral: "04.2", label: "BLUETOOTH", icon: "b" },
        { key: "audio",     numeral: "04.3", label: "AUDIO",     icon: "a" },
        { key: "display",   numeral: "04.4", label: "DISPLAY",   icon: "d" },
        { key: "plugins",   numeral: "04.5", label: "PLUGINS",   icon: "p" }
    ])
})

ok("SETTINGS sub-pages are owned by the registry", () => {
    assert.deepEqual(SETTINGS_SECTIONS.map(s => s.key),
        ["appearance", "desktop", "bar", "notifications", "keybinds", "about"])
    assert.deepEqual(SETTINGS_SECTIONS.map(s => s.label),
        ["APPEARANCE", "DESKTOP", "BAR", "NOTIFICATIONS", "KEYBINDS", "ABOUT"])
    for (const s of SETTINGS_SECTIONS) {
        assert.ok(s.icon.length > 0, s.key + " icon")
        assert.ok(/^[A-Z]+$/.test(s.label), s.key + " label")
    }
    assert.deepEqual(entryOf(reg, "settings").subs.map(s => s.numeral),
        ["06.1", "06.2", "06.3", "06.4", "06.5", "06.6"])
    assert.deepEqual(entryOf(reg, "settings").subs.map(s => s.key), SETTINGS_SECTIONS.map(s => s.key))
})

ok("tabs without sub-pages get an empty list", () => {
    for (const key of ["dashboard", "telemetry", "themes", "wallpapers", "logs"]) {
        assert.deepEqual(entryOf(reg, key).subs, [])
    }
    assert.deepEqual(buildNavRegistry().find(t => t.key === "control").subs, [])
    assert.deepEqual(buildNavRegistry({}).find(t => t.key === "control").subs, [])
})

ok("entryOf answers the registry entry or null", () => {
    assert.equal(entryOf(reg, "logs"), reg[5])
    assert.equal(entryOf(reg, "nope"), null)
    assert.equal(entryOf(reg, ""), null)
    assert.equal(entryOf([], "dashboard"), null)
})

console.log(`nav-registry.test: ${n} passed`)
