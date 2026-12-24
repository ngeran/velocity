// model.test.mjs — node asserts for the pure llm-gateway plugin model (no framework, same
// contract as the vnc / wireguard / storage tests). Run via tools/run-unit-tests, or:
//   node plugins/nikos.llmgateway/lib/model.test.mjs
import assert from "node:assert";
import {
  UNIT,
  HEALTH_URL,
  DASHBOARD_URL,
  parseStatus,
  stateOf,
  toneFor,
  glyphFor,
  stateLabel,
  canStart,
  canStop,
  canRestart,
  fmtUptime,
  fmtLatency,
  healthText,
  clampIntervalSec,
  statusJson,
} from "./model.mjs";

let n = 0;
const ok = (name, fn) => {
  fn();
  n++;
  console.log("  ok " + name);
};

// ============================================================
// SECTION: Constants
// ============================================================

ok("constants name the unit and the two loopback endpoints", () => {
  assert.strictEqual(UNIT, "llm-gateway");
  assert.strictEqual(HEALTH_URL, "http://127.0.0.1:8090/healthz");
  assert.strictEqual(DASHBOARD_URL, "http://127.0.0.1:8090/dashboard");
});

// ============================================================
// SECTION: parseStatus — real `systemctl --user show` output
// ============================================================

const RUNNING = "LoadState=loaded\nActiveState=active\nSubState=running\nExecMainStartTimestamp=Thu 2026-12-24 12:44:13 EST\n";
const MISSING = "LoadState=not-found\nActiveState=inactive\nSubState=dead\nExecMainStartTimestamp=\n";
const EMPTY_STATUS = { loadState: "", activeState: "", subState: "", startedAt: 0 };

ok("parseStatus reads a running unit", () => {
  assert.deepStrictEqual(parseStatus(RUNNING), {
    loadState: "loaded",
    activeState: "active",
    subState: "running",
    startedAt: new Date(2026, 11, 24, 12, 44, 13).getTime(),
  });
});

ok("parseStatus reads a missing unit: not-found and no start time", () => {
  const status = parseStatus(MISSING);
  assert.strictEqual(status.loadState, "not-found");
  assert.strictEqual(status.activeState, "inactive");
  assert.strictEqual(status.subState, "dead");
  assert.strictEqual(status.startedAt, 0);
});

ok("parseStatus reads a timestamp without weekday or zone", () => {
  const status = parseStatus("ExecMainStartTimestamp=2027-01-05 00:00:01\n");
  assert.strictEqual(status.startedAt, new Date(2027, 0, 5, 0, 0, 1).getTime());
});

ok("parseStatus reads an unparsable start time as never started", () => {
  const status = parseStatus("ExecMainStartTimestamp=n/a\n");
  assert.strictEqual(status.startedAt, 0);
});

ok("parseStatus ignores unrelated properties, even with an = in the value", () => {
  const status = parseStatus("Id=llm-gateway.service\nActiveState=failed\nDescription=a=b\n\n");
  assert.strictEqual(status.activeState, "failed");
  assert.strictEqual(status.loadState, "");
  assert.strictEqual(status.startedAt, 0);
});

ok("parseStatus treats garbage, empty and missing output as empty fields", () => {
  assert.deepStrictEqual(parseStatus("Failed to connect to bus"), EMPTY_STATUS);
  assert.deepStrictEqual(parseStatus(""), EMPTY_STATUS);
  assert.deepStrictEqual(parseStatus(null), EMPTY_STATUS);
});

// ============================================================
// SECTION: stateOf
// ============================================================

const loaded = (activeState) => ({ loadState: "loaded", activeState });

ok("stateOf keeps the unit states systemd reports", () => {
  assert.strictEqual(stateOf(loaded("active")), "active");
  assert.strictEqual(stateOf(loaded("activating")), "activating");
  assert.strictEqual(stateOf(loaded("deactivating")), "deactivating");
  assert.strictEqual(stateOf(loaded("inactive")), "inactive");
  assert.strictEqual(stateOf(loaded("failed")), "failed");
});

ok("stateOf: a missing unit is not-found whatever ActiveState says", () => {
  assert.strictEqual(stateOf({ loadState: "not-found", activeState: "inactive" }), "not-found");
  assert.strictEqual(stateOf({ loadState: "not-found", activeState: "failed" }), "not-found");
});

ok("stateOf: unknown when nothing parsed or the state is not one we tell apart", () => {
  assert.strictEqual(stateOf(null), "unknown");
  assert.strictEqual(stateOf(EMPTY_STATUS), "unknown");
  assert.strictEqual(stateOf(loaded("reloading")), "unknown");
});

// ============================================================
// SECTION: State → presentation
// ============================================================

ok("toneFor: success while running, warning while changing, error when failed, dim at rest", () => {
  assert.strictEqual(toneFor("active"), "success");
  assert.strictEqual(toneFor("activating"), "warning");
  assert.strictEqual(toneFor("deactivating"), "warning");
  assert.strictEqual(toneFor("failed"), "error");
  assert.strictEqual(toneFor("inactive"), "textDim");
  assert.strictEqual(toneFor("not-found"), "textDim");
  assert.strictEqual(toneFor("unknown"), "textDim");
});

ok("glyphFor: server up, restart while changing, alert on failure, server off at rest", () => {
  assert.strictEqual(glyphFor("active"), "serverNetwork");
  assert.strictEqual(glyphFor("activating"), "restart");
  assert.strictEqual(glyphFor("deactivating"), "restart");
  assert.strictEqual(glyphFor("failed"), "alert");
  assert.strictEqual(glyphFor("inactive"), "serverOff");
  assert.strictEqual(glyphFor("not-found"), "serverOff");
  assert.strictEqual(glyphFor("unknown"), "serverOff");
});

