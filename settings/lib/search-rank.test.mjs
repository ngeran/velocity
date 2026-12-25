// search-rank.test.mjs — pins the palette ranking: the classes and their
// order, streaks, synonyms, multi-word queries and the numeral deep link.
import { strict as assert } from "node:assert"
import { SYNONYMS, normalize, numeralKey, cache, rank } from "./search-rank.mjs"
import { buildNavRegistry } from "./nav-registry.mjs"

let n = 0
const ok = (name, fn) => { fn(); n++; console.log("  ok " + name) }

const CONTROL = [
    { key: "network",   label: "NETWORK" },
    { key: "bluetooth", label: "BLUETOOTH" },
    { key: "audio",     label: "AUDIO" },
    { key: "display",   label: "DISPLAY" },
    { key: "plugins",   label: "PLUGINS" }
]

// The seeded catalog's shape (SettingsWindowShell._seedSearchCatalog):
// { key, title, tab, section, keywords, numeral, item }.
const seed = (key, title, tab, section, keywords, numeral) =>
    cache({ key, title, tab, section, keywords, numeral, item: null })
const CATALOG = [
    seed("tab:dashboard", "System Info", "dashboard", "", "system info hardware telemetry host uptime power", "00"),
    seed("telemetry:cluster", "Telemetry + LCD", "telemetry", "", "core engine telemetry lcd deepcool mystique aio tft cluster gpu cpu sensors instrument", "01"),
    seed("tab:themes", "Theme Switcher", "themes", "", "theme color palette", "02"),
    seed("tab:wallpapers", "Wallpapers", "wallpapers", "", "wallpaper library cycling", "03"),
    seed("tab:control", "Control", "control", "", "control console", "04"),
    seed("control:network", "NETWORK", "control", "network", "control section", "04.1"),
    seed("control:bluetooth", "BLUETOOTH", "control", "bluetooth", "control section", "04.2"),
    seed("control:audio", "AUDIO", "control", "audio", "control section", "04.3"),
    seed("control:display", "DISPLAY", "control", "display", "control section", "04.4"),
    seed("control:plugins", "PLUGINS", "control", "plugins", "control section", "04.5"),
    seed("logs-tab", "System Logs", "logs", "", "", "05"),
    seed("logs:events", "Kernel Events", "logs", "events", "kernel xid nvrm boot switch events oops timeline", ""),
    seed("tab:settings", "Settings", "settings", "", "preferences options", "06"),
    seed("settings:bar", "BAR", "settings", "bar", "settings section", "06.3"),
    seed("settings:keybinds", "KEYBINDS", "settings", "keybinds", "settings section", "06.5")
]
const titles = (entries, q) => rank(entries, q).map(e => e.title)

ok("normalize is the one spelling of a word", () => {
    assert.equal(normalize("  Telemetry + LCD "), "telemetry lcd")
    assert.equal(normalize("Sys-Info.v2"), "sys info v2")
    assert.equal(normalize(undefined), "")
    assert.equal(normalize(null), "")
})

ok("numeralKey pads the major and nothing else", () => {
    for (const q of ["04.3", "4.3", "4.03", " 4.3 "]) assert.equal(numeralKey(q), "04.3")
    assert.equal(numeralKey("06"), "06")
    assert.equal(numeralKey("6"), "06")
    assert.equal(numeralKey("04."), "04")           // a dot typed on the way to 04.3
    for (const q of ["4.3.1", "004.3", "abc", "", "04.3x"]) assert.equal(numeralKey(q), "")
})

ok("numeralKey agrees with the registry's sub-page numerals", () => {
    const control = buildNavRegistry({ controlSections: CONTROL }).find(t => t.key === "control")
    assert.equal(control.numeral, numeralKey("4"))
    assert.deepEqual(control.subs.map(s => s.numeral), ["04.1", "04.2", "04.3", "04.4", "04.5"])
    assert.equal(control.subs[2].numeral, numeralKey("4.3"))     // the registry's third row is AUDIO
    assert.equal(control.subs[2].key, "audio")
})

ok("a numeral resolves to that sub-page and nothing else", () => {
    assert.deepEqual(rank(CATALOG, "04.3"), [CATALOG[7]])          // CONTROL › AUDIO
    assert.deepEqual(rank(CATALOG, "4.3"), [CATALOG[7]])
    assert.deepEqual(rank(CATALOG, "06.3").map(e => e.title), ["BAR"])
    assert.deepEqual(rank(CATALOG, "06").map(e => e.title), ["Settings"])
    assert.deepEqual(rank(CATALOG, "07.9"), [])                    // no such place
})

