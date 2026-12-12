// =============================================================================
// nikos.opencode — headless service root (entryPoints.service, plugin api 2)
// =============================================================================
// ONE instance per bar process. Owns:
//   * read-only telemetry + config snapshots via scripts/oc-ctl.py
//   * serialized MCP and skill toggles (sole writer: ~/.config/opencode/opencode.jsonc)
//   * FileView watch on opencode.jsonc so external edits reflect immediately
// =============================================================================
import QtQuick
import Quickshell
import Quickshell.Io
import "lib/opencode.mjs" as OC

Item {
    id: root

    width: 0
    height: 0

    property var ctx: null

    readonly property string localConfigPath:
        (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config"))
        + "/opencode/opencode.jsonc"

    readonly property string ctlPath: {
        var u = String(Qt.resolvedUrl("scripts/oc-ctl.py"))
        return u.indexOf("file://") === 0 ? u.substring(7) : u
    }

    property var status: OC.normalizeStatus({})
    property int days: 7
    property bool loading: false
    property string pendingKey: ""
    property string errorText: ""
    property int pollIntervalMs: 30000

    readonly property int busySessions: status.busySessions || 0
    readonly property var _settings: ctx ? ctx.settings.values : null

    property string _statusBuf: ""
    property string _statusErr: ""
    property string _actionBuf: ""
    property string _actionErr: ""
    property bool _booted: false
    property int _lastDefaultDays: -1
    property double _suppressWatchUntilMs: 0

    // ── lifecycle & settings ─────────────────────────────────────────────────
    onCtxChanged: {
        applySettings()
        if (ctx && !_booted) {
            _booted = true
            refresh()
        }
    }
    on_SettingsChanged: applySettings()

    function _sanitizeDays(v) {
        var n = Math.round(Number(v))
        if (n === 0 || n === 1 || n === 7 || n === 30) return n
        return 7
    }

    function applySettings() {
        if (!ctx) return
        var sec = Number(ctx.settings.get("pollIntervalSec", 30))
        if (!isFinite(sec) || sec < 10) sec = 30
        if (sec > 300) sec = 300
        pollIntervalMs = Math.round(sec * 1000)

        var configuredDays = _sanitizeDays(ctx.settings.get("defaultDays", 7))
        if (configuredDays !== _lastDefaultDays) {
            _lastDefaultDays = configuredDays
            var changed = (days !== configuredDays)
            days = configuredDays
            if (_booted && changed) refresh()
        }
    }

    // ── public actions ───────────────────────────────────────────────────────
    function refresh() {
        if (statusProc.running || actionProc.running) return "busy"
        _statusBuf = ""
        _statusErr = ""
        loading = true
        statusProc.command = ["python3", root.ctlPath, "status", "--days", String(root.days)]
        statusProc.running = true
        return "ok"
    }

    function setDays(nextDays) {
        var valid = _sanitizeDays(nextDays)
        if (valid === root.days && root.status.ts > 0) return
        root.days = valid
        refresh()
    }

    function toggleMcp(name, enable) {
        if (!name || actionProc.running) return "busy"
        root.pendingKey = "mcp:" + String(name)
        root.errorText = ""
        root._suppressWatchUntilMs = Date.now() + 1500
        _actionBuf = ""
        _actionErr = ""
        actionProc.command = [
            "python3", root.ctlPath,
            "toggle-mcp", String(name), enable ? "on" : "off",
            "--days", String(root.days)
        ]
        actionProc.running = true
        return "ok"
    }

    function toggleSkill(skillId, enable) {
        if (!skillId || actionProc.running) return "busy"
        root.pendingKey = "skill:" + String(skillId)
        root.errorText = ""
        root._suppressWatchUntilMs = Date.now() + 1500
        _actionBuf = ""
        _actionErr = ""
        actionProc.command = [
            "python3", root.ctlPath,
            "toggle-skill", String(skillId), enable ? "on" : "off",
            "--days", String(root.days)
        ]
        actionProc.running = true
        return "ok"
    }

    function _applyPayload(raw, errBuf, exitCode) {
        var trimmed = (raw || "").trim()
        if (trimmed !== "") {
            try {
                var parsed = JSON.parse(trimmed)
                if (parsed && parsed.ok === false) {
                    root.errorText = String(parsed.error || "oc-ctl failed")
                    return
                }
                root.status = OC.normalizeStatus(parsed)
                root.errorText = ""
                return
            } catch (e) {
                root.errorText = "invalid JSON from oc-ctl.py"
                return
            }
        }
        if (exitCode !== 0) {
            var msg = (errBuf || "").trim()
            root.errorText = msg !== "" ? msg : ("oc-ctl.py exited " + exitCode)
        }
    }

    // ── watch opencode.jsonc for external edits ──────────────────────────────
    FileView {
        id: configWatch
        path: root.localConfigPath
        watchChanges: true
        printErrors: false
        onFileChanged: {
            if (!actionProc.running && Date.now() >= root._suppressWatchUntilMs)
                refreshDebounce.restart()
        }
    }

    Timer {
        id: refreshDebounce
        interval: 400
        repeat: false
        onTriggered: root.refresh()
    }

    // ── status & mutation processes ──────────────────────────────────────────
    Process {
        id: statusProc
        command: ["python3", root.ctlPath, "status", "--days", String(root.days)]
        stdout: SplitParser { onRead: data => { root._statusBuf += data + "\n" } }
        stderr: SplitParser { onRead: data => { root._statusErr += data + "\n" } }
        onExited: (exitCode, exitStatus) => {
            root.loading = false
            root._applyPayload(root._statusBuf, root._statusErr, exitCode)
        }
    }

    Process {
        id: actionProc
        stdout: SplitParser { onRead: data => { root._actionBuf += data + "\n" } }
        stderr: SplitParser { onRead: data => { root._actionErr += data + "\n" } }
        onExited: (exitCode, exitStatus) => {
            root.pendingKey = ""
            root._suppressWatchUntilMs = Date.now() + 1000
            root._applyPayload(root._actionBuf, root._actionErr, exitCode)
        }
    }

    Timer {
        id: pollTimer
        interval: root.pollIntervalMs
        repeat: true
        running: root.ctx !== null
        onTriggered: root.refresh()
    }
}
