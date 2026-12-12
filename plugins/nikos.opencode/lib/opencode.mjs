// =============================================================================
// opencode.mjs — pure normalization, formatting & filtering for nikos.opencode
// =============================================================================
// Zero I/O, zero Date.now() — callers pass `nowSec` so unit tests are
// deterministic and auto-discovered by `tools/run-unit-tests`.
// =============================================================================

function num(v, fallback) {
    const n = Number(v)
    return isFinite(n) ? n : (fallback || 0)
}

function intNum(v, fallback) {
    return Math.max(0, Math.round(num(v, fallback)))
}

export function clampPct(v) {
    const n = num(v, 0)
    if (n <= 0) return 0
    if (n >= 100) return 100
    return Math.round(n)
}

export function normalizeModel(raw) {
    const r = raw && typeof raw === "object" ? raw : {}
    const input = intNum(r.input, 0)
    const output = intNum(r.output, 0)
    const reasoning = intNum(r.reasoning, 0)
    const cacheRead = intNum(r.cacheRead, 0)
    const cacheWrite = intNum(r.cacheWrite, 0)
    return {
        provider: String(r.provider || "unknown"),
        id: String(r.id || "unknown"),
        steps: intNum(r.steps, 0),
        input: input,
        output: output,
        reasoning: reasoning,
        cacheRead: cacheRead,
        cacheWrite: cacheWrite,
        total: input + output + reasoning,
        cost: Math.max(0, num(r.cost, 0))
    }
}

export function normalizeMcp(raw) {
    const r = raw && typeof raw === "object" ? raw : {}
    return {
        name: String(r.name || ""),
        enabled: r.enabled === true,
        baselineEnabled: r.baselineEnabled === null || r.baselineEnabled === undefined
            ? null : Boolean(r.baselineEnabled),
        overridden: r.overridden === true,
        type: String(r.type || "local"),
        command: String(r.command || ""),
        calls: intNum(r.calls, 0),
        lastUsed: intNum(r.lastUsed, 0)
    }
}

export function normalizeSkill(raw) {
    const r = raw && typeof raw === "object" ? raw : {}
    return {
        id: String(r.id || ""),
        name: String(r.name || r.id || ""),
        description: String(r.description || ""),
        source: String(r.source || "local"),
        enabled: r.enabled !== false,
        denied: r.denied === true,
        manualOnly: r.manualOnly === true,
        autoInjected: r.autoInjected === true,
        chars: intNum(r.chars, 0),
        tokens: intNum(r.tokens, 0),
        calls: intNum(r.calls, 0),
        lastUsed: intNum(r.lastUsed, 0)
    }
}

export function normalizeStatus(raw) {
    const r = raw && typeof raw === "object" ? raw : {}
    const sum = r.summary && typeof r.summary === "object" ? r.summary : {}
    const u = r.usage && typeof r.usage === "object" ? r.usage : {}
    const t = u.tokens && typeof u.tokens === "object" ? u.tokens : {}

    const mcp = Array.isArray(r.mcp)
        ? r.mcp.map(normalizeMcp).filter(function(m) { return m.name !== "" })
        : []
    const skills = Array.isArray(r.skills)
        ? r.skills.map(normalizeSkill).filter(function(s) { return s.id !== "" })
        : []
    const models = Array.isArray(u.models)
        ? u.models.map(normalizeModel)
        : []
    const daily = Array.isArray(u.daily)
        ? u.daily.map(function(d) {
            const x = d && typeof d === "object" ? d : {}
            return {
                date: String(x.date || ""),
                steps: intNum(x.steps, 0),
                tokens: intNum(x.tokens, 0)
            }
        })
        : []

    const input = intNum(t.input, 0)
    const output = intNum(t.output, 0)
    const reasoning = intNum(t.reasoning, 0)
    const cacheRead = intNum(t.cacheRead, 0)
    const cacheWrite = intNum(t.cacheWrite, 0)

    return {
        ok: r.ok !== false,
        ts: intNum(r.ts, 0),
        days: num(r.days, 7),
        busySessions: intNum(r.busySessions, 0),
        summary: {
            mcpEnabled: intNum(sum.mcpEnabled, 0),
            mcpTotal: intNum(sum.mcpTotal, mcp.length),
            skillsActive: intNum(sum.skillsActive, 0),
            skillsManual: intNum(sum.skillsManual, 0),
            skillsDenied: intNum(sum.skillsDenied, 0),
            skillsTotal: intNum(sum.skillsTotal, skills.length),
            skillPromptChars: intNum(sum.skillPromptChars, 0),
            skillPromptTokens: intNum(sum.skillPromptTokens, 0)
        },
        usage: {
            sessions: intNum(u.sessions, 0),
            subagents: intNum(u.subagents, 0),
            prompts: intNum(u.prompts, 0),
            steps: intNum(u.steps, 0),
            activeDays: intNum(u.activeDays, 0),
            tokens: {
                input: input,
                output: output,
                reasoning: reasoning,
                cacheRead: cacheRead,
                cacheWrite: cacheWrite,
                total: intNum(t.total, input + output + reasoning)
            },
            cacheHitPct: Math.max(0, Math.min(100, num(u.cacheHitPct, 0))),
            cost: Math.max(0, num(u.cost, 0)),
            models: models,
            daily: daily
        },
        mcp: mcp,
        skills: skills
    }
}

