// =============================================================================
// HyprlandService.qml — Hyprland workspace state monitoring
// =============================================================================
//
// This singleton service monitors Hyprland workspace state through polling.
// It provides the active workspace ID to UI components.
//
// PROPERTIES
//   activeWorkspace: int — Current active workspace ID (1-based)
//   hyprlandReachable: bool — false when this process has no
//     HYPRLAND_INSTANCE_SIGNATURE: nothing is monitored and switchTo() is a
//     no-op (see REACHABILITY below)
//
// METHODS
//   switchTo(id: int) — Switch to workspace by ID
//
// IMPLEMENTATION
//   - Streams Hyprland's socket2 event bus via `nc -U` (persistent, event-driven)
//   - One-shot `hyprctl activeworkspace -j` at startup seeds the initial
//     workspace (socket2 only fires on CHANGE, not at connect)
//   - socat is NOT installed on this system, so nc -U is used instead
//   - THE socket2 owner for the bar: every raw event line is re-emitted on
//     socketEvent(line) so other services subscribe instead of opening their
//     own nc consumer (a keyboard service held a second stream before).
//
// REACHABILITY
//   Everything here (hyprctl, the socket2 path) needs
//   HYPRLAND_INSTANCE_SIGNATURE, which Hyprland mints at launch and exports
//   to the session. A systemd unit's environment is frozen when the unit
//   starts, so a bar started BEFORE that export can never reach Hyprland.
//   That happened on every login from 2026-11-29 to 2026-12-06: the watchdog
//   retried a dead seed and socket up the 60 s rung, 446 identical log lines
//   per boot, none of them an error, while the workspace dots sat on the
//   default. So the flag is read once and the failure is logged ONCE as an
//   error that names the remedy; no seed, socket or watchdog is started,
//   because a retry cannot succeed — the variable cannot appear in a running
//   process. The permanent fix is the unit's start order (barUnit in
// nix/hm-module.nix); this is the loud failure for any other start path.
//
// NOTE: switchTo uses the Lua dispatcher `hl.dsp.focus({ workspace = N })` —
// Hyprland 0.55+ with Lua config dropped the classic `dispatch workspace N`.
// =============================================================================

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../config" as Config