ok("exact beats prefix beats a title substring", () => {
    const E = [
        { title: "BLUR PASSES" }, { title: "NIGHTBLUR" }, { title: "BLUR" },
        { title: "NEON BLUR" }, { title: "HYPR", keywords: "boxblur" }
    ]
    assert.deepEqual(titles(E, "blur"),
        ["BLUR", "BLUR PASSES", "NEON BLUR", "NIGHTBLUR", "HYPR"])
})

ok("a substring at a word start beats one inside a word", () => {
    const E = [{ title: "NIGHTBLUR" }, { title: "HYPR BLUR" }]
    assert.deepEqual(titles(E, "blur"), ["HYPR BLUR", "NIGHTBLUR"])
})

ok("a fuzzy match ranks by the streak that survived", () => {
    const E = [
        { title: "KEY BINDS" },         // "key" and "nds" survive: streak 3
        { title: "KEYBINDS" },          // "keyb" survives: streak 4
        { title: "DENOTES" }            // no two adjacent letters ever do
    ]
    assert.deepEqual(titles(E, "keybnds"), ["KEYBINDS", "KEY BINDS"])
    assert.deepEqual(titles(E, "key"), ["KEYBINDS", "KEY BINDS"])   // literal: prefix, shorter title
})

ok("scattered letters match nothing", () => {
    assert.deepEqual(titles([{ title: "K Y B N D S" }], "kybnds"), [])   // streak 1
    assert.deepEqual(titles([{ title: "K Y B N D S" }], "ky"), [])       // two letters never go fuzzy
    const T = [{ title: "Telemetry + LCD", keywords: "core engine deepcool mystique" }]
    assert.deepEqual(titles(T, "dnd"), [])          // a d, an n and a d — none adjacent
    assert.deepEqual(titles(T, "dpc"), [])                      // "pc" of deepcool is only two
    assert.deepEqual(titles(T, "epc"), ["Telemetry + LCD"])   // "epc" of deepcool survives
    assert.deepEqual(titles([{ title: "WINDOWS" }], "dnd"), [])   // its "nd" is only two
})

ok("three letters count only as the head of a word; further in it takes four", () => {
    const R = [{ title: "RELOAD" }]
    assert.deepEqual(titles(R, "relx"), ["RELOAD"])    // keeps its head "rel"
    assert.deepEqual(titles(R, "xload"), ["RELOAD"])   // four anywhere
    assert.deepEqual(titles(R, "xloa"), [])            // three, one letter into the word
    assert.deepEqual(titles(R, "xoa"), [])             // two
    const live = [
        seed("control:network", "NETWORK", "control", "network", "control section", "04.1"),
        seed("settings:notifications", "NOTIFICATIONS", "settings", "notifications",
             "notifications dnd do not disturb clear history bell archive settings section", "06.4")
    ]
    assert.deepEqual(titles(live, "wifi"), ["NETWORK"])        // not the "ifi" of "notifications"
    assert.deepEqual(titles([live[1]], "notifcations"), ["NOTIFICATIONS"])   // a typo keeps its head
})

ok("a synonym finds the page the UI word names", () => {
    assert.deepEqual(titles(CATALOG, "wifi"), ["NETWORK"])
    assert.deepEqual(titles(CATALOG, "hdr"), ["DISPLAY"])
    assert.deepEqual(titles(CATALOG, "wire"), ["NETWORK"])       // prefix of "wireless"
    assert.ok(!titles(CATALOG, "wi").includes("NETWORK"))        // two letters: literal hits only, no guess
    assert.deepEqual(titles(CATALOG, "sound"), ["AUDIO"])
    assert.deepEqual(titles(CATALOG, "dock"), ["BAR"])
})

ok("a literal match outranks the synonym of the same word", () => {
    const E = [CATALOG[5], { title: "WIFI", tab: "control", section: "network" }]
    assert.deepEqual(titles(E, "wifi"), ["WIFI", "NETWORK"])
})