export function formatTokens(n) {
    const v = Math.max(0, num(n, 0))
    if (v >= 1e9) return (v / 1e9).toFixed(1) + "B"
    if (v >= 1e6) return (v / 1e6).toFixed(1) + "M"
    if (v >= 1e3) return (v / 1e3).toFixed(1) + "K"
    return String(Math.round(v))
}

export function formatCost(cost) {
    const c = num(cost, 0)
    if (c <= 0) return "$0.00"
    if (c < 0.01) return "<$0.01"
    return "$" + c.toFixed(2)
}

export function formatPercent(pct) {
    return clampPct(pct) + "%"
}

export function relativeTime(epochSec, nowSec) {
    const ts = num(epochSec, 0)
    const now = num(nowSec, 0)
    if (ts <= 0 || now <= 0) return "never"
    const diff = Math.max(0, Math.floor(now - ts))
    if (diff < 60) return "just now"
    if (diff < 3600) return Math.floor(diff / 60) + "m ago"
    if (diff < 86400) return Math.floor(diff / 3600) + "h ago"
    const days = Math.floor(diff / 86400)
    if (days < 30) return days + "d ago"
    return Math.floor(days / 30) + "mo ago"
}

export function filterSkills(skills, mode) {
    const list = Array.isArray(skills) ? skills : []
    if (mode === "active") return list.filter(function(s) { return s.autoInjected })
    if (mode === "unused") return list.filter(function(s) { return s.autoInjected && s.calls === 0 })
    if (mode === "off") return list.filter(function(s) { return s.denied || s.manualOnly })
    return list
}

export function pillLabel(status) {
    const s = normalizeStatus(status)
    const tok = formatTokens(s.summary.skillPromptTokens)
    if (s.busySessions > 0) {
        return "ACTIVE · " + s.summary.mcpEnabled + " MCP · " + tok
    }
    return s.summary.skillsActive + " SK · " + s.summary.mcpEnabled + " MCP · " + tok
}

export function modelSharePct(model, totalSteps) {
    const denom = Math.max(0, num(totalSteps, 0))
    if (denom <= 0) return 0
    return clampPct((num(model && model.steps, 0) / denom) * 100)
}

export function dailyBars(daily) {
    const list = Array.isArray(daily) ? daily : []
    let maxSteps = 0
    for (let i = 0; i < list.length; i++) {
        if (list[i].steps > maxSteps) maxSteps = list[i].steps
    }
    const labels = ["S", "M", "T", "W", "T", "F", "S"]
    return list.map(function(d) {
        let dayLabel = "?"
        if (typeof d.date === "string" && /^\d{4}-\d{2}-\d{2}$/.test(d.date)) {
            const parts = d.date.split("-")
            const dt = new Date(Date.UTC(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])))
            dayLabel = labels[dt.getUTCDay()]
        }
        return {
            date: d.date,
            dayLabel: dayLabel,
            shortDate: typeof d.date === "string" && d.date.length >= 10 ? d.date.slice(5) : "",
            steps: d.steps,
            tokens: d.tokens,
            pct: maxSteps > 0 ? clampPct((d.steps / maxSteps) * 100) : 0
        }
    })
}

export function windowLabel(days) {
    if (days === 1) return "TODAY"
    if (days === 7) return "7 DAYS"
    if (days === 30) return "30 DAYS"
    return "ALL TIME"
}
