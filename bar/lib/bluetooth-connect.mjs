// bluetooth-connect.mjs — pure retry & radio-settle predicates for BluetoothService.
// No Qt imports (Node-testable as ESM, mirroring bar/lib/network-control-model.mjs).
//
// Why this exists:
//   1. Linux kernels without `hci_write_page_timeout_sync` leave BR/EDR
//      PageTimeout at the controller's 5.12 s default even when BlueZ sets
//      `[BR] PageTimeout`. A single userspace retry on `br-connection-page-timeout`
//      doubles the effective paging window without looping on hard errors.
//   2. Realtek RTL8922AE combo radios fail `Connect` with page timeout when
//      paging races inquiry teardown, so `connect`/`pair` wait for discovery to
//      stop plus a short quiet window (at most once per queued verb).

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