ok("a literal hit beats every guess", () => {
    const cyc = titles(CATALOG, "cycling")
    assert.equal(cyc[0], "Wallpapers")                               // its keyword: 30 − 2
    assert.ok(!cyc.includes("Settings"))       // shares only the "ing": no head, no four, no match
    const E = [{ title: "SHORTCUTS", keywords: "keybnds" }, { title: "KEYBINDS" }]
    assert.deepEqual(titles(E, "keybnds"), ["SHORTCUTS", "KEYBINDS"])   // keyword 28, title guess 45
})

ok("every word of a query must match; the worst word sets the class", () => {
    const E = [
        { title: "HEIGHT", tab: "settings", section: "bar" },           // "bar" is a haystack word
        { title: "HEIGHT", tab: "settings", section: "telemetry" },     // no "bar" anywhere
        { title: "BAR HEIGHT", tab: "settings", section: "" }
    ]
    assert.deepEqual(titles(E, "bar height"), ["BAR HEIGHT", "HEIGHT"])
    assert.deepEqual(titles(E, "height telemetry"), ["HEIGHT"])
})

ok("ties break on the shorter title, then alphabetically", () => {
    assert.deepEqual(titles([{ title: "AUDITS" }, { title: "AUDIO" }], "au"), ["AUDIO", "AUDITS"])
    assert.deepEqual(titles([{ title: "BLUR SIZE" }, { title: "BLUR PASS" }], "blur"),   // same length
        ["BLUR PASS", "BLUR SIZE"])
})

ok("the old literal classes still come first", () => {
    const all = CATALOG.concat([{ title: "Theme Preview", tab: "themes", section: "" }])
    assert.deepEqual(titles(all, "theme").slice(0, 2), ["Theme Preview", "Theme Switcher"])
    assert.equal(titles(CATALOG, "Telemetry + LCD")[0], "Telemetry + LCD")
    assert.deepEqual(titles(CATALOG, "logs"), ["System Logs"])   // the old haystack: title + section + keywords (no tab)
})

ok("a blank query answers nothing", () => {
    assert.deepEqual(rank(CATALOG, ""), [])
    assert.deepEqual(rank(CATALOG, "   "), [])
    assert.deepEqual(rank(CATALOG, null), [])
    assert.deepEqual(rank([], "theme"), [])
    assert.deepEqual(rank(undefined, "theme"), [])
})

ok("rank returns the same entry objects and mutates nothing", () => {
    const snapshot = JSON.stringify(CATALOG)
    const hits = rank(CATALOG, "theme")
    assert.strictEqual(hits[0], CATALOG[2])
    assert.equal(JSON.stringify(CATALOG), snapshot)
    assert.equal(CATALOG.length, 15)
})

ok("an uncached entry ranks exactly like a cached one", () => {
    const bare = CATALOG.map(e => ({ title: e.title, tab: e.tab, section: e.section, keywords: e.keywords }))
    assert.ok(bare.every(e => e.hay === undefined))
    for (const q of ["theme", "wifi", "hdr", "cyclng", "keybnds", "system info", "logs"])
        assert.deepEqual(titles(bare, q), titles(CATALOG, q))
})

ok("cache stores the lowercase title and haystack once", () => {
    const e = cache({ title: "Telemetry + LCD", tab: "telemetry", section: "", keywords: "Core, engine" })
    assert.equal(e.hayTitle, "telemetry lcd")
    assert.equal(e.hay, "telemetry lcd core engine")
    assert.equal(cache({ title: "Solo" }).hay, "solo")             // no section, no keywords
    assert.equal(cache(undefined), undefined)
})

ok("a synonym group is keyed on a word a seed really holds", () => {
    assert.deepEqual(titles(CATALOG, "dark"), ["Theme Switcher"])
    assert.deepEqual(titles(CATALOG, "light"), ["Theme Switcher"])
    assert.deepEqual(titles(CATALOG, "themes"), ["Theme Switcher"])
    // Two letters: too short for a guess, long enough for an exact synonym.
    assert.deepEqual(titles(CATALOG, "bt"), ["BLUETOOTH"])
    assert.ok(!titles(CATALOG, "wi").includes("NETWORK"))
})

ok("the synonym table is keyed on lowercase words the UI writes", () => {
    for (const [ui, alts] of Object.entries(SYNONYMS)) {
        assert.match(ui, /^[a-z]+$/)
        assert.ok(alts.length > 0)
        for (const alt of alts) assert.match(alt, /^[a-z]+$/)
    }
})

console.log(`search-rank.test: ${n} passed`)