ok("stateLabel names every state a person can see", () => {
  assert.strictEqual(stateLabel("active"), "ACTIVE");
  assert.strictEqual(stateLabel("activating"), "STARTING");
  assert.strictEqual(stateLabel("deactivating"), "STOPPING");
  assert.strictEqual(stateLabel("inactive"), "INACTIVE");
  assert.strictEqual(stateLabel("failed"), "FAILED");
  assert.strictEqual(stateLabel("not-found"), "NOT INSTALLED");
  assert.strictEqual(stateLabel("unknown"), "UNKNOWN");
});

// ============================================================
// SECTION: Actions
// ============================================================

const EVERY_STATE = ["active", "activating", "deactivating", "inactive", "failed", "not-found", "unknown"];

ok("Start is offered for a unit that is down, never for a missing one", () => {
  assert.deepStrictEqual(EVERY_STATE.map(canStart), [false, false, false, true, true, false, false]);
});

ok("Stop is offered while the unit is up or still starting", () => {
  assert.deepStrictEqual(EVERY_STATE.map(canStop), [true, true, false, false, false, false, false]);
});

ok("Restart is offered only while the unit is up", () => {
  assert.deepStrictEqual(EVERY_STATE.map(canRestart), [true, false, false, false, false, false, false]);
});

// ============================================================
// SECTION: Formatting
// ============================================================

ok("fmtUptime shows the two largest units that fit", () => {
  assert.strictEqual(fmtUptime(0), "0s");
  assert.strictEqual(fmtUptime(45000), "45s");
  assert.strictEqual(fmtUptime(59999), "59s");
  assert.strictEqual(fmtUptime(185000), "3m 5s");
  assert.strictEqual(fmtUptime(7500000), "2h 5m");
  assert.strictEqual(fmtUptime(93600000), "1d 2h");
});

ok("fmtUptime never shows a negative or broken duration", () => {
  assert.strictEqual(fmtUptime(-5000), "0s");
  assert.strictEqual(fmtUptime(NaN), "0s");
  assert.strictEqual(fmtUptime(undefined), "0s");
});

ok("fmtLatency rounds to whole milliseconds", () => {
  assert.strictEqual(fmtLatency(12.4), "12 ms");
  assert.strictEqual(fmtLatency(0), "0 ms");
  assert.strictEqual(fmtLatency(0.6), "1 ms");
});

ok("fmtLatency is empty when there is no reading", () => {
  assert.strictEqual(fmtLatency(-1), "");
  assert.strictEqual(fmtLatency(null), "");
  assert.strictEqual(fmtLatency(undefined), "");
  assert.strictEqual(fmtLatency(NaN), "");
});

ok("healthText: a number while answering, NOT ANSWERING while silent, NOT PROBED when down", () => {
  assert.strictEqual(healthText("active", true, 12.4), "12 ms");
  assert.strictEqual(healthText("active", false, -1), "NOT ANSWERING");
  assert.strictEqual(healthText("inactive", false, -1), "NOT PROBED");
  assert.strictEqual(healthText("activating", true, 3), "NOT PROBED");
});

ok("clampIntervalSec keeps the fallback when the setting is unusable", () => {
  assert.strictEqual(clampIntervalSec(undefined), 5);
  assert.strictEqual(clampIntervalSec(null), 5);
  assert.strictEqual(clampIntervalSec(NaN), 5);
  assert.strictEqual(clampIntervalSec("7"), 5);
  assert.strictEqual(clampIntervalSec(undefined, 9), 9);
});

ok("clampIntervalSec clamps to the floor and drops fractions", () => {
  assert.strictEqual(clampIntervalSec(1), 2);
  assert.strictEqual(clampIntervalSec(0), 2);
  assert.strictEqual(clampIntervalSec(-5), 2);
  assert.strictEqual(clampIntervalSec(3.9), 3);
  assert.strictEqual(clampIntervalSec(5), 5);
});

// ============================================================
// SECTION: IPC payload
// ============================================================

ok("statusJson round-trips through JSON with every key present", () => {
  const text = statusJson({
    state: "active",
    loadState: "loaded",
    activeState: "active",
    subState: "running",
    startedAt: 1000,
    uptimeMs: 500,
    isHealthy: true,
    healthMs: 12,
    lastError: "",
  });
  assert.deepStrictEqual(JSON.parse(text), {
    unit: "llm-gateway",
    state: "active",
    loadState: "loaded",
    activeState: "active",
    subState: "running",
    startedAt: 1000,
    uptimeMs: 500,
    isHealthy: true,
    healthMs: 12,
    lastError: "",
  });
});

ok("statusJson fills defaults for a bare poll", () => {
  assert.deepStrictEqual(JSON.parse(statusJson({})), {
    unit: "llm-gateway",
    state: "unknown",
    loadState: "",
    activeState: "",
    subState: "",
    startedAt: 0,
    uptimeMs: 0,
    isHealthy: false,
    healthMs: -1,
    lastError: "",
  });
});

ok("statusJson keeps a zero latency and an error text", () => {
  const parsed = JSON.parse(statusJson({ healthMs: 0, lastError: "boom" }));
  assert.strictEqual(parsed.healthMs, 0);
  assert.strictEqual(parsed.lastError, "boom");
});

ok("statusJson keeps a fixed key order for readers that compare strings", () => {
  assert.strictEqual(
    Object.keys(JSON.parse(statusJson({}))).join(","),
    "unit,state,loadState,activeState,subState,startedAt,uptimeMs,isHealthy,healthMs,lastError",
  );
});

console.log(`model.test.mjs: ${n} ok`);
