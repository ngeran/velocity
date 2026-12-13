// bluetooth-connect.mjs — pure retry, radio-settle & auto-connect predicates
// for BluetoothService. No Qt imports (Node-testable as ESM, mirroring
// bar/lib/network-control-model.mjs).
//
// Why this exists:
//   1. Linux kernels without `hci_write_page_timeout_sync` leave BR/EDR
//      PageTimeout at the controller's 5.12 s default even when BlueZ sets
//      `[BR] PageTimeout`. A single userspace retry on `br-connection-page-timeout`
//      doubles the effective paging window without looping on hard errors.
//   2. Realtek RTL8922AE combo radios fail `Connect` with page timeout when
//      paging races inquiry teardown, so `connect`/`pair` wait for discovery to
//      stop plus a short quiet window (at most once per queued verb).
//   3. BlueZ never pages a bonded audio device on login, and the Eris 3.5BT
//      keeps its power-on link for under a second before idling out. Trusted
//      speakers/headsets therefore get claimed once at startup and re-claimed
//      on every link-up (profile-only Connect on an already-up ACL).
//   4. After a power cycle the Eris does not always page the host back (it can
//      sit in its pairing/search blink), so a link drop opens a bounded wake
//      window that pages it on a slow cadence until it answers.

// Retry ONLY BR/EDR page timeouts on `connect`, bounded by `maxRetries`.
export function shouldRetryConnect(verb, output, attempt, maxRetries) {
    if (verb !== "connect") return false
    const limit = typeof maxRetries === "number" && maxRetries >= 0 ? maxRetries : 1
    const tries = typeof attempt === "number" && attempt >= 0 ? attempt : 0
    if (tries >= limit) return false
    return /br-connection-page-timeout/i.test(String(output || ""))
}

// Remaining milliseconds in the post-scan radio quiet window. Returns 0 when
// no recent scan ended, the window elapsed, or the wall clock moved backwards.
export function radioQuietRemainingMs(nowMs, stoppedAtMs, quietMs) {
    const windowMs = typeof quietMs === "number" && quietMs > 0 ? quietMs : 350
    if (!(typeof nowMs === "number") || !(typeof stoppedAtMs === "number")) return 0
    if (stoppedAtMs <= 0) return 0
    const elapsed = nowMs - stoppedAtMs
    if (elapsed < 0 || elapsed >= windowMs) return 0
    return windowMs - elapsed
}

// Whether a queued bluetoothctl verb must wait for scan teardown / radio quiet
// before launching. `alreadySettled` guarantees at most one wait per queued
// item so an external scanner holding Discovering=true can never deadlock.
export function needsRadioSettle(verb, discovering, quietRemainingMs, alreadySettled) {
    if (alreadySettled) return false
    if (verb !== "connect" && verb !== "pair") return false
    return !!discovering || (typeof quietRemainingMs === "number" && quietRemainingMs > 0)
}

// BlueZ device icons for speakers/headsets ("audio-card", "audio-headset",
// "audio-headphones", "audio-speakers", legacy "headset"/"headphones"). Only
// this class is auto-claimed — mice, keyboards and phones reconnect on their
// own and paging them from the bar is pure radio noise.
export function isAudioIcon(icon) {
    return /^audio[-/]|^(headset|headphones|speakers?)$/i.test(String(icon || ""))
}

// Whether a trusted bonded audio device should receive an automatic Connect():
//   · at startup, for a speaker that is already reachable; and
//   · on every link-up, to open the audio profiles before the device idles out.
// `pending` suppresses a second claim while one is already queued/running.
// A claim inside `claimWindowMs` of the previous one is skipped so a flapping
// link cannot spawn a Connect() storm; a backwards clock re-allows the claim.
export function shouldClaimProfile(audio, paired, trusted, pending, lastClaimMs, nowMs, claimWindowMs) {
    if (!audio || !paired || !trusted || pending) return false
    const window = typeof claimWindowMs === "number" && claimWindowMs > 0 ? claimWindowMs : 15000
    if (!(typeof lastClaimMs === "number") || lastClaimMs <= 0) return true
    if (!(typeof nowMs === "number")) return true
    const elapsed = nowMs - lastClaimMs
    return elapsed < 0 || elapsed >= window
}

// Whether the bounded wake window (opened when a trusted audio device drops off
// a live link, or was absent at startup) is still open at `nowMs`. Junk or
// non-positive window ends keep it closed — the timer must never page forever.
export function wakeWindowOpen(nowMs, untilMs) {
    if (!(typeof nowMs === "number") || !(typeof untilMs === "number")) return false
    if (!(untilMs > 0)) return false
    return nowMs < untilMs
}
