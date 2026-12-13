/** Version: 13 — native Quickshell.Bluetooth (BlueZ over DBus) for STATE,
 ** serialized bluetoothctl queue for ACTIONS. P2.2: this is the ONE bluetooth
 ** service — the settings dashboard's device list reads the same instance
 ** through HostBridge (the old BluetoothControlService is gone). **/
pragma Singleton
import QtQuick
import Quickshell.Bluetooth
import Quickshell.Io
import "../config" as Config
import "../lib/bluetooth-connect.mjs" as ConnectLogic

Item {
    id: root
    visible: false

    // =========================================================================
    // NATIVE STATE — event-driven BlueZ client
    // =========================================================================
    // Replaces any polling: power and per-device disconnect are single
    // property writes, confirmed by the BlueZ events they trigger; the device
    // model rebuilds on the list's valuesChanged plus per-device Connections
    // (a member's property flip fires ITS notify, not the list's — H9: no
    // rebuild timer).

    readonly property var adapter: Bluetooth.defaultAdapter   // null = no BT

    property bool hasBluetooth: adapter !== null
    property bool powered: adapter !== null && adapter.enabled

    function togglePower() {
        if (adapter) adapter.enabled = !adapter.enabled
    }

    // Adapter identity (address/alias/version/class — static per boot) comes
    // from ONE `bluetoothctl show` at construction: the native adapter object
    // exposes no address/version. Drives the settings status card.
    property string adapterAddress: ""
    property string adapterAlias: ""
    property string adapterVersion: ""
    property string adapterClass: ""

    // ── DEVICE ROWS ─────────────────────────────────────────────────────────
    // `devices` is the FULL registry union (settings list): primitive rows
    //   { mac, name, alias, icon, connected, paired, trusted, battery(-1),
    //     rssi(0-100, 0=unknown) }
    // — never QObjects (dangling C++ refs in delegates are a documented
    // segfault class). Registry enumeration is async; the per-device watchers
    // re-collect on every property flip.
    //
    // RSSI is NOT in the native model — it only streams from a live scan
    // (`[CHG] Device <mac> RSSI: -XX`). scanDevices() captures it into
    // _scanCache (dBm→0-100 quality) and _rebuildDevices() merges it in;
    // scan-only macs become paired:false beacons.
    property var devices: []
    property bool scanning: false
    property string pairingTo: ""     // mac currently being paired; "" = idle
    property string connectingTo: ""  // mac currently being connected; "" = idle
    // mac whose LAST connect failed (exit ≠ 0 / abort — e.g. page timeout on
    // a standby speaker). "" = none. Cleared by a retry (connect()) or by the
    // device actually connecting; rows read it to show a visible error state.
    property string connectFailedTo: ""
    property int scanSecondsLeft: 0   // counts down while scanning

    property int deviceCount: {
        const devs = Bluetooth.devices.values || []
        let n = 0
        for (let i = 0; i < devs.length; i++) if (devs[i].connected) n++
        return n
    }

    // Battery percentage per MAC, straight from the device objects (the old
    // per-device `bluetoothctl info` sweep is gone).
    readonly property var deviceBatteries: {
        const devs = Bluetooth.devices.values || []
        const map = {}
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i]
            if (d.connected && d.batteryAvailable)
                map[d.address] = Math.round(d.battery * 100)   // 0..1 → percent
        }
        return map
    }

    function disconnectDevice(address) {
        // An explicit disconnect is the user's intent — the wake timer must not
        // page the device back.
        root._wakeBlockedMac = address
        root._stopWake(address)
        root._dropQueuedConnect(address)
        if (connectRetryTimer.running && connectRetryTimer.mac === address)
            root._cancelConnectRetry(true)
        const devs = Bluetooth.devices.values || []
        for (let i = 0; i < devs.length; i++) {
            if (devs[i].address === address) {
                devs[i].connected = false   // writable prop → BlueZ disconnect
                return
            }
        }
    }

    function _isConnected(mac) {
        const devs = Bluetooth.devices.values || []
        for (let i = 0; i < devs.length; i++)
            if (devs[i].address === mac && devs[i].connected) return true
        return false
    }

    function _nativeDevice(mac) {
        const devs = Bluetooth.devices.values || []
        for (let i = 0; i < devs.length; i++)
            if (devs[i].address === mac) return devs[i]
        return null
    }

    // =========================================================================
    // AUTO-CONNECT — trusted audio devices (speakers / headsets)
    // =========================================================================
    // BlueZ never pages a bonded audio device on login (`[Policy]
    // ReconnectAttempts` only covers a link loss inside a live session), so a
    // desk speaker that is on at login stays silent until someone clicks it.
    // Three hooks close that gap:
    //   1. one quiet claim per boot for a trusted audio device already in the
    //      registry (covers "speaker was on before the bar started");
    //   2. a claim on every link-up: the Eris 3.5BT drops its own power-on ACL
    //      in under a second unless BlueZ opens A2DP immediately, so the
    //      profile-only Connect() (ACL already up → no paging) keeps it alive;
    //   3. a bounded wake window after a link drop / absent device, because the
    //      Eris does not reliably page the host back after a power cycle.
    // Claims are marked `isAuto`: a failure must not paint the row FAILED — a
    // speaker that is simply switched off is not an error the user caused.
    property bool _isAutoConnectPending: true
    property var _lastClaimAt: ({})   // mac -> Date.now() of the last auto claim
    readonly property int _claimWindowMs: 15000

    function _ensureAudioProfile(mac) {
        if (!root.powered) return
        const d = root._nativeDevice(mac)
        if (!d) return
        const now = Date.now()
        if (!ConnectLogic.shouldClaimProfile(ConnectLogic.isAudioIcon(d.icon),
                d.paired, d.trusted, root._hasPendingConnect(mac),
                root._lastClaimAt[mac] || 0, now, root._claimWindowMs))
            return
        root._lastClaimAt[mac] = now
        console.log("[BluetoothService] claim audio profile " + mac)
        root._enqueue("connect", mac, true)
    }

    function _autoConnectTrustedAudio() {
        if (!root._isAutoConnectPending || !root.powered) return
        // Native registry enumeration is async; it resyncs well after the
        // adapter object exists, so an empty list means "not ready yet".
        const devs = Bluetooth.devices.values || []
        if (devs.length === 0) return
        root._isAutoConnectPending = false
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i]
            if (!ConnectLogic.isAudioIcon(d.icon) || !d.paired || !d.trusted)
                continue
            if (d.connected) {
                root._ensureAudioProfile(d.address)
                continue
            }
            // Paired but absent (speaker still off at login): page it on the
            // wake cadence instead of one fire-and-forget Connect().
            root._armWake(d.address, root._wakeWindowMs)
        }
    }

    // One paging slot is shared: re-audit absent trusted audio devices without
    // touching the one-shot startup claim (used on adapter power-up and after
    // device-list changes, so toggling the radio cannot disable the wake net).
    // Each mac is armed at most once per absence: this runs on every device
    // property flip and drain refresh, so without the guard an absent speaker
    // would re-open a fresh window forever and the wake net would never end.
    function _armAbsentTrustedAudio() {
        const devs = Bluetooth.devices.values || []
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i]
            if (!ConnectLogic.isAudioIcon(d.icon) || !d.paired || !d.trusted)
                continue
            if (d.connected) continue
            if (root._wakeArmedMacs[d.address]) continue
            root._armWake(d.address, root._wakeWindowMs)
        }
    }

    // WAKE WINDOW — bounded paging after a link drop. The Eris 3.5BT does not
    // reliably page the host back after its own power cycle (its LED can sit in
    // the pairing/search blink with the host unaware), so a single Connect()
    // would land during its boot window and time out. Page slowly for a few
    // minutes instead: the moment the speaker is ready it gets claimed.
    readonly property int _wakeIntervalMs: 10000
    readonly property int _wakeWindowMs: 300000
    property string _wakeMac: ""
    property double _wakeUntil: 0
    // mac -> true once an absence has been armed, so the re-audit pass cannot
    // keep re-opening windows for a speaker that stays off. Cleared on link-up
    // (next absence may arm again) and when the adapter powers off.
    property var _wakeArmedMacs: ({})
    // Set by an explicit user Disconnect/Forget: an intentional disconnect must
    // not be undone by the wake timer.
    property string _wakeBlockedMac: ""

    function _armWake(mac, windowMs) {
        if (!root.powered || !mac || mac === root._wakeBlockedMac) return
        const now = Date.now()
        // First-come-wins: with two absent trusted audio devices only one can
        // be paged at a time, and a late link drop must not steal the slot.
        // Re-arming the mac that already owns the slot is a no-op, so repeated
        // property flips cannot extend the window either.
        if (root._wakeMac === mac && root._wakeUntil > now) return
        if (root._wakeMac && root._wakeMac !== mac) return
        const d = root._nativeDevice(mac)
        if (!d || !ConnectLogic.isAudioIcon(d.icon) || !d.paired || !d.trusted) return
        if (root._isConnected(mac)) return
        const span = (typeof windowMs === "number" && windowMs > 0) ? windowMs : root._wakeWindowMs
        root._wakeMac = mac
        root._wakeUntil = now + span
        // Remember that this absence has been paged. The re-audit pass runs on
        // every device property flip and drain refresh, so an unmarked mac
        // would get a fresh window after each expiry and page forever.
        root._wakeArmedMacs[mac] = true
        wakeTimer.restart()
        console.log("[BluetoothService] wake window " + mac + " for " +
                    Math.round(span / 1000) + "s")
    }

    function _stopWake(mac) {
        if (mac && root._wakeMac && root._wakeMac !== mac) return
        if (!root._wakeMac && !wakeTimer.running) return
        if (root._wakeMac)
            console.log("[BluetoothService] wake window stopped for " + root._wakeMac)
        root._wakeMac = ""
        root._wakeUntil = 0
        wakeTimer.stop()
    }

    // Connected rows — primitive {address, name, icon} for the bar popup.
    function _glyphFor(icon) {
        var s = String(icon || "")
        if (/mouse/.test(s))        return "󰍦"
        if (/keyboard/.test(s))     return "󰌌"
        if (/headset|headphone|audio/.test(s)) return "󰟎"
        if (/phone/.test(s))        return "󰄜"
        if (/input/.test(s))        return "󰌶"
        return "󰂱"
    }

    function _rowFor(d) {
        return { address: d.address, name: d.name, icon: _glyphFor(d.icon) }
    }

    readonly property var connectedDevices: {
        const devs = Bluetooth.devices.values || []
        const rows = []
        for (let i = 0; i < devs.length; i++)
            if (devs[i].connected) rows.push(_rowFor(devs[i]))
        return rows
    }

    // Kept for API compatibility: TrayCard still sets it, but state is
    // event-driven now — there is nothing to poll-gate anymore.
    property bool popupOpen: false

    // =========================================================================
    // DEVICE MODEL → `devices` (native model ∪ _scanCache)
    // =========================================================================

    // _scanCache: mac -> { name, rssi(0-100) } discovered during the last scan
    // (in-place mutation is fine; not signal-bound — the view binds `devices`).
    // _parsedDevs: the native-model snapshot; _rebuildDevices() merges it with
    // the scan cache into `devices`, reassigned as a new array so change
    // signals fire (same nested-var rule as NetworkService).
    property var _scanCache: ({})
    property var _parsedDevs: []

    Component.onCompleted: {
        identityProc.run()
        _resyncDeviceWatches()
        console.log("[BluetoothService] native BlueZ: adapter=" +
            (adapter ? adapter.name : "none") + " powered=" + powered +
            " devices=" + deviceCount)
    }

    // Registry enumeration is async — resync when the model changes, and
    // re-arm the per-device watchers: a member device's PROPERTY flip
    // (connected/battery/trusted/…) fires that device's own NOTIFY signal,
    // not the list's valuesChanged — the list object didn't change. This is
    // what a sweep timer would paper over (H9: no rebuild timer; a native
    // property signal costs nothing while idle).
    Connections {
        target: Bluetooth.devices
        function onValuesChanged() { root._resyncDeviceWatches() }
    }

    // Track BlueZ's actual adapter.discovering teardown (can outlive the
    // killed bluetoothctl scan child by tens of ms on Realtek combo radios).
    Connections {
        target: Bluetooth.defaultAdapter
        function onDiscoveringChanged() {
            if (root.adapter && !root.adapter.discovering)
                root._scanStoppedAt = Date.now()
            root._onScanStateChanged()
        }
    }

    onPoweredChanged: {
        if (!root.powered) {
            root._cancelConnectRetry(true)
            root._stopWake("")
            // A radio toggle is a fresh chance to page: re-arm once next time.
            root._wakeArmedMacs = ({})
        }
        // The native registry can enumerate bonded devices while the adapter
        // is still powering on (enabled=false); _collectDevices then skips the
        // startup claim, so re-arm it when power actually comes up. The wake
        // net is re-armed on every power-up (not just at login) so toggling
        // the radio does not leave an absent speaker unpaged.
        else {
            root._armAbsentTrustedAudio()
            if (root._isAutoConnectPending) autoConnectTimer.restart()
        }
    }

    property var _watchers: []   // per-device Connections, one per member device

    Component {
        id: deviceWatchComp
        Connections {
            // Keep the watched object itself (not just `target`): the
            // connected-flip handler needs its address/icon to decide whether
            // this is a trusted audio device worth claiming.
            property var device: null
            function onConnectedChanged() {
                root._collectDevices()
                if (!device) return
                if (device.connected) {
                    // A device that answers pages ends any wake window; the
                    // claim then opens its audio profiles before it idles out.
                    if (root._wakeBlockedMac === device.address) root._wakeBlockedMac = ""
                    delete root._wakeArmedMacs[device.address]   // next absence may arm again
                    root._stopWake(device.address)
                    root._ensureAudioProfile(device.address)
                } else {
                    root._armWake(device.address, 0)
                }
            }
            function onPairedChanged()           { root._collectDevices() }
            function onTrustedChanged()          { root._collectDevices() }
            function onNameChanged()             { root._collectDevices() }
            function onDeviceNameChanged()       { root._collectDevices() }
            function onIconChanged()             { root._collectDevices() }
            function onBatteryChanged()          { root._collectDevices() }
            function onBatteryAvailableChanged() { root._collectDevices() }
        }
    }

    function _resyncDeviceWatches() {
        for (var i = 0; i < root._watchers.length; i++)
            if (root._watchers[i]) root._watchers[i].destroy()
        root._watchers = []
        root._collectDevices()
        var devs = Bluetooth.devices.values || []
        for (var j = 0; j < devs.length; j++) {
            var w = deviceWatchComp.createObject(root, { target: devs[j], device: devs[j] })
            if (w) root._watchers.push(w)
        }
    }

    function refresh() { root._collectDevices() }

    function _collectDevices() {
        const devs = Bluetooth.devices.values || []
        const rows = []
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i]
            // A connected device can't be in a failed state — covers connects
            // that succeed via any path (queue, CLI, speaker-initiated).
            if (d.connected && root.connectFailedTo === d.address) root.connectFailedTo = ""
            rows.push({
                mac: d.address,
                name: d.name || d.deviceName || d.address,
                alias: d.name || d.deviceName || d.address,
                icon: d.icon || "",
                connected: d.connected,
                paired: d.paired,
                trusted: d.trusted,
                battery: d.batteryAvailable ? Math.round(d.battery * 100) : -1,
                rssi: 0
            })
        }
        root._parsedDevs = rows
        root._rebuildDevices()
        // Arm the one-shot startup claim from the event loop (not inline):
        // _collectDevices can itself be called from _drainQueue's refresh(),
        // and enqueuing a connect in that stack would re-enter the drain.
        if (root._isAutoConnectPending && root.powered && rows.length > 0)
            autoConnectTimer.restart()
        // After the one-shot claim, arm absent trusted audio devices once per
        // absence (a late-enumerating list after an adapter power-up is the
        // common case; the once-per-absence guard lives in the arm pass).
        else if (root.powered)
            root._armAbsentTrustedAudio()
        // If the speaker connected on its own during a page-timeout retry pause,
        // drop the pending retry immediately so the UI settles to CONNECTED.
        if (connectRetryTimer.running && root._isConnected(connectRetryTimer.mac))
            root._cancelConnectRetry(true)
    }

    // First whitespace-delimited token after "Field:" (adapter Alias/Version/Class).
    function matchField(buffer, field) {
        var m = (buffer || "").match(new RegExp(field + ":\\s*(\\S+)"))
        return m ? m[1] : ""
    }

    // -------------------------------------------------------------------------
    // ADAPTER IDENTITY — one-shot (static per boot; no native address/version)
    // -------------------------------------------------------------------------
    BoundedProcess {   // bounded: one-shot identity read (P8.1)
        id: identityProc
        command: ["bluetoothctl", "show"]
        onDone: function (out) {
            var b = out
            // Controller <addr> (first line) + Alias / Version / Class fields.
            var mAddr = b.match(/Controller\s+([0-9A-Fa-f:]{17})/)
            if (mAddr) root.adapterAddress = mAddr[1]
            root.adapterAlias   = root.matchField(b, "Alias")
            root.adapterVersion = root.matchField(b, "Version")
            root.adapterClass   = root.matchField(b, "Class")
            console.log("[BluetoothService] adapter=" + (root.adapterAddress || "none") +
                        " powered=" + root.powered + " devices=" + root.devices.length)
        }
    }

    // -------------------------------------------------------------------------
    // SCAN — 30s `bluetoothctl --timeout 30 scan on`, consumed incrementally
    // (P4.2: the card's scan toggle auto-stops after 30 s; cancelable)
    // -------------------------------------------------------------------------
    Process {   // unbounded-ok: user-triggered 30s scan stream, self-exits; consumed
            // incrementally each 1s tick (BoundedProcess buffers whole-output —
            // wrong shape for a live stream)
        id: scanProc
        command: ["bluetoothctl", "--timeout", "30", "scan", "on"]
        property string buffer: ""
        // T7.4: 256 KiB cap, drop oldest — a beacon-dense scan can outpace
        // the 1s consuming tick; unbounded growth would pin memory to exit.
        readonly property int bufferCap: 262144
        stdout: SplitParser { onRead: function(data) {
            scanProc.buffer += data + "\n"
            if (scanProc.buffer.length > scanProc.bufferCap)
                scanProc.buffer = scanProc.buffer.slice(-scanProc.bufferCap)
        } }
        onExited: function(code) {
            // Final parse of whatever arrived since the last tick (catches
            // the last RSSI updates), then the ONE paired/info refresh so
            // beacons + signal are current (O4: ticks don't refresh).
            root._parseScan(scanProc.buffer)
            scanProc.buffer = ""
            root._isScanProcActive = false
            root.scanning = false
            root.scanSecondsLeft = 0
            scanCountdown.stop()
            root._scanStoppedAt = Date.now()
            console.log("[BluetoothService] scan complete")
            root._rebuildDevices()
            root.refresh()
            root._onScanStateChanged()
        }
    }

    Timer {
        id: scanCountdown
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.scanSecondsLeft > 0) {
                root.scanSecondsLeft -= 1
                // Consume the scan stream incrementally (O4): the whole
                // buffer was re-parsed every second — O(n²) over the scan —
                // and each refresh() re-snapshotted the native model into a
                // NEW devices array, resetting the list's delegates mid-scan.
                // SplitParser delivers whole lines, so the buffer only grows
                // line-aligned; parse the new tail and rebuild once (beacons
                // + RSSI still show live). The native-model refresh waits
                // for scan end; property flips propagate via the per-device
                // watchers (H9), not this parser.
                root._parseScan(scanProc.buffer)
                scanProc.buffer = ""
                root._rebuildDevices()
            }
        }
    }

    function scanDevices() {
        if (!root.powered) {
            console.log("[BluetoothService] adapter offline — toggle power first")
            return
        }
        if (root.scanning) {
            console.log("[BluetoothService] scan already in progress")
            return
        }
        root._scanCache = ({})   // fresh scan → drop stale beacons
        scanProc.buffer = ""
        root._isScanProcActive = true
        root.scanning = true
        root.scanSecondsLeft = 30
        console.log("[BluetoothService] scanning for 30s...")
        scanProc.running = true
        scanCountdown.start()
    }

    // P4.2 card toggle: stop a running scan early (kills the child, settles
    // the model — the same path the natural timeout takes, minus the parse).
    function cancelScan() {
        if (!root.scanning) return
        scanCountdown.stop()
        root.scanSecondsLeft = 0
        scanProc.buffer = ""
        scanProc.running = false     // kills `bluetoothctl --timeout …`
        root._scanStoppedAt = Date.now()
        root.scanning = false
        root._rebuildDevices()
        root.refresh()
        console.log("[BluetoothService] scan cancelled")
    }

    // SCAN STREAM PARSER — populate _scanCache from `bluetoothctl scan on` output
    //   [NEW]/[CHG] Device <mac> <name>   → beacon alias
    //   [CHG] Device <mac> RSSI: -XX      → signal quality (0-100)
    // dBm→quality = clamp(2*(dbm+100)): -50→100, -75→50, -100→0.
    function _parseScan(raw) {
        var lines = (raw || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
            var ln = lines[i]
            if (ln.indexOf("[DEL]") !== -1) continue            // device removed — skip
            var dm = ln.match(/Device\s+([0-9A-Fa-f:]{17})/)
            if (!dm) continue
            var mac = dm[1]
            if (!root._scanCache[mac]) root._scanCache[mac] = { name: "", rssi: 0 }
            var rm = ln.match(/RSSI:\s*(-?\d+)/)
            if (rm) {
                var dbm = parseInt(rm[1])
                var q = 2 * (dbm + 100)
                root._scanCache[mac].rssi = (q < 0) ? 0 : (q > 100 ? 100 : q)
            } else {
                var nm = ln.match(/Device\s+[0-9A-Fa-f:]{17}\s+(.+)$/)
                if (nm && nm[1]) root._scanCache[mac].name = nm[1].trim()
            }
        }
    }

    // DEVICE MERGE — union _parsedDevs (paired/info) + _scanCache beacons,
    // overlay rssi, sort connected → paired → rssi-desc, reassign as a new
    // array (so change signals fire — same nested-var rule as NetworkService).
    function _rebuildDevices() {
        var byMac = {}
        var order = []
        for (var i = 0; i < root._parsedDevs.length; i++) {
            var d = root._parsedDevs[i]
            byMac[d.mac] = {
                mac: d.mac, name: d.name, alias: d.alias || "", icon: d.icon || "",
                connected: d.connected, paired: d.paired, trusted: d.trusted,
                battery: d.battery, rssi: 0
            }
            order.push(d.mac)
        }
        for (var mac in root._scanCache) {
            if (!Object.prototype.hasOwnProperty.call(root._scanCache, mac)) continue
            var s = root._scanCache[mac]
            if (byMac[mac]) {
                byMac[mac].rssi = s.rssi || 0
                if (s.name && !byMac[mac].name) byMac[mac].name = s.name
            } else {
                byMac[mac] = {
                    mac: mac, name: s.name || mac, alias: "", icon: "",
                    connected: false, paired: false, trusted: false,
                    battery: -1, rssi: s.rssi || 0
                }
                order.push(mac)
            }
        }
        var arr = []
        for (var k = 0; k < order.length; k++) arr.push(byMac[order[k]])
        arr.sort(function(a, b) {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.paired !== b.paired)       return a.paired ? -1 : 1
            return b.rssi - a.rssi
        })
        root.devices = arr
    }

    // =========================================================================
    // ACTIONS — serialized queue (`bt <mac>` = pair → trust → connect, in
    // order instead of racing on one Process)
    // =========================================================================
    // Power + disconnect stay NATIVE property writes (togglePower /
    // disconnectDevice above); the queue is for the verbs BlueZ has no
    // property for.

    BoundedProcess {   // bounded: queued one-shot verbs (pair/trust/connect/remove) (P8.1)
        id: actionProc
        // BlueZ verbs legitimately run long — pairing and first connects do
        // key exchange + profile setup, tens of seconds. The 5s default would
        // abort live pairings halfway.
        timeoutMs: 30000
        property string label: ""
        // verb/mac/attempt of the RUNNING action — onDone/onLimit attribute a
        // failure to the right mac (label is display-only).
        property string verb: ""
        property string mac: ""
        property int attempt: 0
        // Claimed by the auto-connect hooks: failures stay out of the GUI's
        // FAILED state and do not schedule page-timeout retries.
        property bool isAuto: false
        // A timeout/overflow kill suppresses onDone — without draining here
        // _busy would stay true forever and every later pair/connect/remove
        // from BOTH UIs (popup + settings) would silently no-op (wedged queue).
        onLimit: function (reason) {
            console.log("[BluetoothService] " + actionProc.label + " aborted (" + reason + ")")
            if (!actionProc.isAuto && actionProc.verb === "connect" && !root._isConnected(actionProc.mac)
                    && !root._hasQueuedOverride(actionProc.mac))
                root.connectFailedTo = actionProc.mac
            root._drainQueue()
        }
        onDone: function (out, err, code) {
            if (code === 0) {
                console.log("[BluetoothService] " + actionProc.label + " ok")
                // Clear here too (not just via _collectDevices' connected-flip):
                // BlueZ can mark the device connected around process exit, so
                // the watcher alone leaves a sub-second stale "failed" render.
                // Match the mac — a success elsewhere must not erase another
                // device's truthful FAILED state.
                if (actionProc.verb === "connect" && root.connectFailedTo === actionProc.mac)
                    root.connectFailedTo = ""
            } else {
                var detail = (out + err).trim()
                console.log("[BluetoothService] " + actionProc.label +
                             " failed (exit " + code + "): " + detail)
                // Single automatic retry on BR/EDR page timeout: kernels without
                // hci_write_page_timeout_sync stay stuck at the 5.12 s controller
                // default, so a slow-waking speaker needs a second page attempt.
                if (ConnectLogic.shouldRetryConnect(actionProc.verb, detail,
                                                    actionProc.attempt, root._maxConnectRetries)
                        && !actionProc.isAuto
                        && root.powered
                        && !root._isConnected(actionProc.mac)
                        && !root._hasQueuedOverride(actionProc.mac)) {
                    root._scheduleConnectRetry(actionProc.mac, actionProc.attempt + 1)
                    return
                }
                // Surface connect failures (br-connection-page-timeout on a
                // standby speaker looks like a silent no-op otherwise) — the
                // popup's PAIRED rows and the settings rows read this.
                if (!actionProc.isAuto && actionProc.verb === "connect" && !root._isConnected(actionProc.mac)
                        && !root._hasQueuedOverride(actionProc.mac))
                    root.connectFailedTo = actionProc.mac
            }
            root._drainQueue()
        }
    }

    readonly property int _maxConnectRetries: 1
    readonly property int _connectRetryDelayMs: 1500
    readonly property int _scanQuietMs: 350
    readonly property int _scanStopCeilingMs: 1500

    property bool _isScanProcActive: false
    property double _scanStoppedAt: 0
    property bool _isWaitingScanStop: false

    // Wait for scan teardown + a short radio quiet window before paging
    // (Realtek RTL8922AE returns br-connection-page-timeout if Connect races
    // inquiry cancel). Capped at _scanStopCeilingMs so an external scanner
    // (e.g. blueman) can never deadlock the action queue.
    Timer {
        id: scanSettleTimer
        repeat: false
        onTriggered: {
            var wasWaitingStop = root._isWaitingScanStop
            root._isWaitingScanStop = false
            if (!scanProc.running) root._isScanProcActive = false
            if (root._queue.length > 0) {
                var head = root._queue[0]
                // If a new scan started (or stopped) during the quiet window,
                // cancel our own scan and re-settle (bounded to 2 passes so
                // spamming scan can never starve the queue).
                if (!wasWaitingStop && (head.settlePasses || 0) < 2) {
                    var quiet = ConnectLogic.radioQuietRemainingMs(
                        Date.now(), root._scanStoppedAt, root._scanQuietMs)
                    if (root.scanning || quiet > 0) {
                        head.settlePasses = (head.settlePasses || 0) + 1
                        if (root.scanning) root.cancelScan()
                        root._armScanSettle()
                        return
                    }
                }
                head.isSettled = true
            }
            root._drainQueue()
        }
    }

    // Backoff before the single automatic retry after br-connection-page-timeout.
    Timer {
        id: connectRetryTimer
        interval: root._connectRetryDelayMs
        repeat: false
        property string mac: ""
        property int nextAttempt: 0
        onTriggered: {
            var m = connectRetryTimer.mac
            var a = connectRetryTimer.nextAttempt
            connectRetryTimer.mac = ""
            connectRetryTimer.nextAttempt = 0
            if (!m) { root._drainQueue(); return }
            if (!root.powered || root._isConnected(m)
                    || root._hasQueuedOverride(m) || root._hasPendingConnect(m)) {
                root._drainQueue()
                return
            }
            console.log("[BluetoothService] retrying connect " + m +
                        " (attempt " + (a + 1) + "/" + (root._maxConnectRetries + 1) + ")")
            root._queue.push({ verb: "connect", mac: m, attempt: a, isSettled: false, settlePasses: 0 })
            root._drainQueue()
        }
    }

    // Deferred startup claim (see _collectDevices): interval 0 runs after the
    // current signal/queue stack unwinds, so _collectDevices never re-enters
    // _drainQueue.
    Timer {
        id: autoConnectTimer
        interval: 0
        repeat: false
        onTriggered: root._autoConnectTrustedAudio()
    }

    // Bounded paging for a trusted audio device that dropped off a live link
    // (or was absent at login). One attempt per interval; the queue's own
    // settle/drain keeps it serialized with scans and user clicks.
    Timer {
        id: wakeTimer
        interval: root._wakeIntervalMs
        repeat: true
        onTriggered: {
            const mac = root._wakeMac
            if (!mac) { wakeTimer.stop(); return }
            if (!root.powered || !ConnectLogic.wakeWindowOpen(Date.now(), root._wakeUntil)) {
                console.log("[BluetoothService] wake window closed for " + mac)
                root._stopWake(mac)
                return
            }
            if (root._isConnected(mac)) { root._stopWake(mac); return }
            // A background page must not tear down a discovery scan the user
            // started (the queue would cancelScan() for it). Next tick retries.
            if (root.scanning) return
            if (root._hasPendingConnect(mac) || root._hasQueuedOverride(mac)) return
            console.log("[BluetoothService] wake retry " + mac)
            root._enqueue("connect", mac, true)
        }
    }

    // internal action queue (in-place mutation is fine; not signal-bound)
    property var _queue: []
    property bool _busy: false

    function _radioDiscovering() {
        return root.scanning || root._isScanProcActive || scanProc.running
            || !!(root.adapter && root.adapter.discovering)
    }

    function _armScanSettle() {
        if (root._radioDiscovering()) {
            root._isWaitingScanStop = true
            scanSettleTimer.interval = root._scanStopCeilingMs
            scanSettleTimer.restart()
            return
        }
        var quiet = ConnectLogic.radioQuietRemainingMs(Date.now(), root._scanStoppedAt, root._scanQuietMs)
        if (quiet <= 0) {
            if (root._queue.length > 0) root._queue[0].isSettled = true
            root._drainQueue()
            return
        }
        root._isWaitingScanStop = false
        scanSettleTimer.interval = quiet
        scanSettleTimer.restart()
    }

    function _onScanStateChanged() {
        if (!scanSettleTimer.running || !root._isWaitingScanStop) return
        if (root._radioDiscovering()) return
        root._isWaitingScanStop = false
        var quiet = ConnectLogic.radioQuietRemainingMs(Date.now(), root._scanStoppedAt, root._scanQuietMs)
        if (quiet <= 0) {
            scanSettleTimer.stop()
            if (root._queue.length > 0) root._queue[0].isSettled = true
            root._drainQueue()
            return
        }
        scanSettleTimer.interval = quiet
        scanSettleTimer.restart()
    }

    function _scheduleConnectRetry(mac, nextAttempt) {
        console.log("[BluetoothService] page timeout for " + mac +
                    " — retrying in " + (root._connectRetryDelayMs / 1000) + "s")
        connectRetryTimer.mac = mac
        connectRetryTimer.nextAttempt = nextAttempt
        connectRetryTimer.restart()
    }

    function _cancelConnectRetry(drain) {
        if (!connectRetryTimer.running) return
        connectRetryTimer.stop()
        connectRetryTimer.mac = ""
        connectRetryTimer.nextAttempt = 0
        if (drain && !actionProc.running && !scanSettleTimer.running)
            root._drainQueue()
    }

    function _hasQueuedOverride(mac) {
        for (var i = 0; i < root._queue.length; i++) {
            var q = root._queue[i]
            if (q.mac === mac && (q.verb === "disconnect" || q.verb === "remove"))
                return true
        }
        return false
    }

    function _hasPendingConnect(mac) {
        if (actionProc.running && actionProc.verb === "connect" && actionProc.mac === mac)
            return true
        if (connectRetryTimer.running && connectRetryTimer.mac === mac)
            return true
        for (var i = 0; i < root._queue.length; i++) {
            var q = root._queue[i]
            if (q.mac === mac && q.verb === "connect") return true
        }
        return false
    }

    // Explicit disconnect wins over anything already queued: FIFO would run a
    // pending Connect() after the disconnect and silently undo the user, and
    // the resulting link-up would then clear the wake block.
    function _dropQueuedConnect(mac) {
        root._queue = root._queue.filter(function(q) {
            return !(q.mac === mac && q.verb === "connect")
        })
    }

    function _enqueue(verb, mac, isAuto) {
        // One Connect() per mac at a time: a link-up claim and the wake timer
        // (or a duplicate property flip) can land in the same tick, and racing
        // bluetoothctl connects answer br-connection-busy and can tear down the
        // fresh ACL.
        if (verb === "connect" && root._hasPendingConnect(mac)) return
        root._queue.push({ verb: verb, mac: mac, attempt: 0, isSettled: false,
                           settlePasses: 0, isAuto: !!isAuto })
        if (!root._busy) root._drainQueue()
    }

    function _drainQueue() {
        if (root._queue.length === 0) {
            root._busy = false
            root.pairingTo = ""
            root.connectingTo = ""
            root.refresh()
            return
        }
        var head = root._queue[0]
        var quiet = ConnectLogic.radioQuietRemainingMs(Date.now(), root._scanStoppedAt, root._scanQuietMs)
        if (ConnectLogic.needsRadioSettle(head.verb, root._radioDiscovering(), quiet, !!head.isSettled)) {
            if (root.scanning) root.cancelScan()
            root._busy = true
            root.connectingTo = (head.verb === "connect") ? head.mac : ""
            root._armScanSettle()
            return
        }
        root._busy = true
        var next = root._queue.shift()
        root.connectingTo = (next.verb === "connect") ? next.mac : ""
        actionProc.label = next.verb + " " + next.mac
        actionProc.verb = next.verb
        actionProc.mac = next.mac
        actionProc.attempt = next.attempt || 0
        actionProc.isAuto = !!next.isAuto
        actionProc.command = ["bluetoothctl", next.verb, next.mac]
        actionProc.run()
    }

    function pair(mac) {
        if (root._wakeBlockedMac === mac) root._wakeBlockedMac = ""
        // A fresh pairing starts a fresh absence state (covers devices the
        // speaker itself forgot, where our remove() never ran).
        delete root._wakeArmedMacs[mac]
        // Paging during the adapter's own inquiry scan fails the whole verb
        // with br-connection-page-timeout (the radio interleaves inquiry and
        // paging badly on this controller class). The popup's rows stay
        // clickable during a scan by design, so any queued PAIR/CONNECT must
        // first yield the radio. cancelScan() is a no-op when idle.
        if (root.scanning) root.cancelScan()
        root.pairingTo = mac
        console.log("[BluetoothService] pair " + mac)
        root._enqueue("pair", mac)
        root._enqueue("trust", mac)
        root._enqueue("connect", mac)
        if (connectRetryTimer.running && connectRetryTimer.mac === mac)
            root._cancelConnectRetry(true)
    }
    function trust(mac)      { root._enqueue("trust", mac) }
    function connect(mac) {
        if (root._wakeBlockedMac === mac) root._wakeBlockedMac = ""   // user intent overrides
        // Same radio conflict as pair(): a live scan must not overlap the
        // page attempt ("clicks survive live scans" in the popup rows).
        if (root.scanning) root.cancelScan()
        if (root.connectFailedTo === mac) root.connectFailedTo = ""   // retry begins
        if (root._hasPendingConnect(mac)) return
        if (!root._busy) root.connectingTo = mac
        root._enqueue("connect", mac)
    }
    function disconnect(mac) {
        root._wakeBlockedMac = mac
        root._stopWake(mac)
        root._dropQueuedConnect(mac)
        root._enqueue("disconnect", mac)
        if (connectRetryTimer.running && connectRetryTimer.mac === mac)
            root._cancelConnectRetry(true)
    }
    function remove(mac) {
        console.log("[BluetoothService] removing " + mac)
        root._wakeBlockedMac = mac
        root._stopWake(mac)
        root._dropQueuedConnect(mac)
        // Forget also resets the absence state: if this mac is re-paired while
        // the speaker is off, its failure must be able to open a wake window.
        delete root._wakeArmedMacs[mac]
        // Forget wipes the slate — a stale failure must not surface as FAILED
        // if this mac is later re-paired.
        if (root.connectFailedTo === mac) root.connectFailedTo = ""
        root._enqueue("remove", mac)
        if (connectRetryTimer.running && connectRetryTimer.mac === mac)
            root._cancelConnectRetry(true)
    }

    // Registry enumeration is async — settle/hotplug visibility in the journal.
    // Gated: both signals fire on every per-device property flip, so these two
    // lines alone were among the largest sources of journal noise (~35k lines).
    onAdapterChanged: if (Config.DebugConfig.debugService)
        console.log("[BluetoothService] adapter now: " +
            (adapter ? adapter.name + " enabled=" + adapter.enabled : "none"))
    onDevicesChanged: if (Config.DebugConfig.debugService)
        console.log("[BluetoothService] devices now " +
            devices.length + " connected=" + deviceCount +
            " batteries=" + JSON.stringify(deviceBatteries))
}
