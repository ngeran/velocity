// =============================================================================
// nikos.llmgateway — data bridge (plugin-internal singleton, registered in qmldir)
// =============================================================================
// Owns every probe and keeps the unit picture the pill and the popup read:
//   * ONE one-shot `systemctl --user show` per poll — an argv literal, no shell —
//     reaped by a watchdog if it hangs
//   * ONE `GET /healthz` at the configured address per poll, only while the unit is active
//   * Start / Stop / Restart as one-shot systemctl actions, each followed by a
//     fresh poll
//   * cadence: refreshIntervalSec at rest, 1 s while the popup is open
//   * polls only while a ServiceRoot is attached — this singleton outlives the
//     plugin, its probes must not
//
// The admin token never enters this process: the dashboard page asks for it in the
// browser. Pure parsing and formatting live in lib/model.mjs. This singleton never
// sees ctx — ServiceRoot pushes the plugin settings in. Views read its state, flip
// `pollFast` with the popup and fire the actions; they never touch a probe.
// =============================================================================
pragma Singleton
import QtQuick
import Quickshell.Io
import "lib/model.mjs" as Model

Item {
    id: root

    // ── settings (pushed by ServiceRoot) ─────────────────────────────────────
    property int refreshIntervalSec: 5
    // Where the gateway listens and which unit it runs as: plugin settings, normalized
    // in configure() — a typo in Settings falls back to the model's default, never to a
    // broken probe or a systemctl call with garbage in it.
    property string baseUrl: Model.DEFAULT_BASE_URL
    property string unitName: Model.DEFAULT_UNIT_NAME
    // True while the popup is open: polls once a second so uptime and latency stay live.
    property bool pollFast: false

    // ── unit picture (read by the views) ─────────────────────────────────────
    // Named unitState because Item already owns `state`.
    property string unitState: "unknown"
    // Raw systemd fields: the popup's detail line and the `status` IPC reply carry them.
    property string loadState: ""
    property string activeState: ""
    property string subState: ""
    // When the unit's main process started (epoch ms); 0 when it never did.
    property real startedAt: 0
    // Refreshed at every landed poll — it has no ticker of its own.
    property real uptimeMs: 0

    // ── health (probed only while the unit is active) ────────────────────────
    property bool isHealthy: false
    // Round-trip of the last answered probe in ms; -1 = no reading.
    property int healthMs: -1

    // ── actions ──────────────────────────────────────────────────────────────
    // stderr of the last failed action; cleared as soon as one succeeds.
    property string lastError: ""
    readonly property bool isBusy: actionProc.running

    // ── private ──────────────────────────────────────────────────────────────
    property string _statusBuf: ""
    property string _statusErrBuf: ""
    property string _actionErrBuf: ""
    property string _actionVerb: ""
    // Bumped whenever a health reading is dropped, so a late callback recognises itself.
    property int _healthGen: 0
    property var _healthXhr: null
    property bool _healthInFlight: false

    // ── ownership ────────────────────────────────────────────────────────────
    // ServiceRoots currently attached. The engine keeps this singleton for the
    // life of the bar, so a disabled plugin — or a remount — destroys its root
    // and leaves this object running. Counted rather than flagged: a remount
    // may build the new root before it tears the old one down, and a flag would
    // end up detached with a root still attached.
    property int _owners: 0
    readonly property bool isOwned: root._owners > 0

    // ServiceRoot calls these from its completion and destruction.
    function attachOwner() {
        root._owners = root._owners + 1
        if (root._owners === 1) root.refresh()
    }

    function detachOwner() {
        root._owners = Math.max(0, root._owners - 1)
        if (root.isOwned) return
        // Nobody is listening: drop the reading in flight and stop paying for probes.
        root._resetHealth()
        statusWatch.stop()
        statusProc.running = false
    }

    // ── cadence ──────────────────────────────────────────────────────────────
    // Ticks only while owned; an owner's first poll is attachOwner's, not a timer's.
    Timer {
        id: pollTimer
        interval: root.pollFast ? 1000 : root.refreshIntervalSec * 1000
        running: root.isOwned
        repeat: true
        onTriggered: root.refresh()
    }

    // ── settings ─────────────────────────────────────────────────────────────
    // Called by ServiceRoot with the plugin settings; ignores whatever it does not own.
    function configure(values) {
        var v = values || {}
        if (v.refreshIntervalSec !== undefined)
            root.refreshIntervalSec = Model.clampIntervalSec(v.refreshIntervalSec)
        if (v.unitName !== undefined)
            root.unitName = Model.normalizeUnitName(v.unitName)
        if (v.baseUrl !== undefined)
            root.baseUrl = Model.normalizeBaseUrl(v.baseUrl)
    }

    // ── unit poll ────────────────────────────────────────────────────────────
    function refresh() {
        root._probeUnit()
    }

    function _probeUnit() {
        if (!root.isOwned || statusProc.running) return
        root._statusBuf = ""
        root._statusErrBuf = ""
        statusProc.command = ["systemctl", "--user", "show", root.unitName, "-p", "LoadState", "-p", "ActiveState", "-p", "SubState", "-p", "ExecMainStartTimestamp"]
        statusProc.running = true
    }

    Process {
        id: statusProc   // unbounded-ok: one-shot local probe, killed by a 10s watchdog
        stdout: SplitParser { onRead: data => { root._statusBuf += data + "\n" } }
        stderr: SplitParser { onRead: data => { root._statusErrBuf += data + "\n" } }
        onExited: function(code) {
            var status = Model.parseStatus(root._statusBuf)
            root.loadState = status.loadState
            root.activeState = status.activeState
            root.subState = status.subState
            root.startedAt = status.startedAt
            root.uptimeMs = status.startedAt > 0 ? Date.now() - status.startedAt : 0
            root.unitState = Model.stateOf(status)
            if (code !== 0)
                console.log("[nikos.llmgateway] status probe exited " + code + ": " + root._statusErrBuf.trim())
            if (root.unitState === "active") root._probeHealth()
            else root._resetHealth()
        }
        onRunningChanged: {
            if (statusProc.running) { statusWatch.restart(); return }
            statusWatch.stop()
        }
    }

    Timer {
        id: statusWatch
        interval: 10000
        onTriggered: {
            if (!statusProc.running) return
            statusProc.running = false
            console.log("[nikos.llmgateway] status probe timeout")
        }
    }

    // ── health ───────────────────────────────────────────────────────────────
    // One request at a time: a poll that lands while one is in flight waits for the
    // next tick, and the reaper marks the gateway silent if it never answers.
    function _probeHealth() {
        if (root._healthInFlight) return
        root._healthGen = root._healthGen + 1
        var generation = root._healthGen
        var xhr = new XMLHttpRequest()
        var sentAt = 0
        root._healthXhr = xhr
        root._healthInFlight = true
        healthReaper.restart()
        xhr.onreadystatechange = function() {
            // A dropped reading answers late: ignore it.
            if (generation !== root._healthGen) return
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            root._healthInFlight = false
            healthReaper.stop()
            root._healthXhr = null
            if (xhr.status === 200) {
                root.isHealthy = true
                root.healthMs = Date.now() - sentAt
            } else {
                root.isHealthy = false
                root.healthMs = -1
            }
        }
        xhr.open("GET", Model.healthUrl(root.baseUrl))
        sentAt = Date.now()
        xhr.send()
    }

    Timer {
        id: healthReaper
        interval: 4000
        onTriggered: {
            console.log("[nikos.llmgateway] health probe timed out")
            root._resetHealth()
        }
    }

    // Drops the current reading and any request still in flight.
    function _resetHealth() {
        root._healthGen = root._healthGen + 1
        var stale = root._healthXhr
        root._healthXhr = null
        root._healthInFlight = false
        healthReaper.stop()
        root.isHealthy = false
        root.healthMs = -1
        if (stale) stale.abort()
    }

    // ── actions ──────────────────────────────────────────────────────────────
    function start() { root._runAction("start") }
    function stop() { root._runAction("stop") }
    function restart() { root._runAction("restart") }

    // One action at a time: a second call while one runs is dropped.
    function _runAction(verb) {
        if (actionProc.running) return
        root._actionVerb = verb
        root._actionErrBuf = ""
        actionProc.command = ["systemctl", "--user", verb, root.unitName]
        actionProc.running = true
    }

    Process {
        id: actionProc   // unbounded-ok: one-shot systemctl action, killed by a 30s watchdog
        stderr: SplitParser { onRead: data => { root._actionErrBuf += data + "\n" } }
        onExited: function(code) {
            if (code === 0) {
                root.lastError = ""
            } else {
                console.log("[nikos.llmgateway] systemctl " + root._actionVerb + " exited " + code)
                root.lastError = root._actionError(code)
            }
            root.refresh()
        }
        onRunningChanged: {
            if (actionProc.running) { actionWatch.restart(); return }
            actionWatch.stop()
        }
    }

    Timer {
        id: actionWatch
        interval: 30000
        onTriggered: {
            if (!actionProc.running) return
            actionProc.running = false
            console.log("[nikos.llmgateway] systemctl " + root._actionVerb + " timeout")
        }
    }

    // systemctl explains a failure on stderr; fall back to the exit code when it is silent.
    function _actionError(code) {
        var detail = root._actionErrBuf.trim()
        return detail !== "" ? detail : "systemctl " + root._actionVerb + " exited " + code
    }

    // ── status (the `status` IPC verb) ───────────────────────────────────────
    function statusJson() {
        return Model.statusJson({
            unit: root.unitName,
            state: root.unitState,
            loadState: root.loadState,
            activeState: root.activeState,
            subState: root.subState,
            startedAt: root.startedAt,
            uptimeMs: root.startedAt > 0 ? Date.now() - root.startedAt : 0,
            isHealthy: root.isHealthy,
            healthMs: root.healthMs,
            lastError: root.lastError
        })
    }
}
