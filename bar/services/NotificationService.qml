// =============================================================================
// NotificationService.qml — notification store (ListModel) + CRUD + counter
// =============================================================================
// Single source of truth for notifications in the bar process. The panel
// (NotificationCenter), the toasts (NotificationToasts) and the IPC ingest all
// read/write this one model.
//
// INGEST — push a notification from anywhere on the system:
//   qs -c bar ipc call notifications add \
//     '{"appName":"Firefox","summary":"Download complete","body":"file.tar.gz","urgency":1}'
//   qs -c bar ipc call notifications clear
//
// INGEST PATHS (J1b) — real system notifications arrive NATIVELY: a
// NotificationServer (Loader-hosted) claims org.freedesktop.Notifications,
// tracks arrivals and maps them into the same model with real actions, image
// and progress hints — no daemon, no dbus-send forks for actions. A one-shot
// ownership probe at startup stays as the interlock: if another PROCESS
// already owns the name (a manually started mako/dunst, …) we never construct
// the server — two servers would fight — and log the stand-down; ingest for
// such setups falls back to the IPC above. Only the copy holding the
// native-bus role (shell.qml's pin) ever constructs the server — and
// re-claims the name after a config reload, when the owner is this process.
// Scripts keep using `notifications add`.
// =============================================================================

pragma Singleton

