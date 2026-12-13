// bluetooth-connect.test.mjs — pins retry & radio-settle rules for BluetoothService.
import { strict as assert } from "node:assert"
import {
    shouldRetryConnect,
    radioQuietRemainingMs,
    needsRadioSettle,
    isAudioIcon,
    shouldClaimProfile,
    wakeWindowOpen,
} from "./bluetooth-connect.mjs"

let n = 0
const ok = (name, fn) => { fn(); n++; console.log("  ok " + name) }

const PAGE_TIMEOUT_OUT =
    "Attempting to connect to 49:59:EB:20:24:65\n" +
    "Failed to connect: org.bluez.Error.Failed br-connection-page-timeout"

ok("retries once on connect br-connection-page-timeout (attempt 0 < 1)", () => {
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, 0, 1), true)
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, 0), true)
})

ok("stops retrying once maxRetries is reached", () => {
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, 1, 1), false)
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, 2, 1), false)
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, 0, 0), false)
})

ok("never retries non-page-timeout errors or non-connect verbs", () => {
    assert.equal(shouldRetryConnect("connect", "Failed to connect: org.bluez.Error.Failed br-connection-profile-unavailable", 0, 1), false)
    assert.equal(shouldRetryConnect("connect", "Failed to connect: org.bluez.Error.NotReady", 0, 1), false)
    assert.equal(shouldRetryConnect("connect", "", 0, 1), false)
    assert.equal(shouldRetryConnect("connect", null, 0, 1), false)
    assert.equal(shouldRetryConnect("pair", PAGE_TIMEOUT_OUT, 0, 1), false)
    assert.equal(shouldRetryConnect("disconnect", PAGE_TIMEOUT_OUT, 0, 1), false)
    assert.equal(shouldRetryConnect("remove", PAGE_TIMEOUT_OUT, 0, 1), false)
})

ok("radioQuietRemainingMs returns remaining window only within [0, quietMs)", () => {
    assert.equal(radioQuietRemainingMs(1000, 0, 350), 0)
    assert.equal(radioQuietRemainingMs(1000, 1000, 350), 350)
    assert.equal(radioQuietRemainingMs(1100, 1000, 350), 250)
    assert.equal(radioQuietRemainingMs(1350, 1000, 350), 0)
    assert.equal(radioQuietRemainingMs(5000, 1000, 350), 0)
})

ok("radioQuietRemainingMs handles clock jump backwards and junk inputs", () => {
    assert.equal(radioQuietRemainingMs(900, 1000, 350), 0)
    assert.equal(radioQuietRemainingMs(null, 1000, 350), 0)
    assert.equal(radioQuietRemainingMs(1000, undefined, 350), 0)
})

ok("needsRadioSettle gates connect/pair while discovering or in quiet window", () => {
    assert.equal(needsRadioSettle("connect", true, 0, false), true)
    assert.equal(needsRadioSettle("connect", false, 120, false), true)
    assert.equal(needsRadioSettle("pair", true, 0, false), true)
    assert.equal(needsRadioSettle("pair", false, 350, false), true)
    assert.equal(needsRadioSettle("connect", false, 0, false), false)
    assert.equal(needsRadioSettle("pair", false, 0, false), false)
})

ok("needsRadioSettle never blocks non-paging verbs or already-settled items", () => {
    assert.equal(needsRadioSettle("trust", true, 350, false), false)
    assert.equal(needsRadioSettle("disconnect", true, 350, false), false)
    assert.equal(needsRadioSettle("remove", true, 350, false), false)
    // Ceiling guarantee: external Discovering=true cannot re-trigger settle forever.
    assert.equal(needsRadioSettle("connect", true, 350, true), false)
    assert.equal(needsRadioSettle("pair", true, 350, true), false)
})

ok("shouldRetryConnect falls back safely on bad maxRetries or negative attempt", () => {
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, -1, 1), true)
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, 0, "bogus"), true)
    assert.equal(shouldRetryConnect("connect", PAGE_TIMEOUT_OUT, 1, "bogus"), false)
})

ok("radioQuietRemainingMs falls back to 350ms on non-positive quietMs", () => {
    assert.equal(radioQuietRemainingMs(1100, 1000, 0), 250)
    assert.equal(radioQuietRemainingMs(1100, 1000, -5), 250)
})

ok("isAudioIcon matches speaker/headset icons only", () => {
    assert.equal(isAudioIcon("audio-headset"), true)
    assert.equal(isAudioIcon("audio-card"), true)
    assert.equal(isAudioIcon("audio-speakers"), true)
    assert.equal(isAudioIcon("audio/headphones"), true)
    assert.equal(isAudioIcon("headset"), true)
    assert.equal(isAudioIcon("headphones"), true)
    assert.equal(isAudioIcon("speaker"), true)
    assert.equal(isAudioIcon("input-mouse"), false)
    assert.equal(isAudioIcon("input-keyboard"), false)
    assert.equal(isAudioIcon("phone"), false)
    assert.equal(isAudioIcon(""), false)
    assert.equal(isAudioIcon(null), false)
})

ok("shouldClaimProfile requires audio + paired + trusted and no pending claim", () => {
    assert.equal(shouldClaimProfile(true, true, true, false, 0, 1000, 15000), true)
    assert.equal(shouldClaimProfile(false, true, true, false, 0, 1000, 15000), false)
    assert.equal(shouldClaimProfile(true, false, true, false, 0, 1000, 15000), false)
    assert.equal(shouldClaimProfile(true, true, false, false, 0, 1000, 15000), false)
    assert.equal(shouldClaimProfile(true, true, true, true, 0, 1000, 15000), false)
})

ok("shouldClaimProfile rate-limits claims to the window", () => {
    assert.equal(shouldClaimProfile(true, true, true, false, 1000, 5000, 15000), false)
    assert.equal(shouldClaimProfile(true, true, true, false, 1000, 16000, 15000), true)
    // Clock jump backwards re-allows the claim instead of wedging it.
    assert.equal(shouldClaimProfile(true, true, true, false, 5000, 1000, 15000), true)
    // Default window when the argument is junk; no prior claim always allows.
    assert.equal(shouldClaimProfile(true, true, true, false, 1000, 2000, 0), false)
    assert.equal(shouldClaimProfile(true, true, true, false, 1000, 17000, "bogus"), true)
    assert.equal(shouldClaimProfile(true, true, true, false, undefined, 1000, 15000), true)
})

ok("wakeWindowOpen stays open strictly before the deadline", () => {
    assert.equal(wakeWindowOpen(1000, 2000), true)
    assert.equal(wakeWindowOpen(1999, 2000), true)
    assert.equal(wakeWindowOpen(2000, 2000), false)
    assert.equal(wakeWindowOpen(2001, 2000), false)
})

ok("wakeWindowOpen fails closed on junk or absent deadlines", () => {
    assert.equal(wakeWindowOpen(1000, 0), false)
    assert.equal(wakeWindowOpen(1000, -5), false)
    assert.equal(wakeWindowOpen(1000, null), false)
    assert.equal(wakeWindowOpen(1000, undefined), false)
    assert.equal(wakeWindowOpen(null, 2000), false)
})

console.log(`bluetooth-connect.test.mjs: ${n} passed`)
