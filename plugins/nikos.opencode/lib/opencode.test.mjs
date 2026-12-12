// opencode.test.mjs — unit tests for nikos.opencode pure helpers.
import { strict as assert } from "node:assert"
import {
    clampPct,
    normalizeStatus,
    formatTokens,
    formatCost,
    formatPercent,
    relativeTime,
    filterSkills,
    pillLabel,
    modelSharePct,
    dailyBars,
    windowLabel
} from "./opencode.mjs"

let n = 0
const ok = (name, fn) => { fn(); n++; console.log("  ok " + name) }

ok("normalizeStatus tolerates null and junk", () => {
    const s = normalizeStatus(null)
    assert.equal(s.busySessions, 0)
    assert.deepEqual(s.mcp, [])
    assert.deepEqual(s.skills, [])
    assert.deepEqual(s.usage.models, [])
    assert.equal(s.usage.tokens.total, 0)
})

ok("normalizeStatus keeps structured payload", () => {
    const s = normalizeStatus({
        ts: 1700000000,
        days: 7,
        busySessions: 1,
        summary: { mcpEnabled: 1, mcpTotal: 3, skillsActive: 25, skillPromptTokens: 1753 },
        usage: {
            sessions: 26,
            subagents: 95,
            steps: 5920,
            cacheHitPct: 95.4,
            tokens: { input: 1000, output: 500, reasoning: 200, cacheRead: 19000 }
        },
        mcp: [{ name: "context7", enabled: true, calls: 21 }],
        skills: [{ id: "nixos", source: "nix", autoInjected: true, tokens: 55, calls: 5 }]
    })
    assert.equal(s.busySessions, 1)
    assert.equal(s.usage.tokens.total, 1700)
    assert.equal(s.mcp[0].name, "context7")
    assert.equal(s.skills[0].id, "nixos")
})

ok("formatTokens scales K / M / B cleanly", () => {
    assert.equal(formatTokens(0), "0")
    assert.equal(formatTokens(950), "950")
    assert.equal(formatTokens(1753), "1.8K")
    assert.equal(formatTokens(26031703), "26.0M")
    assert.equal(formatTokens(1250000000), "1.3B")
})

ok("formatCost handles zero, sub-cent, and normal amounts", () => {
    assert.equal(formatCost(0), "$0.00")
    assert.equal(formatCost(0.002), "<$0.01")
    assert.equal(formatCost(3.456), "$3.46")
})

ok("relativeTime computes exact buckets", () => {
    const now = 1700000000
    assert.equal(relativeTime(0, now), "never")
    assert.equal(relativeTime(now - 20, now), "just now")
    assert.equal(relativeTime(now - 300, now), "5m ago")
    assert.equal(relativeTime(now - 7200, now), "2h ago")
    assert.equal(relativeTime(now - 3 * 86400, now), "3d ago")
    assert.equal(relativeTime(now - 65 * 86400, now), "2mo ago")
})

ok("filterSkills splits active, unused, and off/manual", () => {
    const list = [
        { id: "a", autoInjected: true, calls: 5, denied: false, manualOnly: false },
        { id: "b", autoInjected: true, calls: 0, denied: false, manualOnly: false },
        { id: "c", autoInjected: false, calls: 0, denied: false, manualOnly: true },
        { id: "d", autoInjected: false, calls: 2, denied: true, manualOnly: false }
    ]
    assert.deepEqual(filterSkills(list, "all").map(x => x.id), ["a", "b", "c", "d"])
    assert.deepEqual(filterSkills(list, "active").map(x => x.id), ["a", "b"])
    assert.deepEqual(filterSkills(list, "unused").map(x => x.id), ["b"])
    assert.deepEqual(filterSkills(list, "off").map(x => x.id), ["c", "d"])
})

ok("pillLabel reflects idle vs active sessions", () => {
    assert.equal(
        pillLabel({ busySessions: 0, summary: { skillsActive: 25, mcpEnabled: 1, skillPromptTokens: 1753 } }),
        "25 SK · 1 MCP · 1.8K"
    )
    assert.equal(
        pillLabel({ busySessions: 2, summary: { skillsActive: 25, mcpEnabled: 2, skillPromptTokens: 1753 } }),
        "ACTIVE · 2 MCP · 1.8K"
    )
})

ok("dailyBars normalizes percentages and weekday letters", () => {
    const bars = dailyBars([
        { date: "2026-12-06", steps: 100, tokens: 5000 }, // Sunday
        { date: "2026-12-07", steps: 50, tokens: 2000 },  // Monday
        { date: "2026-12-08", steps: 0, tokens: 0 }       // Tuesday
    ])
    assert.equal(bars[0].dayLabel, "S")
    assert.equal(bars[0].pct, 100)
    assert.equal(bars[1].dayLabel, "M")
    assert.equal(bars[1].pct, 50)
    assert.equal(bars[2].dayLabel, "T")
    assert.equal(bars[2].pct, 0)
})

ok("clampPct, formatPercent, modelSharePct, windowLabel", () => {
    assert.equal(clampPct(-5), 0)
    assert.equal(clampPct(142), 100)
    assert.equal(formatPercent(95.4), "95%")
    assert.equal(modelSharePct({ steps: 25 }, 100), 25)
    assert.equal(modelSharePct({ steps: 25 }, 0), 0)
    assert.equal(windowLabel(1), "TODAY")
    assert.equal(windowLabel(7), "7 DAYS")
    assert.equal(windowLabel(30), "30 DAYS")
    assert.equal(windowLabel(0), "ALL TIME")
})

console.log(`opencode.test.mjs: ${n} passed`)