import QtQuick
import Qt.labs.platform
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Item {
    id: root
    visible: false

    // -------------------------------------------------------------------------
    // MODEL — each row: { id, appName, appIcon, summary, body, urgency, timestamp, read }
    // -------------------------------------------------------------------------
    property ListModel model: ListModel {}
    property int unreadCount: 0
    property int nextId: 1
    // View-model change counter: every mutation (add, read, dismiss, clear,
    // restore, reaper, store load) funnels through _recount(), so grouped
    // views (NotificationCenter P4.6) watch this ONE counter instead of
    // chasing ListModel dataChanged per mutation path.
    property int rev: 0

    // Live-arrival hook. Emitted for EVERY add() — the toast surface's data
    // mirror (_popupPush) is driven by this service itself; the signal stays
    // public for any other view that wants the raw arrival event.
    signal arrived(var row)

    // -------------------------------------------------------------------------
    // HISTORY — rows ARCHIVED ON EXPIRY (the reaper), not explicit dismissals
    // (those are intentional deletions). In-memory, capped; the promise from
    // the review was "expired → history, not void".
    // -------------------------------------------------------------------------
    property ListModel history: ListModel {}
    readonly property int historyMax: 50

    function clearHistory() {
        root.history.clear()
        root.rev++   // grouped views re-group (history folds into the day list)
    }

    // -------------------------------------------------------------------------
    // SOFT CLEAR — clear-as-timestamp. `clear` HIDES rows (everything with
    // timestamp <= clearedAt) instead of destroying them: rows move to
    // clearedModel, stay on disk, keep their read-marks, and restore() brings
    // them back. clearedAt persists in notifications.cleared (one number, ms;
    // 0 = nothing hidden) so a cleared bar stays cleared across restarts —
    // and a missing/garbage file fails safe: nothing hidden.
    // -------------------------------------------------------------------------
    property real clearedAt: 0
    // ABSOLUTE paths (B7 corollary): these used to be "~/.config/..." and only
    // worked because every consumer pasted them into a `sh -c` string where the
    // shell expanded the tilde. The argv forms pass them literally — so resolve
    // the home prefix here instead and keep the argv shapes safe.
    readonly property string homeDir: ("" + StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace("file://", "")
    readonly property string clearedPath: root.homeDir + "/.config/quickshell/notifications.cleared"
    property ListModel clearedModel: ListModel {}
    readonly property int clearedCount: clearedModel.count

    // Per-app glyphs (nerd-font md icons), matched case-insensitively against
    // appName; an appIcon payload that is already a nerd glyph wins; the bell
    // is the fallback.
    function appGlyph(name, icon) {
        if (icon && String(icon).length > 0) return icon
        var n = (name || "").toLowerCase()
        if (n.indexOf("firefox") !== -1)    return "󰈹"
        if (n.indexOf("chrom") !== -1)      return "󰊯"
        if (n.indexOf("z.ai") !== -1)       return "󰚩"
        if (n.indexOf("discord") !== -1)    return "󰙯"
        if (n.indexOf("telegram") !== -1)   return "󰍿"
        if (n.indexOf("terminal") !== -1 || n.indexOf("kitty") !== -1) return "󰄛"
        if (n.indexOf("mail") !== -1 || n.indexOf("thunderbird") !== -1) return "󰇮"
        if (n.indexOf("music") !== -1 || n.indexOf("spotify") !== -1 || n.indexOf("mpv") !== -1) return "󰎈"
        if (n.indexOf("update") !== -1 || n.indexOf("pacman") !== -1) return "󰏖"
        if (n.indexOf("bluetooth") !== -1)  return "󰂯"
        if (n.indexOf("network") !== -1 || n.indexOf("wifi") !== -1) return "󰖩"
        if (n.indexOf("battery") !== -1 || n.indexOf("power") !== -1) return "󰁹"
        return "󰂚"
    }

    // ── real app icons (omarchy-notification-center look) ───────────────────
    // appName → desktop-entry icon name, cached as a plain JS map and rebuilt
    // lazily (a declarative read of `.values` mid-init throws and the broken
    // binding stays broken — the launcher's lesson). Covers rows that arrive
    // WITHOUT an icon hint: IPC ingest, and every row restored from the store
    // (restored rows used to lose their icon forever).
    property var _iconMap: null
    // Bumped on every invalidation below: a rebuild scheduled just before an
    // invalidation must not publish its stale map over it.
    property int _iconMapRev: 0
    function desktopIconFor(appName) {
        var map = root._iconMap
        if (map === null) map = root._rebuildIconMap()
        var n = String(appName || "").toLowerCase()
        if (n === "") return ""
        return map[n] || ""
    }
    function _rebuildIconMap() {
        var m = {}
        try {
            var src = DesktopEntries.applications ? DesktopEntries.applications.values : []
            for (var i = 0; i < src.length; i++) {
                var e = src[i]
                if (!e || e.noDisplay) continue
                var icon = String(e.icon || "")
                if (icon === "") continue
                if (e.id) m[String(e.id).toLowerCase()] = icon
                if (e.name) m[String(e.name).toLowerCase()] = icon
            }
        } catch (ex) { console.warn("[NotificationService] icon map rebuild failed:", ex) }
        // The fresh map is RETURNED to the caller and only published later.
        // This runs inside whichever binding first asked for an icon (a row's
        // appIconSource); assigning _iconMap right here re-triggered that very
        // binding mid-evaluation — "Binding loop detected for property
        // appIconSource" on every row. callLater publishes once the bindings
        // have settled (the deferral Osd.qml and PluginRegistry.qml use).
        var rev = root._iconMapRev
        Qt.callLater(function() { if (rev === root._iconMapRev) root._iconMap = m })
        return m
    }
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { root._iconMapRev++; root._iconMap = null }
    }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() { root._iconMapRev++; root._iconMap = null }
    }

    // Full resolution chain for a row's avatar: an absolute path becomes a
    // file URL (component-wise encoded — spaces survive), a bare name goes
    // through the theme with check=true (a miss returns "" — never Qt's
    // broken-image placeholder), and an empty hint falls back to the desktop
    // entry. Returns "" when nothing resolves; the row draws glyph/initial.
    function iconUrlFor(appIcon, appName) {
        var raw = String(appIcon || "")
        if (raw === "") raw = root.desktopIconFor(appName)
        if (raw === "") return ""
        if (raw.indexOf("file://") === 0 || raw.indexOf("image://") === 0) return raw
        if (raw.charAt(0) === "/") {
            var parts = raw.split("/")
            for (var i = 1; i < parts.length; i++)
                parts[i] = encodeURIComponent(parts[i])
            return "file://" + parts.join("/")
        }
        var url = Quickshell.iconPath(raw, true)
        return url ? "" + url : ""
    }

    // "now" ticks every 30s so cards can render relative timestamps ("5m ago")
    // without each card owning its own timer. Cards only render inside the
    // notification center, so it ticks only while that panel is open.
    property real now: Date.now()
    Timer {
        interval: 30000; running: root.panelOpen; repeat: true
        onTriggered: root.now = Date.now()
    }

    // Do-Not-Disturb: when on, new notifications arrive SILENTLY — no badge,
    // no pulse — but the row PERSISTS (they are not marked read: read rows
    // expire by tier, which used to destroy DnD arrivals within seconds, unseen).
    // The silent mark is persisted per-row; rows stay badge-silent even after
    // DnD turns off. Opening the panel marks them read like any other row.
    // Persisted to ~/.config/quickshell/dnd.flag across restarts.
    property bool dnd: false
    property bool panelOpen: false   // set by NotificationCenter — suppresses reaping while open
    onPanelOpenChanged: {
        if (panelOpen) root.now = Date.now()
        if (panelOpen) root._popupDropAll()   // the center shows the rows — toasts retire
    }
    // True while some row can auto-expire (read, not critical) — gates the sweep.
    property bool _hasExpiring: false
    readonly property string _dndFlag: root.homeDir + "/.config/quickshell/dnd.flag"

    // ── DnD schedule (P6.5) — an optional daily window that drives DnD ──────
    // State lives HERE (NotificationService is the domain owner); persisted to
    // notifications-schedule.json beside the other notification state files,
    // through the same one-shot printf funnel as the dnd flag. The window
    // re-evaluates on the ZERO-POLL SystemClock minutes tick (no timer wakes
    // beyond the clock; minute-precision means the flip can land up to ~75 s
    // past the wall boundary on this build — measured live 2026-10-30, fine
    // for a DnD window): enabled → in-window turns DnD on,
    // out-of-window turns it off. A manual setDnd() still works between ticks
    // (the next minute boundary re-asserts the window — that IS the feature:
    // the schedule wins over the toggle while enabled). start === end reads
    // as "whole day".
    property bool scheduleEnabled: false
    property string scheduleStart: "22:00"
    property string scheduleEnd: "07:00"
    readonly property string _schedulePath: root.homeDir + "/.config/quickshell/notifications-schedule.json"

    function setSchedule(enabled, start, end) {
        const valid = function(s) { return /^([01]\d|2[0-3]):[0-5]\d$/.test(s) }
        if (!valid(start)) start = "22:00"
        if (!valid(end)) end = "07:00"
        root.scheduleEnabled = enabled === true
        root.scheduleStart = start
        root.scheduleEnd = end
        root._queueFlagWrite(JSON.stringify({ enabled: root.scheduleEnabled, start: start, end: end }),
                             root._schedulePath)
        root._applySchedule()
    }

    function _minutesOf(hhmm) {
        var p = /^(\d{1,2}):(\d{2})$/.exec(hhmm || "")
        return p ? Number(p[1]) * 60 + Number(p[2]) : -1
    }

    function _inScheduleWindow(date) {
        if (!root.scheduleEnabled) return false
        var s = _minutesOf(root.scheduleStart), e = _minutesOf(root.scheduleEnd)
        if (s < 0 || e < 0) return false
        if (s === e) return true                          // whole day
        var m = date.getHours() * 60 + date.getMinutes()
        return s < e ? (m >= s && m < e) : (m >= s || m < e)   // wraps midnight
    }

    function _applySchedule() {
        if (!root.scheduleEnabled) return
        var want = _inScheduleWindow(new Date())
        if (root.dnd !== want) setDnd(want)
    }

    SystemClock {
        id: _scheduleClock
        precision: SystemClock.Minutes
        onDateChanged: root._applySchedule()
    }

    BoundedProcess {   // bounded: one-shot schedule read (P8.1)
        id: _scheduleReader
        onDone: function (out) {
            try {
                var d = JSON.parse(out)
                if (d && typeof d === "object") {
                    root.scheduleEnabled = d.enabled === true
                    if (typeof d.start === "string") root.scheduleStart = d.start
                    if (typeof d.end === "string") root.scheduleEnd = d.end
                }
            } catch (e) {}
            root._applySchedule()
        }
    }

    // -------------------------------------------------------------------------
    // PERSISTENCE — notifications.jsonl through the bar's write funnel
    // (KernelEventRecorder._atomicWrite). The model survives bar restarts: read-marks
    // (read/readAt), DnD-silent marks and unread rows all persist (read rows
    // still expire by tier once their clock ran out before the restart).
    // Restored rows get clickId=0 — the previous session's DBus action ids
    // died with it. Disk order is OLDEST-FIRST (the reader's contract).
    // Soft-cleared rows persist on disk too — the reader routes them by
    // timestamp vs clearedAt (see SOFT CLEAR above).
    // -------------------------------------------------------------------------
    readonly property string storePath: root.homeDir + "/.config/quickshell/notifications.jsonl"
    readonly property int storeMax: 200
    readonly property int storeMaxBytes: 262144   // reader input cap (256 KiB)

    function _storeLine(r) {
        return JSON.stringify({
            id: r.id, appName: r.appName, appIcon: r.appIcon || "",
            summary: r.summary, body: r.body,
            urgency: r.urgency, timestamp: r.timestamp,
            read: r.read, readAt: r.readAt || 0, silent: r.silent || false
        })
    }

    // ── PERSISTENCE (T3.2) ──────────────────────────────────────────────
    // _persist is the coalesced entry (T3.1 pattern): it only arms a 1500 ms
    // one-shot; the flush does ONE whole-store rewrite through
    // KernelEventRecorder._atomicWrite (already latest-wins queued). A burst
    // of N mutations ⇒ 1 rewrite. A hard crash within the 1.5 s window can
    // lose the last rows — same tradeoff T3.1 took for events.jsonl.
    property bool _storeDirty: false
    Timer {
        id: persistTimer
        interval: 1500
        running: false
        repeat: false
        onTriggered: root._persistNow()
    }
    function _persist() {
        root._storeDirty = true
        persistTimer.restart()
    }
    function _persistNow() {
        if (!root._storeDirty) return
        root._storeDirty = false
        var lines = []
        for (var i = root.model.count - 1; i >= 0 && lines.length < root.storeMax; i--)
            lines.push(root._storeLine(root.model.get(i)))         // oldest first on disk
        for (var j = root.clearedModel.count - 1; j >= 0 && lines.length < root.storeMax; j--)
            lines.push(root._storeLine(root.clearedModel.get(j)))  // visible rows win the cap
        KernelEventRecorder._atomicWrite(root.storePath, lines.join("\n") + "\n")
    }

    // ── one-shot flag writer (T3.2) — replaces the three dynamic
    // per-call Process{} wrappers (schedule / dnd / cleared) and
    // their destroy-on-exit plumbing. ONE declared BoundedProcess drains a
    // FIFO of argv arrays: same-file writes keep order, cross-file writes
    // can't clobber each other, and a burst costs one child, not N.
    BoundedProcess {   // bounded: one-shot flag writer (P8.1)
        id: flagWriter
        timeoutMs: 4000
        maxBytes: 4096
        onDone: function(out, err, code) {
            if (code !== 0)
                console.error("[NotificationService] flag write failed (exit " + code + ")")
            if (root._flagQueue.length > 0) {
                var next = root._flagQueue.shift()
                flagWriter.command = next
                flagWriter.run()
            }
        }
    }
    property var _flagQueue: []              // pending argv arrays (FIFO)

    function _queueFlagWrite(value, path) {
        var argv = ["sh", "-c", 'printf "%s" "$1" > "$2"', "sh", String(value), path]
        if (flagWriter.running) { root._flagQueue.push(argv); return }
        flagWriter.command = argv
        flagWriter.run()
    }

    BoundedProcess {   // bounded: one-shot 32-byte read (P8.1)
        id: _clearedReader
        onDone: function (out) {
            var v = parseFloat(out.trim())
            root.clearedAt = (isFinite(v) && v > 0) ? v : 0
            // The store read ROUTES on clearedAt, so it starts here — not in
            // Component.onCompleted — to keep the two async reads ordered.
            // tail (not head): disk is oldest-first, so the NEWEST lines live
            // at the tail — a head cap kept the oldest data and silently
            // dropped every notification past the cap. A mid-line cut at the
            // block's head lands as one tolerated corrupt row.
            _storeReader.command = ["sh", "-c", 'tail -c "$1" "$2" 2>/dev/null || true', "sh", String(root.storeMaxBytes), root.storePath]
            _storeReader.run()
        }
    }

    BoundedProcess {   // bounded: one-shot byte-capped store read (tail -c) (P8.1)
        id: _storeReader
        onDone: function (out) {
            var lines = out.split("\n")
            var restored = 0, corrupt = 0, maxId = 0
            // Disk is OLDEST-FIRST (writer's contract), so a straight walk with
            // insert(0) lands the newest row at index 0 — the model's ordering
            // invariant. (The old backwards walk restored the list reversed.)
            for (var i = 0; i < lines.length; i++) {
                var l = lines[i].trim()
                if (!l) continue
                var d = null
                try { d = JSON.parse(l) } catch (e) { d = null }
                // Per-line corrupt recovery: one bad line never blocks the
                // rest. It is logged in full (quarantine-by-log) and healed
                // away by the clean-store rewrite below; every other line
                // still restores. Shape-check too — JSON.parse("123") parses.
                if (!d || typeof d !== "object" || Array.isArray(d) ||
                    typeof d.id !== "number" || !(d.id >= 1) ||
                    typeof d.timestamp !== "number" || !(d.timestamp > 0)) {
                    console.warn("[NotificationService] store: corrupt line skipped:", l)
                    corrupt++
                    continue
                }
                var row = {
                    id: Math.floor(d.id), clickId: 0,
                    appName: String(d.appName || "Notification"),
                    appIcon: String(d.appIcon || ""),
                    glyph: root.appGlyph(d.appName, String(d.appIcon || "")),
                    summary: String(d.summary || ""), body: String(d.body || ""),
                    urgency: Math.min(2, Math.max(0, Math.floor(d.urgency === undefined ? 1 : d.urgency))),
                    timestamp: d.timestamp,
                    read: d.read === true, readAt: (typeof d.readAt === "number" && isFinite(d.readAt)) ? d.readAt : 0,
                    silent: d.silent === true
                }
                if (row.timestamp <= root.clearedAt)
                    root.clearedModel.insert(0, row)   // hidden by the soft clear
                else
                    root.model.insert(0, row)
                restored++
                if (row.id > maxId) maxId = row.id
            }
            if (maxId >= root.nextId) root.nextId = maxId + 1
            root._recount()
            if (corrupt > 0) {
                console.warn("[NotificationService] store: " + corrupt +
                             " corrupt line(s) dropped — rewriting a clean store")
                root._persist()   // clean rewrite on the next coalesced flush
            }
            console.log("[NotificationService] restored " + root.model.count + " notifications" +
                        (root.clearedModel.count > 0 ? " (" + root.clearedModel.count + " cleared)" : ""))
        }
    }

    BoundedProcess {   // bounded: one-shot 32-byte flag read (P8.1)
        id: _dndReader
        onDone: function (out) { root.dnd = (out.trim() === "1") }
    }
    function setDnd(on) {
        root.dnd = on
        root._queueFlagWrite(on ? "1" : "0", root._dndFlag)
    }

    // Auto-dismiss with urgency-tiered lifetimes (Omarchy pattern). READ rows
    // expire by tier; UNREAD rows never auto-expire (dropping an unseen row
    // silently drops the badge too — the user never learns it existed); CRITICAL
    // rows persist even when read until explicitly dismissed/cleared. On expiry
    // the originating app is told via the bridge (NotificationClosed semantics),
    // so it stops tracking the notification.
    //   low (0) → 6s after read · normal (1) → 12s after read · critical (2) → never
    function _lifetimeMs(urgency) {
        if (urgency >= 2) return 0
        if (urgency === 1) return 12000
        return 6000
    }

    Timer {
        interval: 3000; running: root._hasExpiring && !root.panelOpen; repeat: true
        onTriggered: {
            var nowMs = Date.now()
            var removed = 0
            for (var i = root.model.count - 1; i >= 0; i--) {
                var row = root.model.get(i)
                if (!row.read) continue                    // unseen → keep (badge truth)
                var life = root._lifetimeMs(row.urgency)
                if (life === 0) continue                   // critical → keep
                if ((row.readAt || row.timestamp) + life < nowMs) {
                    if (row.clickId) root.dismissDbus(row.clickId)
                    // Archive to history before removal (expiry ≠ dismissal).
                    // Every column is coerced: ListModel only creates a role
                    // when the FIRST insert defines it, so one undefined
                    // source field would drop that role for the model's whole
                    // life ("Adding an object with a undefined member").
                    root.history.insert(0, {
                        appName: String(row.appName || ""),
                        summary: String(row.summary || ""),
                        ts: Number(row.timestamp) || 0,
                        urgency: Number(row.urgency) || 0
                    })
                    if (root.history.count > root.historyMax)
                        root.history.remove(root.history.count - 1)
                    root.model.remove(i)
                    root._popupDrop(row.id)
                    removed++
                }
            }
            if (removed > 0) root._persist()
            root._recount()
        }
    }

    function _recount() {
        var n = 0, expiring = false
        for (var i = 0; i < root.model.count; i++) {
            var r = root.model.get(i)
            if (!r.read && !r.silent) n++   // DnD-silent arrivals never badge
            if (r.read && root._lifetimeMs(r.urgency) > 0) expiring = true
        }
        root.unreadCount = n
        root._hasExpiring = expiring
        root.rev++
    }

    // -------------------------------------------------------------------------
    // PUBLIC API
    // -------------------------------------------------------------------------
    // urgency: 0 = low, 1 = normal, 2 = critical
    function add(appName, summary, body, urgency, clickId, appIcon) {
        return root._commitRow({
            clickId: (clickId === undefined ? 0 : clickId),  // DBus id for ActionInvoked (0 = none)
            appName: appName || "Notification",
            appIcon: appIcon || "",
            glyph: root.appGlyph(appName, appIcon),
            summary: summary || "",
            body: body || "",
            urgency: (urgency === undefined ? 1 : urgency),
            timestamp: Date.now(),
            read: false,
            silent: root.dnd,  // DnD arrival: badge stays quiet, row persists
            readAt: 0          // set when marked read — tier clock starts at READ
        })
    }

    // Shared tail of both ingest paths: id assignment, insert, badge, store,
    // arrival signal. Extra fields a row may carry (native path only, never
    // persisted — they die with the session like bridge clickIds):
    //   actions [{id,text}] · image "" · progress -1 · native true
    function _commitRow(row) {
        row.id = root.nextId
        root.model.insert(0, row)
        root.nextId++
        root._recount()
        root._persist()
        root.arrived(row)
        root._popupPush(row)
        return row
    }

    // ── live toasts (UX U3/U4) ──────────────────────────────────────────
    // Arrivals surface as toast CARDS (components/NotificationToasts.qml —
    // the ryoku port; replaced the J2 island/Osd "peek" banner). This service
    // owns the POLICY and exposes the surfaced rows as ONE reassigned array;
    // the toast surface reconciles its ListModel against it so per-card
    // add/remove transitions fire. Rows are COPIES (ListModel.get objects go
    // stale once the model mutates — the surface must survive removals while
    // its exit animation runs).
    //   panel open → no toast (the center shows the row live)
    //   DnD/silent → no toast, EXCEPT critical (peek parity)
    //   read rows never (re)toast — restore() stays quiet on purpose
    //   TTL: low 4 s · normal 6 s · critical sticky (-1, no countdown)
    //   expiry → toastExpired(): drop + mark read (you saw it surface; the
    //   row then ages into history on the normal tier clock)
    property var popups: []
    function _popupPush(row) {
        if (root.panelOpen) return
        if (row.urgency !== 2 && (root.dnd || row.silent)) return
        if (row.read) return
        root.now = Date.now()   // the toast's "now"/"1m ago" reads off this clock
        var out = [_popupCopy(row)]
        for (var i = 0; i < root.popups.length; i++) out.push(root.popups[i])
        root.popups = out
    }
    function _popupDrop(id) {
        var out = [], hit = false
        for (var i = 0; i < root.popups.length; i++) {
            if (root.popups[i].id === id) { hit = true; continue }
            out.push(root.popups[i])
        }
        if (hit) root.popups = out
    }
    function _popupDropAll() { if (root.popups.length > 0) root.popups = [] }
    function _popupCopy(r) {
        return {
            id: r.id, clickId: r.clickId || 0,
            appName: String(r.appName || ""), appIcon: r.appIcon || "",
            glyph: r.glyph || "",
            summary: String(r.summary || ""), body: String(r.body || ""),
            urgency: r.urgency, timestamp: r.timestamp || 0,
            actions: r.actions || [], image: r.image || "",
            progress: (r.progress !== undefined) ? r.progress : -1
        }
    }
    function popupTtl(row) {
        if (!row || row.urgency >= 2) return -1   // critical: sticky, no countdown
        return row.urgency === 0 ? 4000 : 6000
    }
    function _rowById(id) {
        for (var i = 0; i < root.model.count; i++) {
            var r = root.model.get(i)
            if (r.id === id) return r
        }
        return null
    }
    // The toast's countdown ran out: retire the toast, mark the row seen.
    function toastExpired(id) { root._popupDrop(id); root.markRead(id) }
    // Dismiss = intentional deletion, DBus-fair: tell the app it was closed,
    // then drop the row (the ✕ on a toast; the center uses the same pair).
    function dismiss(id) {
        var row = _rowById(id)
        if (row) root.dismissDbus(row.clickId)
        root.remove(id)
    }
    // Open = seen + the freedesktop default action + retire (the ↗ on a
    // toast; tracked apps close their own notification as we invoke).
    function activate(id) {
        var row = _rowById(id)
        if (!row) return
        root.markRead(id)
        root.invokeAction(row.clickId)
        root.dismissDbus(row.clickId)
        root._popupDrop(id)
        root.remove(id)
    }

    // ── native path (J1a/J1b) ───────────────────────────────────────────────
    // One-shot bus-ownership interlock, resolved once per copy. Only the copy
    // holding the native-bus role may construct the NotificationServer: this
    // file loads as one instance per import specifier, and the `../services`
    // copies (toasts, center) are state mirrors — one of those attaching
    // would absorb every arrival a second time. The role is claimed by
    // shell.qml's ownership pin (claimNativeBus): the copy that owns the IPC
    // and the peeks.
    //
    // Role holder, name free (the normal case since J1b) → the Loader below
    // constructs the NotificationServer and we own the bus.
    // Role holder, name owned → WHO owns it decides:
    //   this process → a config reload. Quickshell's C++ server is a
    //     process-wide singleton that keeps the name across config
    //     revisions, so after a hot reload the name is ours and only the QML
    //     side has to be rebuilt: attaching IS the reload. (Read as "owned
    //     elsewhere", this case used to stand the bar down on every save.)
    //   another PID → something ELSE is the notification server (a manually
    //     started mako/dunst, …); constructing ours would make two servers
    //     fight over the name, so we stand down.
    // No role → stand-down whatever the bus says. The active path is logged
    // either way.
    // Unknown-until-resolved (P1.1): the pre-P1 form only resolved on a
    // well-formed reply, so a dead dbus-send (bus not up yet, binary gone)
    // left us stood down SILENTLY forever. Now exit, error and timeout all
    // resolve — an unresolved probe claims the bus (D8: velocity owns it) and
    // the outcome is logged exactly once.
    property bool _busOwned: false
    property bool _probed: false
    // The one copy allowed to own the native bus. Set by shell.qml's pin
    // (claimNativeBus) while the shell loads — before any probe can resolve.
    property bool nativeBusRole: false
    function claimNativeBus() {
        root.nativeBusRole = true
        return true
    }
    // The interlock's single exit: decides once, logs once.
    function _settleBus(attach, detail) {
        if (_probed) return
        root._busOwned = !attach
        root._probed = true
        console.log("[Notifications] " + (attach
            ? "native NotificationServer active — owns org.freedesktop.Notifications" + detail
            : "stand-down — org.freedesktop.Notifications " + detail))
    }
    BoundedProcess {   // bounded: timeout/error/exit all resolve (P1.1)
        id: _busProbe
        timeoutMs: 5000
        command: ["dbus-send", "--print-reply", "--dest=org.freedesktop.DBus",
                  "/org/freedesktop/DBus", "org.freedesktop.DBus.NameHasOwner",
                  "string:org.freedesktop.Notifications"]
        onDone: function (out, err, code) {
            if (!root.nativeBusRole) {
                root._settleBus(false, "not this copy's role (state mirror)")
            } else if (String(out).indexOf("boolean true") === -1) {
                root._settleBus(true, "")
            } else {
                _ownerProbe.running = true   // taken — by whom?
            }
        }
        onLimit: function (reason) {
            console.log("[Notifications] bus probe " + reason + " — assuming free")
            root._settleBus(root.nativeBusRole,
                            root.nativeBusRole ? "" : "not this copy's role (state mirror)")
        }
    }
    BoundedProcess {   // stage 2: the name is taken and the role is ours
        id: _ownerProbe
        timeoutMs: 5000
        command: ["busctl", "--user", "--no-pager", "status",
                  "org.freedesktop.Notifications"]
        onDone: function (out, err, code) {
            // `PID=<n>` leads the credentials block. No PID line means busctl
            // could not name an owner — the name was released mid-probe, or
            // the query itself failed: the unresolved case, claimed.
            var m = /(^|\n)PID=(\d+)/.exec(String(out))
            if (m && Number(m[2]) === Quickshell.processId)
                root._settleBus(true, " (re-attached after reload — held by "
                    + "this process, pid " + m[2] + ")")
            else if (m)
                root._settleBus(false, "owned elsewhere (pid " + m[2] + ")")
            else
                root._settleBus(true, " (owner unresolved — claiming)")
        }
        onLimit: function (reason) {
            console.log("[Notifications] owner probe " + reason + " — assuming ours")
            root._settleBus(true, " (owner unresolved — claiming)")
        }
    }

    Loader {
        id: _serverLoader
        active: root._probed && !root._busOwned
        sourceComponent: NotificationServer {
            bodySupported: true
            bodyMarkupSupported: true
            actionsSupported: true
            imageSupported: true
            keepOnReload: false
            onNotification: (n) => root._absorbNative(n)
        }
    }

    // Map a native arrival into the shared model. tracked=true keeps the
    // object alive so action invocation stays valid; the app's own close
    // (replaced/expired elsewhere) removes our row. DnD keeps our semantics:
    // the row persists silent — a critical does not badge through DnD either
    // (deliberate difference from glyph, our documented doctrine).
    function _absorbNative(n) {
        n.tracked = true
        var acts = []
        for (var i = 0; i < n.actions.length && acts.length < 4; i++)
            acts.push({ id: String(n.actions[i].identifier), text: String(n.actions[i].text) })
        var prog = -1
        var hv = n.hints ? n.hints.value : undefined
        if (hv !== undefined && hv !== null) {
            var f = Number(hv)
            if (!isNaN(f)) prog = Math.max(0, Math.min(100, Math.round(f)))
        }
        var row = root._commitRow({
            clickId: n.id,
            appName: n.appName || "Notification",
            appIcon: n.appIcon || "",
            glyph: root.appGlyph(n.appName, n.appIcon),
            summary: n.summary || "",
            body: n.body || "",
            urgency: n.urgency,          // enum Low/Normal/Critical = 0/1/2
            timestamp: Date.now(),
            read: false,
            silent: root.dnd,
            readAt: 0,
            actions: acts,
            image: String(n.image || ""),
            progress: prog,
            native: true
        })
        n.closed.connect(function(reason) { root._removeByClickId(n.id) })
        return row
    }

    function _nativeNotif(clickId) {
        var it = _serverLoader.item
        if (!it) return null
        var list = it.trackedNotifications.values
        for (var i = 0; i < list.length; i++)
            if (list[i].id === clickId) return list[i]
        return null
    }

    function _removeByClickId(clickId) {
        var gone = 0
        for (var i = 0; i < root.model.count; i++)
            if (root.model.get(i).clickId === clickId) {
                gone = root.model.get(i).id
                root.model.remove(i); break
            }
        if (gone) root._popupDrop(gone)
        root._recount()
        root._persist()   // app-side close must not resurrect on restart
    }

    // Click-to-open (J1b): we ARE the notification server, so a card click
    // invokes the tracked notification's own action — the server side emits
    // ActionInvoked / NotificationClosed to the originating app (e.g.
    // Chromium), which opens the content / stops tracking it. Restored rows
    // (clickId 0, actions died with the session) resolve to no tracked
    // notification and no-op here.
    function invokeAction(clickId) {
        var n = root._nativeNotif(clickId)
        if (n) {
            for (var i = 0; i < n.actions.length; i++)
                if (n.actions[i].identifier === "default") { n.actions[i].invoke(); return }
            return  // tracked but actionless — the card click just marked it read
        }
    }

    function invokeActionKey(clickId, identifier) {
        var n = root._nativeNotif(clickId)
        if (n) {
            for (var i = 0; i < n.actions.length; i++)
                if (n.actions[i].identifier === identifier) { n.actions[i].invoke(); return }
        }
    }

    function dismissDbus(clickId) {
        var n = root._nativeNotif(clickId)
        if (n) n.dismiss()
    }

    function markRead(id) {
        for (var i = 0; i < root.model.count; i++) {
            if (root.model.get(i).id === id) {
                root.model.setProperty(i, "read", true)
                root.model.setProperty(i, "readAt", Date.now())
                break
            }
        }
        root._popupDrop(id)   // seen → its toast retires (its own click included)
        root._recount()
        root._persist()
    }

    function markAllRead() {
        var nowMs = Date.now()
        for (var i = 0; i < root.model.count; i++) {
            root.model.setProperty(i, "read", true)
            root.model.setProperty(i, "readAt", nowMs)
        }
        root._popupDropAll()   // everything just became seen → toasts retire
        root._recount()
        root._persist()
    }

    function remove(id) {
        for (var i = 0; i < root.model.count; i++) {
            if (root.model.get(i).id === id) { root.model.remove(i); break }
        }
        root._popupDrop(id)
        root._recount()
        root._persist()
    }

    // Soft clear: hide instead of destroy (see SOFT CLEAR above). Rows move to
    // clearedModel with their read-marks intact; nothing is deleted, no DBus
    // dismissal is sent (the rows may come back). A row stamped in the future
    // (clock skew) stays visible — only pre-clear rows hide.
    function clearAll() {
        var nowMs = Date.now()
        root.clearedAt = nowMs
        for (var i = 0; i < root.model.count; ) {
            var r = root.model.get(i)
            if ((r.timestamp || 0) <= nowMs) {
                root.clearedModel.append(root._rowCopy(r))  // copy: get() goes stale after remove
                root.model.remove(i)
            } else i++
        }
        // Cleared rows never keep toasting — a sticky critical toast must not
        // survive CLEAR ALL. Future-stamped rows (clock skew) stay and may
        // re-toast only on a new arrival.
        root._popupDropAll()
        root._recount()
        root._persist()
        root._writeCleared()
    }

    // Undo the clear: every hidden row comes back, merged newest-first.
    // Read-marks survive the round trip — a restored row resumes the tier
    // clock it already had, so read rows past their tier expire again within
    // one reaper tick, while unread and critical rows stay for good. Still-
    // unread rows re-light the badge: the clear was soft, so is the undo.
    // Rows are COPIED before the merge: ListModel.get() results go stale once
    // their model is mutated (clear/removal), and a stale object appends as a
    // row of role defaults.
    function restoreCleared() {
        if (root.clearedModel.count === 0) return
        var rows = []
        for (var i = 0; i < root.model.count; i++) rows.push(root._rowCopy(root.model.get(i)))
        for (var j = 0; j < root.clearedModel.count; j++) rows.push(root._rowCopy(root.clearedModel.get(j)))
        rows.sort(function(a, b) { return (b.timestamp || 0) - (a.timestamp || 0) })
        root.model.clear()
        for (var k = 0; k < rows.length; k++) root.model.append(rows[k])
        root.clearedModel.clear()
        root.clearedAt = 0
        root._recount()
        root._persist()
        root._writeCleared()
    }

    function _rowCopy(r) {
        return {
            id: r.id, clickId: r.clickId || 0,
            appName: String(r.appName || ""), appIcon: r.appIcon || "",
            glyph: r.glyph || "",
            summary: String(r.summary || ""), body: String(r.body || ""),
            urgency: r.urgency, timestamp: r.timestamp || 0,
            read: r.read === true, readAt: r.readAt || 0, silent: r.silent === true
        }
    }

    function _writeCleared() {
        root._queueFlagWrite(String(root.clearedAt), root.clearedPath)
    }

    // (IPC INGEST moved to shell.qml — P2: an IpcHandler inside a qmldir
    // singleton registers from EVERY import-split copy of the file, and the
    // J2 mirror copy lost the registration race with a boot WARN every time.
    // shell.qml's copy of the surface lands on the pinned instance anyway.)

    Component.onCompleted: {
        _dndReader.command = ["sh", "-c", 'cat "$1" 2>/dev/null || true', "sh", root._dndFlag]
        _dndReader.run()
        _scheduleReader.command = ["sh", "-c", 'cat "$1" 2>/dev/null || true', "sh", root._schedulePath]
        _scheduleReader.run()
        _clearedReader.command = ["sh", "-c", 'cat "$1" 2>/dev/null || true', "sh", root.clearedPath]
        _clearedReader.run()   // chains the store read (routing needs clearedAt)
        _busProbe.running = true        // static command — decides the ingest path (J1a)
    }
}