Item {
    id: root
    visible: false

    // =========================================================================
    // PUBLIC PROPERTIES
    // =========================================================================

    property int activeWorkspace: 1
    // Output name of the focused monitor ("" until seeded) — summons and
    // hotkeys route to the plugin instance on this screen.
    property string focusedMonitor: ""

    // Hyprland's per-launch instance signature, read once from this process's
    // own environment ("" when it is not set there).
    readonly property string instanceSignature: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
    // False when this process was started without the session environment.
    // Nothing to talk to, so nothing is started — see REACHABILITY in the
    // header.
    readonly property bool hyprlandReachable: instanceSignature !== ""

    // Raw socket2 line, re-emitted for subscribers (plugins via ctx.events).
    signal socketEvent(string line)

    // =========================================================================
    // STARTUP SEED — socket2 only fires on CHANGE, not at connect, so read the
    // current workspace once at launch to seed activeWorkspace. ──────────────
    // =========================================================================

    BoundedProcess {   // bounded: one-shot IPC seed query (P8.1)
        id: seedProc
        command: ["bash", "-c", "hyprctl activeworkspace -j 2>&1"]
        onDone: function (out) {
            try {
                var obj = JSON.parse(out)
                root.activeWorkspace = obj.id || 1
                if (typeof obj.monitor === "string") root.focusedMonitor = obj.monitor
                console.log("[HyprlandService] Seeded active workspace:", root.activeWorkspace)
            } catch(e) {
                console.log("[HyprlandService] Seed parse error:", e, "buffer:", out)
            }
        }
    }

    // =========================================================================
    // EVENT STREAM — Hyprland socket2 via nc -U (persistent). Parses
    // workspace>> / workspacev2>> / focusedmon>> and updates activeWorkspace
    // instantly. Replaces the 1.5s hyprctl poll (zero latency, no per-tick
    // fork). socat is NOT installed on this system, so nc -U is used instead
    // (verified to stream socket2). ─────────────────────────────────────────
    // =========================================================================

    Process {   // unbounded-ok: long-lived socket2 stream — the one owner, watchdog-healed
        id: wsWatcher
        // sh -c so the shell expands the runtime/instance-signature env vars.
        command: ["sh", "-c", "nc -U \"$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock\""]
        running: root.hyprlandReachable
        stdout: SplitParser {
            onRead: function(line) {
                if (root._wsFailCount > 0 || wsWatchdog.interval !== 5000) {
                    root._wsFailCount = 0          // live line — reset the ladder
                    wsWatchdog.interval = 5000
                }
                var ev = "" + line
                root.socketEvent(ev)   // subscribers first, then our own parse
                var id = 0
                if (ev.indexOf("workspacev2>>") === 0) {
                    // workspacev2>>id,name
                    id = parseInt(ev.substring("workspacev2>>".length).split(",")[0], 10)
                } else if (ev.indexOf("workspace>>") === 0) {
                    // workspace>>id
                    id = parseInt(ev.substring("workspace>>".length), 10)
                } else if (ev.indexOf("focusedmon>>") === 0) {
                    // focusedmon>>monname,workspaceid
                    var mon = ev.substring("focusedmon>>".length).split(",")
                    root.focusedMonitor = mon[0]
                    id = parseInt(mon[1], 10)
                }
                if (id > 0 && id !== root.activeWorkspace) {
                    root.activeWorkspace = id
                    if (Config.DebugConfig.debugService)
                        console.log("[HyprlandService] Active workspace:", root.activeWorkspace)
                }
            }
        }
    }

    // Watchdog: if the socket2 stream ever drops, reconnect + re-seed (T1.3).
    // Escalating rearm — 5 s → 15 → 60 cap — so a dead socket stops forking
    // nc every 5 s forever; the ladder resets on the first live socket line,
    // and the seeder is never double-spawned mid-flight.
    property int _wsFailCount: 0
    function _wsDelay() { return [5000, 15000, 60000][Math.min(_wsFailCount, 2)] }
    Timer {
        id: wsWatchdog
        interval: 5000
        running: root.hyprlandReachable
        repeat: false
        onTriggered: {
            if (!wsWatcher.running && !seedProc.running) {
                root._wsFailCount++
                // Breaks the `running:` binding on purpose: reachability is
                // fixed for the life of this process, so the value is the same.
                wsWatcher.running = true
                seedProc.running = true
            }
            interval = root._wsDelay()
            restart()
        }
    }

    // =========================================================================
    // WORKSPACE SWITCHING — Hyprland 0.55+ Lua dispatcher (hl.dsp.focus)
    // =========================================================================

    // Bare runner: switchTo() builds the hyprctl dispatch command inline.
    BoundedProcess { id: switchProc }   // bounded: one-shot local IPC dispatch (P8.1)

    function switchTo(idx: int) {
        if (!root.hyprlandReachable) {
            // No dispatch can land, so no OSD either: it would promise a
            // switch that never happens.
            console.warn("[HyprlandService] not switching to", idx, "— Hyprland is unreachable (see the error logged at startup)")
            return
        }
        console.log("[HyprlandService] Switching to workspace:", idx)
        OsdService.showWorkspace(idx, "")   // feedback for bar-initiated switches
        // Hyprland 0.55+ Lua config dropped `hyprctl dispatch workspace N`
        // (it now evaluates Lua and errors). Use the Lua dispatcher form.
        switchProc.command = ["bash", "-c", 'hyprctl dispatch "hl.dsp.focus({ workspace = $1 })" 2>&1', "bash", String(idx)]
        switchProc.run()
    }

    Component.onCompleted: {
        if (!root.hyprlandReachable) {
            // Logged once, as an error, and then left alone: see REACHABILITY.
            console.error("[HyprlandService] HYPRLAND_INSTANCE_SIGNATURE is not set in this process — Hyprland is unreachable: the workspace dots, monitor routing and every hyprctl call of this bar are off. This process was started without Hyprland's session environment (a systemd unit's environment is frozen at start, so the unit ran before Hyprland's import). Restart it from the imported session: systemctl --user restart quickshell-bar")
            return
        }
        console.log("[HyprlandService] Service loaded")
        seedProc.running = true
    }
}
