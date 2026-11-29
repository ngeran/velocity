// =============================================================================
// netparse.mjs — nmcli terse-output parsing (pure, node-testable)
// =============================================================================
// Extracted from NetworkControlService._absorbEnrich so the escape handling is
// unit-tested instead of re-discovered. nmcli -t escapes ":" inside values as
// "\:" (SSIDs and BSSIDs both contain raw colons) — split("\\:") to a sentinel
// first, split fields on raw ":", then sentinel back to ":" per field.
//
// Behavior is EXACTLY the pre-extraction code; netparse.test.mjs encodes it.
// =============================================================================

function unescapeSentinel(field) {
    return field.split("\u0001").join(":")
}

// "SSID\:with\:colons:AA\:BB:...:chan:freq:signal" -> [unescaped fields]
export function splitTerseLine(line) {
    return String(line).split("\\:").join("\u0001").split(":").map(unescapeSentinel)
}

export function bandFromFreq(mhz) {
    if (mhz >= 5000) return "5 GHz"
    if (mhz > 0) return "2.4 GHz"
    return ""
}

// Full enrichment: nmcli -t -f SSID,BSSID,CHAN,FREQ,SIGNAL,SECURITY output ->
// { ssid: { bssid(lowercase), chan, freq, band } }. Hidden APs (empty SSID)
// and short lines are skipped, mirroring _absorbEnrich.
export function parseWifiEnrich(out) {
    let bySsid = {}
    let lines = String(out).split("\n")
    for (let i = 0; i < lines.length; i++) {
        let parts = splitTerseLine(lines[i])
        if (parts.length < 5) continue
        let ssid = parts[0]
        if (!ssid) continue
        let freq = parseInt(parts[3]) || 0
        bySsid[ssid] = {
            bssid: parts[1].toLowerCase(),
            chan: parts[2] || "--",
            freq: freq,
            band: bandFromFreq(freq)
        }
    }
    return bySsid
}

// =============================================================================
// /proc/net/route — the kernel's IPv4 main table (pure, node-testable)
// =============================================================================
// Columns (tab-separated): Iface Destination Gateway Flags RefCnt Use Metric
// Mask MTU Window IRTT. Destination, Gateway, Flags and Mask are hex; Metric
// is plain decimal (the kernel prints fib_priority with %u — `ip route`'s
// "metric 100" shows as 100, not 64). A default route has Destination
// 00000000; with several, the lowest Metric is the one traffic leaves
// through — the ordering NetworkManager itself installs (ethernet 100, wifi
// 600). Equal metrics keep the first row. A link with no default route (a
// never-default profile) simply has no such row.
// "" when the table holds no default route.
export function defaultRouteIface(procText) {
    var lines = String(procText).split("\n")
    var best = ""
    var bestMetric = -1
    for (var i = 0; i < lines.length; i++) {
        var f = lines[i].trim().split(/\s+/)
        if (f.length < 8 || f[1] !== "00000000") continue
        var metric = parseInt(f[6], 10)
        if (isNaN(metric)) continue
        if (best === "" || metric < bestMetric) {
            best = f[0]
            bestMetric = metric
        }
    }
    return best
}
