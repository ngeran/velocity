// =============================================================================
// settings/services/ThemeService.qml
// Core Architectural State Machine Engine
// =============================================================================
//
// THEME SOURCES (5) — which apply path emits each:
//   "preset"  — applyPreset()                 (a curated palette from ThemePresets)
//   "stylix"  — stylixSeedLoader              (Stylix cold-boot seed, build-time)
//   "matugen" — matugenRunner                 (runtime wallpaper → Material-You, instant)
//   "manual"  — applyManualOverride()         (per-token hex edits)
//   "custom"  — applyCustomTheme()            (a user-saved palette)
//
// HYBRID PALETTE ARCHITECTURE
//   Stylix = the cold-boot seed (build-time base16 from wallpaper.jpg →
//     stylix-palette.json). Loaded once at boot if no live theme is chosen.
//   matugen = the runtime generator (`matugen image <live-wallpaper> --json hex`),
//     producing a Material-You palette instantly with NO rebuild. This is what
//     makes "custom palette from the active wallpaper" instant.
//   They never fight: once a non-stylix source is active, loadStylixSeed()'s
//   clobber-guard skips the seed on later boots.
//
// INVARIANT: ThemeService is the SOLE writer that pre-clamps (clampOLED runs
//   before every applyTheme + every colors.json write). ThemeConfig therefore
//   does NOT re-clamp on intake. The bar (separate process) keeps its own
//   clamp as defense against external writers.
//
// SAVED-THEME STORE (S14b) — ~/.config/quickshell/custom-themes.json is a
//   LIVE file: an editor, git or a script may write it while this runs. The
//   list in memory is therefore never a snapshot. Nothing is looked up in,
//   or written from, a list older than the file: each batch of edits — and
//   each lookup that starts one — first takes a look at the file (a FileView
//   read by path, zero forks); when its bytes are new, the bounded loader
//   re-reads it and the edit is applied to the list as it is ON DISK, then
//   written tmp + mv. A theme added on disk is applicable by name at once
//   and survives the next save / delete / clone / import. The sequencing and
//   the merge rules are pure functions in ../lib/theme-store.mjs
//   (node-tested); this file only runs the steps they answer with.
// =============================================================================

pragma Singleton
import QtQuick
import Qt.labs.platform
import Quickshell.Io
import "../config" as Config
import "../lib/theme-core.mjs" as ThemeCore
import "../lib/theme-sync.mjs" as ThemeSync
import "../lib/theme-port.mjs" as ThemePort
import "../lib/theme-store.mjs" as Store

Item {
    id: themeService

    // =========================================================================
    // EXPOSED PUBLIC API STATE
    // =========================================================================
    readonly property string currentThemeName:   Config.ThemeConfig.metadata.name
    readonly property string currentThemeSource: Config.ThemeConfig.metadata.source
    readonly property bool   isOledClampActive:  Config.ThemeConfig.metadata.oledClamp

    property bool isRegenerating:    false
    property bool pendingOLEDClamp:  false

    // Regeneration error state for visible error reporting in the UI
    property string regenError:  ""    // Human-readable error message
    property bool   regenFailed: false // True if last operation failed

    // If matugen fails, fall back to the old Stylix rebuild path instead of
    // surfacing an error. Default OFF: surface errors so problems are visible.
    property bool fallbackToRebuild: false

    // StandardPaths.writableLocation() returns a QUrl ("file:///home/nikos") in
    // this Qt build. Concatenation coerces it to a string first, then we strip
    // the "file://" scheme. Routing every write through this real path fixes
    // the bug where theme writes landed in literal "file:" dirs.
    readonly property string homeDir: ("" + StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace("file://", "")

    // Curated matrix representation for legacy interface alignment
    readonly property var curatedThemes: [
        "OLED Pure Black",
        "Catppuccin Mocha",
        "Tokyo Night"
    ]

    // =========================================================================
    // PRESET PALETTE REFERENCE — reads from ThemePresets (SSOT)
    // =========================================================================
    readonly property var presetPalettes: Config.ThemePresets.palettes

    // =========================================================================
    // CUSTOM SCHEMES — user-saved palettes (uncapped since P5.4 — the Themes
    // page's grid scrolls), persisted to ~/.config/quickshell/custom-themes.json
    // so they survive reboot.
    // =========================================================================
    property var customThemes: []
    readonly property string customThemesPath: themeService.homeDir + "/.config/quickshell/custom-themes.json"

    Component.onCompleted: {
        themeService.loadCustomThemes();
        themeService.loadStylixSeed();
        themeService.optionalToolProbe.run();
    }

    // =========================================================================
    // SCHEMA — token keys + default seed (canonical source, shared with
    // settings/config/ThemeConfig.qml + essentials.nix). Live color VALUES
    // still flow only through ThemeConfig; this is keys + the default bundle.
    // =========================================================================
    readonly property var defaultBundle: Config.ThemeSchema.defaults

    // ── theme core (DU2/DU3): the implementations live in shared/theme-core.mjs
    // (synced to settings/lib + bar/lib, node-tested) — these shims keep the
    // QML call sites stable. clampOLED stays THE single clamp in this process:
    // all apply paths still route through it, only the math is shared.
    // Relative luminance (0..1, sRGB) of a "#rrggbb" string; invalid → 0.
    function luminance(hex) {
        return ThemeCore.luminance(hex)
    }

    // Canonical 16-token bundle from a raw/partial color object.
    function normalizeBundle(raw) {
        return ThemeCore.normalizeBundle(raw, themeService.defaultBundle)
    }

    /**
     * Single OLED Clamp Function — forces surface tokens to pure black.
     * The ONLY clamp in the settings process. All apply paths route through it.
     */
    function clampOLED(bundle, clamp) {
        return ThemeCore.clampOLED(bundle, clamp, themeService.defaultBundle)
    }

    // =========================================================================
    // ATOMIC I/O HELPERS
    // -------------------------------------------------------------------------
    // _runSh       — one-shot `sh -c` Process; logs failures (no silent errors).
    // _atomicWrite — write to <dir>/.tmp.$$ then mv. Readers (bar FileView,
    //   nvim dofile, rofi) never see a half-written file. Payload and paths
    //   travel as POSITIONAL ARGS (B7): no quoting of interpolated content or
    //   paths — even odd paths are safe. The tmp name is built inside the
    //   shell so $$ still expands (PID-unique tmp file).
    // =========================================================================
    function _runSh(script, label, onDone, args) {
        var p = Qt.createQmlObject('import Quickshell.Io; Process { stderr: SplitParser {} }', themeService);
        // POSIX argv layout: `sh -c SCRIPT NAME a1 a2…` → $0=NAME, $1=a1…
        // The "sh" placeholder is REQUIRED when args follow (B7 regression:
        // without it $1 consumed the first arg and $n shifted left by one).
        p.command = args ? ["sh", "-c", script, "sh"].concat(args) : ["sh", "-c", script];
        var errBuf = "";
        p.stderr.onRead.connect(function(data) { errBuf += data + "\n" });
        p.onExited.connect(function(code) {
            if (code !== 0) {
                var msg = (label || "shell") + " failed (exit " + code + ")";
                console.error("[ThemeService] " + msg);
                console.error("[ThemeService] cmd:", JSON.stringify(p.command));
                if (String(errBuf).trim().length > 0)
                    console.error("[ThemeService] stderr:", String(errBuf).trim());
                CommandService.pushLog("[ThemeService] " + msg, "error");
            }
            if (onDone) onDone(code === 0);   // before destroy: receiver still valid
            p.destroy();  // free the one-shot wrapper (was leaked per write)
        });
        p.running = true;
        return p;
    }

    // Last payload written per path. Re-applying the same palette (OLED toggle,
    // re-clicking the active theme, a seed reload) must not rewrite every app
    // file: identical bytes are skipped before spawning a process. A failed
    // write clears its entry so the next apply retries. Trade-off: the map
    // trusts memory, not disk — a file deleted/changed OUTSIDE ThemeService
    // (HM switch, ghostty .bak restore) is not healed by a same-palette
    // re-apply; the next real palette change rewrites it. Existence-probing
    // each skip was rejected: it re-adds the per-apply process forks this
    // guard exists to remove.
    property var _lastWritten: ({})
    // Same idempotence for ghostty: its write is in-place (inode-preserving)
    // and validates the config twice, so re-applying an identical block is the
    // most expensive no-op in the sync set.
    property string _lastGhosttyBlock: ""
    // Same idempotence for the btop.conf sed edit — it routes through _runSh
    // (no _atomicWrite guard), so without this it rewrites on every apply.
    // The line derives from the fixed "velocity" theme name, not the palette,
    // so a single memo suffices. Same memory-not-disk trade-off as above.
    property string _lastBtopConfLine: ""

    function _atomicWrite(path, content, onDone) {
        var text = String(content);
        if (themeService._lastWritten[path] === text) {
            if (onDone) onDone(true);
            return;
        }
        themeService._lastWritten[path] = text;
        var dir = path.substring(0, path.lastIndexOf("/"));
        themeService._runSh(
            'mkdir -p "$1" && tmp="$1/.tmp.$$" && printf \'%s\' "$2" > "$tmp" && mv -f "$tmp" "$3"',
            "write " + path,
            function(ok) {
                if (!ok && themeService._lastWritten[path] === text)
                    themeService._lastWritten[path] = "";
                if (onDone) onDone(ok);
            },
            [dir, text, path]);
    }

    /**
     * Writes the theme bundle to ~/.cache/theme/colors.json (bar sync channel).
     * Atomic, consolidated helper for all apply paths.
     *
     * On completion it nudges the bar over IPC: cross-process file watches can
     * miss atomic-rename inode swaps (the bar keeps its inotify watch + 2s
     * poll as fallback), so the push makes theme swaps land in ~0ms. Fire-and-
     * forget with ryoku's 10×150ms retry — a bar mid-hot-reload drops early
     * calls; the poll backstop still covers total failure.
     */
    function _writeColorsJson(bundle, metadata) {
        var colorsJsonPath = themeService.homeDir + "/.cache/theme/colors.json";
        themeService._atomicWrite(colorsJsonPath, JSON.stringify({ colors: bundle, metadata: metadata }), function(ok) {
            if (!ok) return;
            var nudge = "n=0; until qs -c bar ipc call theme reload 2>&1 | grep -q ok; do " +
                        "n=$((n+1)); [ $n -ge 10 ] && exit 1; sleep 0.15; done";
            themeService._runSh(nudge, "bar theme nudge");
        });
    }

    /**
     * Re-apply the current theme with new OLED clamp state (public toggle API).
     */
    function setOledClamp(clamp) {
        if (Config.DebugConfig.debugTheme) console.log("=== setOledClamp CALLED ===", clamp)
        var currentName = Config.ThemeConfig.metadata.name || "OLED Pure Black";
        var currentSource = Config.ThemeConfig.metadata.source || "preset";

        if (currentSource === "preset") {
            themeService.applyPreset(currentName, clamp);
        } else if (currentSource === "stylix" || currentSource === "matugen" || currentSource === "custom" || currentSource === "manual") {
            // Re-clamp the CURRENT palette in place. Do NOT reload the seed —
            // its hardcoded oledClamp:false would revert this toggle ~1s later,
            // and reloading would discard a custom/manual/matugen palette.
            var bundle = themeService.normalizeBundle(Config.ThemeConfig.colors);
            themeService.clampOLED(bundle, clamp);
            // The clamped colours are the new baseline.
            themeService._clearManualHistory();
            Config.ThemeConfig.applyTheme({
                colors: bundle,
                metadata: {
                    name: Config.ThemeConfig.metadata.name,
                    source: currentSource,
                    applied: new Date().toISOString(),
                    oledClamp: clamp,
                    matugenEnabled: Config.ThemeConfig.metadata.matugenEnabled
                }
            }, true);
            themeService._writeColorsJson(bundle, Config.ThemeConfig.metadata);
            themeService.syncToExternalApps(bundle);
            themeService.cancelPreview();
        } else {
            if (Config.DebugConfig.debugTheme) console.warn("[setOledClamp] Unknown source:", currentSource, "- falling back to OLED Pure Black")
            themeService.applyPreset("OLED Pure Black", clamp);
        }
    }

    // =========================================================================
    // HOVER PREVIEW (P5.4) — blend-only theme preview through the ThemeConfig
    // cross-fade. Commits NOTHING: no metadata stamp, no colors.json write,
    // no external-app sync. previewTheme(palette) fades to the palette AS IT
    // WOULD BE APPLIED (normalize + live OLED clamp); endPreview() fades back
    // to the committed palette. Clicking a card runs the real apply path —
    // which lands on the already-previewed bundle without a second fade
    // (_setColors' palettesEqual guard) — and CANCELS the preview (see
    // cancelPreview: the card is still hovered after its click, so the exit
    // must not "restore" the replaced palette back over the applied one).
    // =========================================================================
    property bool previewActive: false
    property var _committedColors: null

    function previewTheme(palette) {
        if (!palette) return
        if (!themeService.previewActive) {
            themeService._committedColors = Config.ThemeConfig.colors
            themeService.previewActive = true
        }
        var bundle = themeService.normalizeBundle(palette)
        themeService.clampOLED(bundle, themeService.isOledClampActive)
        Config.ThemeConfig.previewColors(bundle)
    }

    // Disarm the hover preview WITHOUT touching colors. Every real apply
    // (preset / custom / manual / matugen / stylix) runs through here: the
    // snapshot _committedColors captured at hover-enter points at the palette
    // the apply just REPLACED, and the card stays hovered after its own click
    // — endPreview() on mouse-leave would then fade the applied theme back
    // out (metadata kept the new name, colors showed the old theme).
    // Reads-mutate-writes (applyManualOverride, saveCustomTheme, export,
    // openPicker) go the OTHER way: endPreview() FIRST, so they read the
    // committed palette and never a hovered or mid-fade blend.
    function cancelPreview() {
        themeService.previewActive = false
        themeService._committedColors = null
    }

    function endPreview() {
        if (!themeService.previewActive) return
        themeService.previewActive = false
        if (themeService._committedColors)
            Config.ThemeConfig.previewColors(themeService._committedColors)
        themeService._committedColors = null
    }

    /**
     * Apply a curated preset palette (instant in-process recolor + cache write).
     */
    function applyPreset(presetName, applyOLEDClamp) {
        if (Config.DebugConfig.debugTheme) console.log("=== applyPreset CALLED ===", presetName)
        themeService.isRegenerating = true;

        var palette = themeService.presetPalettes[presetName];
        if (!palette) {
            themeService.isRegenerating = false;
            console.warn("[applyPreset] unknown preset:", presetName);
            return;
        }

        var bundle = themeService.normalizeBundle(palette);
        themeService.clampOLED(bundle, applyOLEDClamp);

        var meta = {
            name: presetName,
            source: "preset",
            applied: new Date().toISOString(),
            oledClamp: applyOLEDClamp ? true : false,
            matugenEnabled: false
        };
        themeService._clearManualHistory();
        Config.ThemeConfig.applyTheme({ colors: bundle, metadata: meta }, true);
        themeService._writeColorsJson(bundle, meta);
        themeService.syncToExternalApps(bundle);
        themeService.cancelPreview();

        themeService.isRegenerating = false;
    }

    // =========================================================================
    // RUNTIME PALETTE — matugen (instant wallpaper → Material-You, no rebuild)
    // =========================================================================
    // matugen emits { base16, colors: {<name>: {dark/default/light:{color}}} }.
    // We use the `colors` (Material-You) block — the base16 block is a tonal
    // ramp (base08 "red" is dark teal here), not semantically meaningful.
    // `--prefer darkness` picks the darkest dominant color (deterministic,
    // non-interactive). `-m dark` selects the dark scheme.
    property var matugenRunner: BoundedProcess {   // bounded: one-shot matugen palette run (P8.1)
        id: matugenProc
        property string pendingWallpaper: ""
        command: []
        timeoutMs: 20000             // dominant-color extract + palette emit; the 60s flag watchdog stays
        onDone: function (out, err, code) {
            themeService.isRegenerating = false;
            var path = matugenProc.pendingWallpaper;
            if (code === 0 && out.length > 0) {
                try {
                    var parsed = JSON.parse(out.trim());
                    var bundle = themeService._matugenSchemeToBundle(parsed);
                    var liveClamp = Config.ThemeConfig.metadata.oledClamp;
                    themeService.clampOLED(bundle, liveClamp);
                    var meta = {
                        name: "Matugen (" + (path.split("/").pop() || "wallpaper") + ")",
                        source: "matugen",
                        applied: new Date().toISOString(),
                        oledClamp: liveClamp,
                        matugenEnabled: true
                    };
                    themeService._clearManualHistory();
                    Config.ThemeConfig.applyTheme({ colors: bundle, metadata: meta }, true);
                    themeService._writeColorsJson(bundle, meta);
                    themeService.syncToExternalApps(bundle);
                    themeService.cancelPreview();
                    themeService.regenFailed = false;
                    themeService.regenError = "";
                    console.log("[ThemeService] matugen palette applied for", path);
                } catch (e) {
                    console.error("[ThemeService] matugen parse failed:", e);
                    themeService._matugenFallback(path, "matugen output unreadable: " + e);
                }
            } else {
                console.error("[ThemeService] matugen exited", code);
                themeService._matugenFallback(path, "matugen failed (exit " + code + ")");
            }
            // Re-arm: run the newest wallpaper requested mid-run, if any.
            if (themeService._pendingMatugenPath !== "") {
                var next = themeService._pendingMatugenPath
                themeService._pendingMatugenPath = ""
                themeService.applyDynamicTheme(next)
            }
        }
        onLimit: function (reason) {
            themeService.isRegenerating = false;
            themeService._matugenFallback(matugenProc.pendingWallpaper, "matugen " + reason);
        }
    }

    // Map matugen Material-You `colors` block → 16-token schema (dark variants).
    // MY has no success/warning/info semantic colors → fall back to defaultBundle.
    // (I8: mapping in ../lib/theme-sync.mjs, node-tested incl. the fallbacks.)
    function _matugenSchemeToBundle(parsed) {
        return ThemeSync.matugenSchemeToBundle(parsed, themeService.defaultBundle)
    }

    // matugen failure → either rebuild fallback (opt-in) or surfaced error.
    function _matugenFallback(path, reason) {
        if (themeService.fallbackToRebuild) {
            console.warn("[ThemeService] matugen failed → falling back to rebuild:", reason);
            themeService.applyDynamicThemeViaRebuild(path);
        } else {
            themeService.regenError = reason;
            themeService.regenFailed = true;
        }
    }

    /**
     * Generate a palette from the ACTIVE wallpaper via matugen (instant, no
     * rebuild). wallpaperPath comes from WallpaperService.currentWallpaper.
     * The OLED-clamp param is honoured via the live clamp state (matugen's
     * surfaces get clamped like any other source).
     */
    function applyDynamicTheme(wallpaperPath, thumbPath) {
        if (Config.DebugConfig.debugTheme) console.log("=== applyDynamicTheme (matugen) CALLED ===", wallpaperPath)

        var actualPath = wallpaperPath || Config.SharedState.wallpaperPath
        if (!actualPath || actualPath === "") {
            themeService.regenError = "No wallpaper selected — set a wallpaper in the Wallpaper tab first"
            themeService.regenFailed = true
            return;
        }

        if (themeService.isRegenerating) {
            // COALESCE (latest-wins): a matugen run takes ~1-2 s; clicking
            // through wallpapers faster than that used to DROP the final
            // choice (the old skip). Keep only the newest path and run it
            // from matugenProc.onDone when the current run lands.
            if (Config.DebugConfig.debugTheme) console.log("[applyDynamicTheme] regenerating — deferring", actualPath)
            themeService._pendingMatugenPath = actualPath
            return;
        }

        themeService.regenError = ""
        themeService.regenFailed = false
        themeService.isRegenerating = true;
        rebuildTimeout.restart();

        var cleanPath = actualPath.startsWith("file://") ? actualPath.substring(7) : actualPath;
        matugenProc.pendingWallpaper = cleanPath;
        // Dominant-color pre-step (P5.3): matugen 4.x picks the source color
        // from an image with an INTERACTIVE picker ("IO error: not a
        // terminal" headless — the bar has no TTY ever), so we extract the
        // dominant color ourselves and drive `matugen color hex <dom>` (same
        // Material-You output, same downstream parser). The caller passes
        // the cached thumb when one exists (P5.8 — no 4K re-decode per
        // rotation); NO services import here: WallpaperService→ThemeService
        // is already a cycle, the thumb rides the call instead.
        var src = (thumbPath && thumbPath.length > 0) ? thumbPath : cleanPath
        var srcPath = src.startsWith("file://") ? src.substring(7) : src
        _dominantProc.pendingWallpaper = cleanPath
        _dominantProc.command = ["sh", "-c",
                                 'exec ffmpeg -nostdin -loglevel error -i "$1" ' +
                                 '-vf scale=16:16 -f rawvideo -pix_fmt rgb24 pipe:1 ' +
                                 '| od -An -v -tx1',
                                 "sh", srcPath]
        _dominantProc.running = true
    }

    // 16×16 rawvideo dump | od -tx1 → dominantHexFromRgbBytes (lib, node-
    // tested; it strips od's whitespace) → `matugen color hex`. Text, not
    // bytes: Quickshell 0.3.0 has NO HexParser (only SplitParser), so the
    // binary→hex conversion happens in the pipeline. matugenProc's onExited
    // (parse + clamp + write + sync) is unchanged — `color` emits the same
    // JSON as `image` did.
    BoundedProcess {
        id: _dominantProc
        timeoutMs: 15000
        maxBytes: 65536
        property string pendingWallpaper: ""
        onDone: function(out, err, code) {
            var dom = ThemeSync.dominantHexFromRgbBytes(out)
            var path = _dominantProc.pendingWallpaper
            if (code !== 0 || dom === "") {
                console.error("[ThemeService] dominant color extraction failed for", path)
                themeService.isRegenerating = false
                themeService._matugenFallback(path, "dominant color extraction failed")
                return
            }
            matugenProc.pendingWallpaper = path
            matugenProc.buffer = ""
            matugenProc.command = ["matugen", "color", "hex", dom, "-m", "dark", "-j", "hex"]
            matugenProc.run()
        }
    }

    // Latest wallpaper requested while a matugen run was in flight (see the
    // coalesce note above); emptied by matugenProc.onDone's re-arm.
    property string _pendingMatugenPath: ""

    // =========================================================================
    // REBUILD FALLBACK — the old Stylix-rebuild path (kept for when matugen is
    // unavailable/broken and fallbackToRebuild is on). Copies the wallpaper
    // into the flake tree and rebuilds; Stylix regenerates the seed.
    // =========================================================================
    property var rebuildRunner: BoundedProcess {   // bounded: one-shot pkexec wallpaper apply (P8.1)
        id: rebuilder
        command: []
        timeoutMs: 1800000           // a real rebuild runs minutes — bounded, not rushed
        onDone: function (out, err, code) {
            console.log("[ThemeService] Rebuild output:", out.trim());
            themeService.isRegenerating = false;
            if (code === 0) {
                themeService.regenFailed = false;
                themeService.regenError = "";
                console.log("[ThemeService] Rebuild succeeded — applying new Stylix seed");
                themeService.applyStylixSeedNow();
            } else {
                console.error("[ThemeService] Rebuild failed with exit code:", code);
                themeService.regenError = "Rebuild failed (exit code " + code + ")";
                themeService.regenFailed = true;
            }
        }
        onLimit: function (reason) {
            themeService.isRegenerating = false;
            themeService.regenError = "Rebuild " + reason + " — aborted";
            themeService.regenFailed = true;
        }
    }

    function applyDynamicThemeViaRebuild(wallpaperPath) {
        var cleanPath = (wallpaperPath || "").startsWith("file://") ? wallpaperPath.substring(7) : (wallpaperPath || "");
        if (!cleanPath) return;
        themeService.isRegenerating = true;
        rebuildTimeout.restart();
        rebuilder.command = ["pkexec", "/run/current-system/sw/bin/qs-apply-wallpaper", cleanPath];
        rebuilder.run();
    }

    // Safety timeout: clear isRegenerating after 60s if generation hangs.
    Timer {
        id: rebuildTimeout
        interval: 60000
        running: false
        repeat: false
        onTriggered: {
            if (themeService.isRegenerating) {
                console.warn("ThemeService: generation timeout - clearing isRegenerating flag")
                themeService.regenError = "Theme generation timed out";
                themeService.regenFailed = true;
                themeService.isRegenerating = false;
            }
        }
    }

    // =========================================================================
    // STYLIX SEED (cold-boot only) — loaded on startup if colors.json is absent
    // or its source is "stylix". The clobber-guard preserves a user's live choice.
    // =========================================================================
    BoundedProcess {   // bounded: one-shot colors.json clobber-guard probe (P8.1)
        id: stylixChecker
        command: []
        onDone: function (out) {
            var shouldLoadSeed = true;
            if (out.trim() !== "NONE") {
                try {
                    var existing = JSON.parse(out.trim());
                    if (existing.metadata && existing.metadata.source && existing.metadata.source !== "stylix") {
                        shouldLoadSeed = false;
                        console.log("[ThemeService] Skipping Stylix seed - existing theme:", existing.metadata.name);
                    }
                } catch (e) { /* File exists but invalid, load seed */ }
            }
            if (shouldLoadSeed) stylixSeedLoader.run();
        }
    }

    BoundedProcess {   // bounded: one-shot stylix-palette.json read (P8.1)
        id: stylixSeedLoader
        command: ["sh", "-c", "cat ~/.config/quickshell/stylix-palette.json 2>/dev/null"]
        onDone: function (out) {
            if (out.length > 0) {
                try {
                    var seed = JSON.parse(out.trim());
                    if (seed && seed.colors && seed.metadata) {
                        var bundle = themeService.normalizeBundle(seed.colors);
                        var liveClamp = Config.ThemeConfig.metadata.oledClamp;
                        var meta = {
                            name: seed.metadata.name,
                            source: seed.metadata.source,
                            applied: new Date().toISOString(),
                            oledClamp: liveClamp,
                            matugenEnabled: false
                        };
                        themeService.clampOLED(bundle, liveClamp);
                        themeService._clearManualHistory();
                        Config.ThemeConfig.applyTheme({ colors: bundle, metadata: meta });
                        themeService._writeColorsJson(bundle, meta);
                        themeService.syncToExternalApps(bundle);
                        themeService.cancelPreview();
                        console.log("[ThemeService] Stylix seed loaded:", seed.metadata.name, "(oledClamp preserved:", liveClamp + ")");
                    } else {
                        console.warn("[ThemeService] Stylix seed invalid or missing colors");
                    }
                } catch (e) {
                    console.error("[ThemeService] Failed to parse Stylix seed:", e);
                }
            }
        }
    }

    function loadStylixSeed() {
        var colorsPath = themeService.homeDir + "/.cache/theme/colors.json";
        stylixChecker.command = ["sh", "-c", 'test -f "$1" && cat "$1" || echo NONE', "sh", colorsPath];
        stylixChecker.run();
    }

    /** Force-load the Stylix seed NOW, bypassing the clobber guard. */
    function applyStylixSeedNow() { stylixSeedLoader.run(); }

    /**
     * Manual per-token override. Runs through clampOLED so OLED-on + a manual
     * non-black surface is clamped back to pure black (the previous bypass bug).
     * Each committed change is one undo step; writing the hex that is already
     * live is a no-op, so the history holds real changes only.
     */
    function applyManualOverride(tokenKey, hexValue) {
        if (!/^#[0-9A-Fa-f]{6}$/.test(hexValue)) return;

        // Read-modify-write over the LIVE palette: restore the committed
        // theme first so a hover preview (or the 210ms fade it leaves
        // running) is never the base the token lands on.
        themeService.endPreview();
        var live = themeService.normalizeBundle(Config.ThemeConfig.colors);
        var before = String(live[tokenKey] || "").toUpperCase();
        if (before === hexValue.toUpperCase()) return;

        var after = themeService._applyToken(tokenKey, hexValue);
        // The clamp may leave the token where it was: nothing to undo then.
        if (after === before) return;
        themeService._undoSteps = themeService._undoSteps.concat([{ key: tokenKey, before: before, after: after }]);
        themeService._redoSteps = [];
    }

    // The write half of a manual edit, shared with undo/redo. Restores the
    // committed palette first, so a hover preview (or the 210ms fade it leaves
    // running) is never the base the token lands on — otherwise one hex commit
    // while hovering a card would push that card's WHOLE palette to
    // colors.json + every external app.
    function _applyToken(tokenKey, hexValue) {
        themeService.endPreview();

        Config.ThemeConfig.updateColorToken(tokenKey, hexValue);

        // Re-clamp the whole bundle: an OLED user editing a surface token must
        // still get pure black. Reads back the just-updated colors.
        var bundle = themeService.normalizeBundle(Config.ThemeConfig.colors);
        var clamp = themeService.isOledClampActive;
        themeService.clampOLED(bundle, clamp);
        var meta = {
            name: "Custom Modification",
            source: "manual",
            applied: new Date().toISOString(),
            oledClamp: clamp,
            matugenEnabled: Config.ThemeConfig.metadata.matugenEnabled
        };
        Config.ThemeConfig.applyTheme({ colors: bundle, metadata: meta }, true);
        themeService._writeColorsJson(bundle, meta);
        themeService.syncToExternalApps(bundle);
        // What the theme holds now - the OLED clamp may have moved it.
        return String(bundle[tokenKey] || "").toUpperCase();
    }

    // ── Manual edit history ─────────────────────────────────────────────────────
    // One step per committed hex change, oldest first; undo/redo walk it. Any
    // other theme change (preset, wallpaper, Stylix seed, custom) starts from
    // a different palette and empties both stacks. The stacks are replaced,
    // never mutated, so canUndo / canRedo re-evaluate.
    property var _undoSteps: []
    property var _redoSteps: []
    readonly property bool canUndo: themeService._undoSteps.length > 0
    readonly property bool canRedo: themeService._redoSteps.length > 0

    function _clearManualHistory() {
        themeService._undoSteps = [];
        themeService._redoSteps = [];
    }

    function undoManualEdit() {
        var steps = themeService._undoSteps;
        if (steps.length === 0) return;
        var step = steps[steps.length - 1];
        themeService._undoSteps = steps.slice(0, -1);
        themeService._redoSteps = themeService._redoSteps.concat([step]);
        themeService._applyToken(step.key, step.before);
    }

    function redoManualEdit() {
        var steps = themeService._redoSteps;
        if (steps.length === 0) return;
        var step = steps[steps.length - 1];
        themeService._redoSteps = steps.slice(0, -1);
        themeService._undoSteps = themeService._undoSteps.concat([step]);
        themeService._applyToken(step.key, step.after);
    }

    // =========================================================================
    // CUSTOM SCHEME PERSISTENCE + API
    // -------------------------------------------------------------------------
    // custom-themes.json is a LIVE file (header: SAVED-THEME STORE). Three
    // objects share the work; the ORDER they run in is decided by the pure
    // sequencer in ../lib/theme-store.mjs (Store), never here:
    //   storeWatcher  FileView on the store — the event source, zero forks
    //   customLoader  the bounded `cat` — the only read that parses
    //   _atomicWrite  the write — tmp + mv; this service stays the one writer
    // _storeRun() executes the steps the sequencer answers with, mirrors the
    // list to customThemes and keeps the queue moving.
    // =========================================================================
    property var _store: Store.createSync()

    // THE EYES. watchChanges is OFF by default in Quickshell; on, the watch
    // covers the file AND its parent directory, so an in-place edit, a tmp+mv
    // create or rename-over and a deletion all raise fileChanged (measured on
    // 0.3.2). reload() re-reads BY PATH — also across an inode swap — and
    // re-arms the watch. It answers through onLoaded / onLoadFailed, NOT
    // through onTextChanged: that is emitted only when the bytes changed, and
    // most looks change nothing. printErrors off — "no store yet" is a normal
    // first read, not a log line.
    property var storeWatcher: FileView {
        path: themeService.customThemesPath
        watchChanges: true
        printErrors: false
        // Only the sequencer decides whether a look runs now: while a load or
        // a write is in flight the event is noted and the look follows it.
        onFileChanged: themeService._storeRun(Store.fileChanged(themeService._store))
        onLoaded: themeService._storeRun(Store.readDone(themeService._store, text()))
        onLoadFailed: function (error) { themeService._storeRun(Store.readDone(themeService._store, null)) }
    }

    // THE PARSE. One bounded `cat`. A limit (timeout / byte cap) answers like
    // a read that could not parse: the list in memory stands and the queue
    // moves on — BoundedProcess calls onLimit INSTEAD of onDone.
    BoundedProcess {   // bounded: one-shot custom-themes.json read (P8.1)
        id: customLoader
        command: ["sh", "-c", 'cat "$1" 2>/dev/null', "sh", themeService.customThemesPath]
        onDone: function (out) {
            themeService._storeLoaded(Store.loadDone(themeService._store, out, false))
        }
        onLimit: function (reason) {
            console.error("[ThemeService] custom-themes.json read " + reason + " — keeping the list in memory")
            themeService._storeLoaded(Store.loadDone(themeService._store, "", true))
        }
    }

    // Runs one batch of sequencer steps. `call` is always the last step of a
    // batch, and a callback may queue more; a read / load / write answers
    // later through this same function.
    function _storeRun(steps) {
        for (var i = 0; steps && i < steps.length; i++) {
            var st = steps[i]
            if (st.do === "read") {
                storeWatcher.reload()
            } else if (st.do === "load") {
                customLoader.run()
            } else if (st.do === "write") {
                themeService._writeCustomThemes(st.text)
            } else if (st.do === "call") {
                st.fn()
            }
        }
        // The list is replaced, never mutated: a new reference is a new list.
        if (themeService.customThemes !== themeService._store.list)
            themeService.customThemes = themeService._store.list
        // A batch that started nothing in flight (a bare `then`) must not
        // leave the edit queued behind it waiting for an unrelated event.
        if (themeService._store.phase === "idle" && themeService._store.queue.length > 0)
            themeService._storeRun(Store.settle(themeService._store))
    }

    // A load only runs when the file said something memory did not know.
    // Those are not our bytes: _atomicWrite's idempotence map must not take
    // the next write as "already on disk".
    function _storeLoaded(steps) {
        themeService._forgetLastStoreWrite()
        themeService._storeRun(steps)
    }

    /** Re-read the saved themes from disk through the bounded loader. */
    function loadCustomThemes() {
        themeService._storeRun(Store.refresh(themeService._store))
    }

    function saveCustomTheme(name) {
        var n = (name || "").trim()
        if (n.length === 0) return
        // The saved bundle is read from the LIVE palette — never save a
        // hovered theme or a mid-fade blend under this name (save dedupes
        // by name, so that would silently OVERWRITE the real scheme).
        themeService.endPreview()
        var entry = { name: n, colors: {} }
        var c = Config.ThemeConfig.colors
        for (var k in c) {
            if (Object.prototype.hasOwnProperty.call(c, k)) entry.colors[k] = c[k]
        }
        // No cap (P5.4): the Themes page's custom grid scrolls — a saved
        // palette must never silently evict another. The entry is built NOW,
        // from the live palette; it replaces the entry of that name on the
        // list as it is ON DISK, so a palette added by another tool survives.
        themeService._storeRun(Store.request(themeService._store, {
            mutate: function(list) { return Store.upsert(list, entry) }
        }))
    }

    function deleteCustomTheme(name) {
        themeService._storeRun(Store.request(themeService._store, {
            mutate: function(list) { return Store.remove(list, name) }
        }))
    }

    // CLONE: a card's palette saved under a name of its own ("<name> copy",
    // numbered when taken) and applied — a copy to edit without touching the
    // original. Saved clamped, like an import, so what the card showed is
    // what a later click puts back. Returns the new name for the editor.
    // The returned name comes from memory; the entry itself takes the next
    // free name on the list as it is ON DISK, so a copy another tool added a
    // moment ago is never overwritten. The two differ exactly when memory is
    // behind the file (a copy added — or removed — by another tool since the
    // last look): the editor is then told `answer`, the store keeps `savedAs`.
    function cloneTheme(name, palette) {
        var answer = Store.nextCopyName(themeService.customThemes, name)
        var savedAs = answer
        var bundle = themeService.normalizeBundle(palette || Config.ThemeConfig.colors)
        themeService.clampOLED(bundle, themeService.isOledClampActive)
        themeService._storeRun(Store.request(themeService._store, {
            mutate: function(list) {
                savedAs = Store.nextCopyName(list, name)
                return Store.upsert(list, { name: savedAs, colors: bundle })
            },
            then: function() { themeService.applyCustomTheme(savedAs) }
        }))
        return answer
    }

    function applyCustomTheme(name) {
        // A lookup takes its own look first: a theme added to the store by
        // another tool is applicable by name without a restart. (The lookup
        // does not wait for a write of ours that is in flight.)
        themeService._storeRun(Store.request(themeService._store, { then: function() {
            themeService._applyCustomEntry(Store.find(themeService._store.list, name))
        } }))
    }

    // The apply itself, on the entry as the store holds it.
    function _applyCustomEntry(found) {
        if (!found || !found.colors) return

        var bundle = themeService.normalizeBundle(found.colors)
        themeService.clampOLED(bundle, themeService.isOledClampActive)
        var meta = {
            name: found.name,
            source: "custom",
            applied: new Date().toISOString(),
            oledClamp: themeService.isOledClampActive,
            matugenEnabled: false
        }
        themeService._clearManualHistory()
        Config.ThemeConfig.applyTheme({ colors: bundle, metadata: meta }, true)
        themeService._writeColorsJson(bundle, meta)
        themeService.syncToExternalApps(bundle)
        themeService.cancelPreview()
    }

    // The write. Always the whole list, always after a completed look, always
    // tmp + mv — and answered through the sequencer (also when _atomicWrite
    // skips it as identical bytes, which calls back at once).
    function _writeCustomThemes(text) {
        themeService._atomicWrite(themeService.customThemesPath, text, function(ok) {
            themeService._storeRun(Store.writeDone(themeService._store, ok))
        })
    }

    // _atomicWrite skips a write whose bytes equal the last ones it wrote to
    // the path. After a load those bytes are somebody else's: forget them, or
    // "delete the theme that was just added on disk" would bring back exactly
    // the old bytes, be skipped as a no-op, and leave the addition on disk.
    function _forgetLastStoreWrite() {
        themeService._lastWritten[themeService.customThemesPath] = ""
    }

    // =========================================================================
    // THEME CACHE + SAVED-THEME STORE — BACKSTOPS (zero forks; nothing runs
    // while the card is hidden)
    // -------------------------------------------------------------------------
    // Two events outside the flows above re-arm them:
    //   • the card opens — ONE look at each file. A change whose event went
    //     unseen while nobody was looking is caught the moment somebody does
    //     (WallpaperService's rescan-on-open rule).
    //   • a 60 s reload of the colors.json cache — the MotionConfig pattern
    //     for the tmp+rename caveat. watchChanges covers in-place edits and
    //     (measured on 0.3.2) the tmp+mv inode swap; reload() needs neither:
    //     it re-reads by path and re-creates the inotify watch if that was
    //     ever dropped. Gated on the card being open — the settings palette
    //     is painted only while it is.
    // =========================================================================
    Connections {
        target: Config.SharedState
        function onDashboardVisibleChanged() {
            if (!Config.SharedState.dashboardVisible) return
            Config.ThemeConfig.reloadFromDisk()
            themeService._storeRun(Store.fileChanged(themeService._store))
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: Config.SharedState.dashboardVisible
        onTriggered: Config.ThemeConfig.reloadFromDisk()
    }

    // =========================================================================
    // IMPORT / EXPORT (P5.5) — formats + validation live in ../lib/theme-port.mjs
    // (synced from shared/theme-port.mjs, node-tested). Export serializes the
    // LIVE palette (post-clamp — what you see is what ships); import validates
    // against the schema, then clamps over the LIVE clamp state, saves as a
    // CUSTOM theme and applies it. Export targets: a file (atomic write) or
    // the clipboard (wl-copy). Import sources: a path or the clipboard.
    // Exports: JSON, base16 YAML, Omarchy TOML and a Ghostty theme file.
    // Imports: JSON, base16 YAML, Omarchy TOML.
    // =========================================================================
    readonly property string exportDir: themeService.homeDir + "/.cache/theme/export"

    // Last port action's human-readable outcome for the Themes page row.
    property string portStatus: ""
    property string portError: ""

    function exportThemePayload(fmt) {
        var name = Config.ThemeConfig.metadata.name || "velocity theme"
        // Export serializes what you SEE must be what SHIPS — restore the
        // committed palette first (WYSIWYG: post-clamp live, never a hover
        // preview or its fade blend).
        themeService.endPreview()
        var bundle = themeService.normalizeBundle(Config.ThemeConfig.colors)
        if (fmt === "base16") return ThemePort.exportBase16Yaml(name, bundle)
        if (fmt === "toml") return ThemePort.exportToml(name, bundle)
        if (fmt === "ghostty") return ThemeSync.ghosttyTheme(name, bundle)
        return ThemePort.exportJson(name, bundle)
    }

    function exportToFile(fmt, path) {
        var payload = themeService.exportThemePayload(fmt)
        var ext = fmt === "base16" ? ".yaml" : fmt === "toml" ? ".toml"
                : fmt === "ghostty" ? ".ghostty" : ".json"
        var p = (path || "").trim()
        if (p.length === 0) {
            var slug = String(Config.ThemeConfig.metadata.name || "theme")
                .toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "")
            p = themeService.exportDir + "/" + (slug || "theme") + ext
        }
        themeService._atomicWrite(p, payload, function(ok) {
            if (ok) { themeService.portStatus = "exported " + fmt + " → " + p; themeService.portError = "" }
            else themeService.portError = "export write failed: " + p
        })
    }

    function exportToClipboard(fmt) {
        var payload = themeService.exportThemePayload(fmt)
        themeService._runSh('printf \'%s\' "$1" | wl-copy', "clipboard export",
            function(ok) {
                if (ok) { themeService.portStatus = "exported " + fmt + " → clipboard"; themeService.portError = "" }
                else themeService.portError = "wl-copy failed (is wl-clipboard installed?)"
            }, [payload])
    }

    // `fallbackName` names an Omarchy import — its file carries no name.
    // Plain text to the clipboard (the editor's COPY HEX) - the same pipe as
    // exportToClipboard, reported the same way.
    function copyText(text) {
        themeService._runSh('printf \'%s\' "$1" | wl-copy', "copy to clipboard", function(ok) {
            if (ok) {
                themeService.portStatus = "copied " + text
                themeService.portError = ""
            } else
                themeService.portError = "wl-copy failed (is wl-clipboard installed?)"
        }, [text])
    }

    function importThemeText(text, fallbackName) {
        var r = ThemePort.parseAny(text, fallbackName)
        if (!r.ok) { themeService.portError = "import rejected: " + r.error; themeService.portStatus = ""; return }
        var bundle = themeService.normalizeBundle(r.colors)
        themeService.clampOLED(bundle, themeService.isOledClampActive)
        // Save as a CUSTOM theme (dedupe by scheme name), then apply through
        // the normal custom-theme path — one apply path for both. Both on the
        // list as it is ON DISK (see SAVED-THEME STORE).
        themeService._storeRun(Store.request(themeService._store, {
            mutate: function(list) { return Store.upsert(list, { name: r.name, colors: bundle }) },
            then: function() { themeService.applyCustomTheme(r.name) }
        }))
        var note = (r.invalid && r.invalid.length > 0)
            ? " (" + r.invalid.length + " bad token(s) skipped: " + r.invalid.join(",") + ")" : ""
        themeService.portStatus = "imported \"" + r.name + "\"" + note
        themeService.portError = ""
    }

    function importFromPath(path) {
        var p = (path || "").trim()
        // A path pasted from a file manager is a percent-encoded `file://`
        // URL; `cat` wants a plain path (same unwrap as the WireGuard conf import).
        if (p.indexOf("file://") === 0) {
            try {
                p = decodeURIComponent(p.slice(7))
            } catch (e) { /* broken escape in a typed URL - `cat` reports it */ }
        }
        if (p.length === 0) { themeService.portError = "no path given"; return }
        themeService._portProc.onDone = function(out, err, code) {
            if (code !== 0 || String(out).trim().length === 0)
                themeService.portError = "cannot read " + p
            // An Omarchy theme is named by its folder, not by its file.
            else themeService.importThemeText(out, ThemePort.themeFolderName(p))
        }
        themeService._portProc.command = ["cat", p]
        themeService._portProc.running = true
    }

    function importFromClipboard() {
        themeService._portProc.onDone = function(out, err, code) {
            if (code !== 0 || String(out).trim().length === 0)
                themeService.portError = "clipboard empty or wl-paste failed"
            else themeService.importThemeText(out)
        }
        themeService._portProc.command = ["wl-paste", "--no-newline"]
        themeService._portProc.running = true
    }

    property var _portProc: BoundedProcess {
        timeoutMs: 8000
        maxBytes: 262144
        onDone: function(out, err, code) { /* replaced per call */ }
    }

    // ── Omarchy themes folder ──────────────────────────────────────────────────
    // ~/.config/omarchy/themes is where Omarchy keeps user themes: one folder
    // per theme, `<name>/colors.toml`. The Theme page lists them as cards, and
    // a click imports that file by path, so a folder theme becomes an ordinary
    // custom theme. One scan is ONE bounded process: `find` prints `>>> <path>`
    // (ThemePort.OMARCHY_SCAN_MARK) before each file and ThemePort parses the
    // whole stream. Light themes are counted, never listed.
    readonly property string omarchyThemesDir: themeService.homeDir + "/.config/omarchy/themes"
    // [{ name, path, colors }] — dark themes only, by name.
    property var omarchyThemes: []
    property int omarchyLightSkipped: 0
    property int omarchyInvalid: 0
    // idle | scanning | ready | empty | error
    property string omarchyScanState: "idle"
    readonly property string omarchyHint: themeService._omarchyHint()

    // One line under RESCAN: what the last scan found, and where it looked.
    function _omarchyHint() {
        var dir = themeService.omarchyThemesDir.replace(themeService.homeDir, "~")
        var n = themeService.omarchyThemes.length
        var light = themeService.omarchyLightSkipped
        var bad = themeService.omarchyInvalid
        var found = []
        if (n > 0) found.push(n + (n === 1 ? " theme" : " themes"))
        if (light > 0) found.push(light + " light skipped")
        if (bad > 0) found.push(bad + " unreadable")
        var state = themeService.omarchyScanState
        if (state === "idle") return ""
        if (state === "scanning") return "scanning " + dir
        if (state === "error")
            return "cannot read " + dir + " - add a folder per theme (<name>/"
                + ThemePort.OMARCHY_THEME_FILE + "), then RESCAN"
        return (found.length > 0 ? found.join(" - ") : "no dark themes") + " - " + dir
    }

    // A failed scan says nothing about the folder: nothing is listed for it.
    function _failOmarchyScan() {
        themeService.omarchyThemes = []
        themeService.omarchyLightSkipped = 0
        themeService.omarchyInvalid = 0
        themeService.omarchyScanState = "error"
    }

    function scanOmarchyThemes() {
        themeService.omarchyScanState = "scanning"
        themeService._scanProc.run()
    }

    // One command, one pair of handlers, set once: a rescan while a scan is in
    // flight is queued by run(), and both read the same folder.
    property var _scanProc: BoundedProcess {   // bounded: one-shot themes-folder scan
        // `$0` is the mark; `echo` ends a file that lacks a final newline.
        command: [
            "find", "-L", themeService.omarchyThemesDir,
            "-mindepth", "2", "-maxdepth", "2", "-name", ThemePort.OMARCHY_THEME_FILE,
            "-exec", "sh", "-c", 'for f do printf "%s%s\\n" "$0" "$f"; cat "$f"; echo; done',
            ThemePort.OMARCHY_SCAN_MARK, "{}", "+"]
        timeoutMs: 5000
        maxBytes: 1048576
        onDone: function(out, err, code) {
            var r = ThemePort.parseOmarchyScan(out)
            // `find` exits 1 when it could not read something under the folder.
            // Themes in hand are still listed; empty-handed, nothing is.
            if (code !== 0 && r.themes.length === 0) { themeService._failOmarchyScan(); return }
            // Cards draw a full 16-token strip, like the presets they sit under.
            for (var i = 0; i < r.themes.length; i++)
                r.themes[i].colors = themeService.normalizeBundle(r.themes[i].colors)
            themeService.omarchyThemes = r.themes
            themeService.omarchyLightSkipped = r.light
            themeService.omarchyInvalid = r.invalid
            themeService.omarchyScanState = r.themes.length > 0 ? "ready" : "empty"
        }
        // A scan that hit its limit says nothing about the folder either.
        onLimit: function(reason) { themeService._failOmarchyScan() }
    }

    // =========================================================================
    // EXTERNAL APP SYNC — debounced dispatcher
    // -------------------------------------------------------------------------
    // (I8: file CONTENT generation lives in ../lib/theme-sync.mjs — byte-tested
    // against the live generated files. This file keeps paths, writes and the
    // reload signals.)
    // syncToExternalApps() debounces 80ms (coalesces rapid preset/manual/matugen
    // bursts) then fans out to the _syncers registry. Each syncer writes one
    // app's config; failures are caught + logged per-app (previously silent).
    // =========================================================================
    property var _pendingSyncColors: null

    property var _syncDebounce: Timer {
        interval: 80
        repeat: false
        onTriggered: {
            if (themeService._pendingSyncColors) {
                themeService._runAllSyncers(themeService._pendingSyncColors);
                themeService._pendingSyncColors = null;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Sync health + optional-target probe (P1)
    // -------------------------------------------------------------------------
    // syncerHealth is keyed by the registry key; the settings UI shows a line
    // only when a target failed, so a broken syncer is visible instead of
    // living in the console. Async write/reload completions update it.
    property var syncerHealth: ({})

    readonly property string syncerFailureSummary: {
        var names = [];
        for (var key in themeService.syncerHealth) {
            if (!themeService.syncerHealth[key].ok) names.push(key);
        }
        return names.join(", ");
    }

    function _markSyncer(key, ok, detail) {
        var next = {};
        for (var k in themeService.syncerHealth) next[k] = themeService.syncerHealth[k];
        next[key] = { ok: ok, at: new Date().toISOString(), detail: detail || "" };
        themeService.syncerHealth = next;
    }

    // kitty and rofi are absent on many installs (rofi was removed from this
    // setup); probing once avoids a write (+ SIGUSR1) per switch for a tool
    // that cannot consume the palette. Defaults stay true so a startup seed
    // apply still targets an installed tool before the probe returns.
    property var _optionalTools: ({ kitty: true, rofi: true })

    property var optionalToolProbe: BoundedProcess {
        timeoutMs: 3000
        maxBytes: 8192
        command: ["sh", "-c", "for c in kitty rofi; do command -v \"$c\" >/dev/null 2>&1 && printf '%s\\n' \"$c\"; done"]
        onDone: function(out, err, code) {
            // Only a probe that actually complained keeps the optimistic
            // defaults (a silent nonzero exit is the normal "not found"
            // path — `command -v` fails the for-loop when a tool is absent).
            if (String(err).trim().length > 0) {
                console.error("[ThemeService] tool probe failed, keeping defaults:",
                              String(err).trim());
                return;
            }
            var found = {};
            var lines = String(out).split("\n");
            for (var i = 0; i < lines.length; i++) {
                var name = lines[i].trim();
                if (name) found[name] = true;
            }
            themeService._optionalTools = found;
        }
    }

    // -------------------------------------------------------------------------
    // opencode: managed V2 theme file + cli.json selection. The cli write is a
    // read-modify-write (preserve diffs/session/etc), so the read is a bounded
    // one-shot; latest-wins queueing applies the newest palette safely.
    // -------------------------------------------------------------------------
    property var _opencodeReadJob: null
    property var _opencodeQueuedJob: null
    property var _opencodeCliReader: BoundedProcess {
        timeoutMs: 3000
        maxBytes: 65536
        command: []
        onDone: function(out, err, code) {
            var job = themeService._opencodeReadJob
            if (!job) return
            if (code !== 0) {
                console.error("[ThemeService] opencode cli read failed (exit " + code + "): " +
                              String(err).trim())
                job.fail()
                return
            }
            // One job owns both writes: the active marker stays set until both
            // settle, so an older palette can never overwrite a newer one.
            themeService._atomicWrite(
                themeService.homeDir + "/.config/opencode/themes/velocity.json",
                ThemeSync.opencodeTheme(job.colors), job.done)
            themeService._atomicWrite(
                themeService.homeDir + "/.config/opencode/cli.json",
                ThemeSync.opencodeCli(out), job.done)
        }
        onLimit: function(reason) {
            var job = themeService._opencodeReadJob
            if (job) job.fail()
            else themeService._startQueuedOpencode()
        }
    }
    property var _opencodeReloadProc: BoundedProcess {
        timeoutMs: 5000
        maxBytes: 8192
        command: ["opencode", "reload"]
        onDone: function(out, err, code) {
            if (code !== 0)
                console.error("[ThemeService] opencode reload failed (exit " + code + "): " +
                              String(err).trim())
        }
        onLimit: function(reason) {
            console.error("[ThemeService] opencode reload " + reason)
        }
    }

    function _startQueuedOpencode() {
        if (themeService._opencodeReadJob) return
        var next = themeService._opencodeQueuedJob
        themeService._opencodeQueuedJob = null
        if (!next) return
        themeService._opencodeReadJob = next
        themeService._opencodeCliReader.command = ["sh", "-c",
            'if [ -f "$1" ]; then cat "$1"; else exit 0; fi', "sh",
            themeService.homeDir + "/.config/opencode/cli.json"]
        themeService._opencodeCliReader.run()
    }

    function _syncOpencode(colors) {
        var state = { pending: 2, failed: false, abandoned: false }
        function complete() {
            if (state.abandoned) return
            themeService._markSyncer("opencode", !state.failed,
                                     state.failed ? "sync failed" : "")
            if (!state.failed) themeService._opencodeReloadProc.run()
            themeService._opencodeReadJob = null
            themeService._startQueuedOpencode()
        }
        function done(ok) {
            if (state.abandoned) return
            if (!ok) state.failed = true
            state.pending -= 1
            if (state.pending === 0) complete()
        }
        function fail() {
            if (state.abandoned) return
            state.failed = true
            state.pending = 0
            complete()
        }
        function abandon() {
            state.abandoned = true
        }
        var job = { colors: colors, done: done, fail: fail, abandon: abandon }
        if (themeService._opencodeReadJob) {
            if (themeService._opencodeQueuedJob) themeService._opencodeQueuedJob.abandon()
            themeService._opencodeQueuedJob = job
        } else {
            themeService._opencodeQueuedJob = job
            themeService._startQueuedOpencode()
        }
    }

    // Registry — add a target by appending {key, fn}.
    property var _syncers: [
        { key: "ghostty",  fn: function(c) { themeService._syncGhostty(c) } },
        { key: "kitty",    fn: function(c) { themeService._syncKitty(c) } },
        { key: "tmux",     fn: function(c) { themeService._syncTmux(c) } },
        { key: "hyprlock", fn: function(c) { themeService._syncHyprlock(c) } },
        { key: "nvim",     fn: function(c) { themeService._syncNvim(c) } },
        { key: "opencode", fn: function(c) { themeService._syncOpencode(c) } },
        { key: "rofi",     fn: function(c) { themeService._syncRofi(c) } },
        { key: "gtk",      fn: function(c) { themeService._syncGtk(c) } },
        { key: "btop",     fn: function(c) { themeService._syncBtop(c) } }
    ]

    function syncToExternalApps(colors) {
        if (!colors) colors = Config.ThemeConfig.colors;
        themeService._pendingSyncColors = colors;
        themeService._syncDebounce.restart();
    }

    function _runAllSyncers(colors) {
        for (var i = 0; i < themeService._syncers.length; i++) {
            var s = themeService._syncers[i];
            try {
                s.fn(colors);
            } catch (e) {
                var msg = "syncer '" + s.key + "' threw: " + e;
                console.error("[ThemeService] " + msg);
                CommandService.pushLog("[ThemeService] " + msg, "error");
                themeService._markSyncer(s.key, false, "threw: " + e);
            }
        }
    }

    // -------------------------------------------------------------------------
    // ghostty: managed palette block appended to the MAIN config. We read→strip
    // the prior block→rewrite in `sh` — NOT python3. python is not guaranteed on
    // the runtime PATH, and every other syncer stays in pure sh/Qt; a missing
    // python3 silently no-op'd this syncer (ghostty stalled on a stale palette
    // while kitty/hyprlock updated). ghostty has NO reload signal (kitty uses
    // SIGUSR1) — it reloads solely by watching its config by INODE, so the write
    // MUST preserve the inode (see the note in _syncGhostty). Do NOT switch this
    // syncer to _atomicWrite or `sed -i` — both rename → inode swap → watcher
    // dies → running ghostty never reloads (the "not realtime" bug).
    // -------------------------------------------------------------------------
    function _syncGhostty(colors) {
        var ghosttyMain = themeService.homeDir + "/.config/ghostty/config";
        // (I8: block content in ../lib/theme-sync.mjs — byte-tested.)
        var block = ThemeSync.ghosttyBlock(colors);
        if (block === themeService._lastGhosttyBlock) return;
        themeService._lastGhosttyBlock = block;
        // sh single-quote escape (same scheme as _atomicWrite); block has no quotes.
        var quoted = "'" + String(block).replace(/'/g, "'\\''") + "'";
        // Rewrite the config IN PLACE — preserve the file's inode. ghostty has no
        // reload signal (unlike kitty's SIGUSR1); it reloads by WATCHING this file
        // by inode. An atomic rename (sed -i, or _atomicWrite's tmp+rename) swaps
        // the inode → the watcher dies (IN_IGNORED) → a RUNNING ghostty never
        // reloads, so only a restart ever applied new themes. Fix: read the user
        // content above the marker with plain `sed` (no -i → no inode change;
        // $() also strips trailing newlines), then truncate+write the SAME file
        // via '>' (preserves inode). User settings above the marker survive.
        // SAFETY (omasettings invariants — this is the one syncer that edits
        // a user-owned file in place):
        //   1. first-touch backup — exclusive `ln` to .velocity.bak, never
        //      overwritten later, so the pristine pre-velocity copy survives
        //      every future write
        //   2. validate-then-rollback — `ghostty +validate-config` is captured
        //      BEFORE the write; if it was clean and the write breaks it, the
        //      previous content goes back. A config the user already had
        //      warnings in is theirs — we don't roll back for it.
        //   3. inode preserved end-to-end (plain '>' truncate+write) — see the
        //      watcher note above; rollback path uses '>' for the same reason.
        var script =
            "f=" + ghosttyMain + " && " +
            "mkdir -p \"$(dirname \"$f\")\" && " +
            "{ [ -f \"$f\" ] || : > \"$f\"; } && " +
            "[ -e \"$f.velocity.bak\" ] || ln \"$f\" \"$f.velocity.bak\" 2>/dev/null; " +
            "u=$(sed '/# >>> quickshell-theme >>>/,$d' \"$f\") && " +
            "prev=$(cat \"$f\"; printf x) && prev=\"${prev%x}\" && " +
            "preok=ok; command -v ghostty >/dev/null 2>&1 && ghostty +validate-config >/dev/null 2>&1 || preok=bad; " +
            "if [ -n \"$u\" ]; then " +
                "printf '%s\\n\\n%s\\n' \"$u\" " + quoted + " > \"$f\"; " +
            "else " +
                "printf '\\n%s\\n' " + quoted + " > \"$f\"; " +
            "fi && " +
            "if [ \"$preok\" = ok ] && command -v ghostty >/dev/null 2>&1 && ! ghostty +validate-config >/dev/null 2>&1; then " +
                "printf '%s' \"$prev\" > \"$f\"; " +
                "echo \"ghostty rejected the new palette — previous config restored\" >&2; " +
                "exit 1; " +
            "fi";
        themeService._runSh(script, "sync ghostty", function(ok) {
            if (!ok && themeService._lastGhosttyBlock === block)
                themeService._lastGhosttyBlock = "";
            themeService._markSyncer("ghostty", ok, ok ? "" : "write failed");
        });
    }

    // -------------------------------------------------------------------------
    // kitty: palette to ~/.cache/theme/kitty.conf (runtime-writable; kitty.conf
    // includes it). SIGUSR1 asks kitty to reload. Atomic write.
    // -------------------------------------------------------------------------
    function _syncKitty(colors) {
        if (!themeService._optionalTools["kitty"]) return;
        var kittyConf = themeService.homeDir + "/.cache/theme/kitty.conf";
        // (I8: content in ../lib/theme-sync.mjs. SIGUSR1 asks kitty to reload.)
        themeService._atomicWrite(kittyConf, ThemeSync.kittyConf(colors), function(ok) {
            themeService._markSyncer("kitty", ok, ok ? "" : "write failed");
        });
        themeService._runSh("pkill -SIGUSR1 kitty || true", "kitty reload");
    }

    // -------------------------------------------------------------------------
    // tmux: palette to ~/.cache/theme/tmux.conf (runtime-writable; tmux.conf
    // sources it at startup, and `tmux source-file` hot-applies it to a
    // RUNNING server on every theme change — same realtime contract as
    // ghostty's config-watch and kitty's SIGUSR1). Atomic write. Colour
    // mapping matches the ghostty palette block: blue→primary, black→
    // background, brightblack→outline. tmux accepts #rrggbb in all styles.
    // -------------------------------------------------------------------------
    function _syncTmux(colors) {
        var tmuxConf = themeService.homeDir + "/.cache/theme/tmux.conf";
        // (I8: content in ../lib/theme-sync.mjs — colour mapping matches the
        // ghostty palette block.)
        themeService._atomicWrite(tmuxConf, ThemeSync.tmuxConf(colors), function(ok) {
            themeService._markSyncer("tmux", ok, ok ? "" : "write failed");
        });
        // Apply to every running server (default socket for the user). No server
        // running → `|| true` makes it a silent no-op; new sessions pick the file
        // up via the source-file line in ~/.config/tmux/tmux.conf.
        themeService._runSh("tmux source-file \"$HOME/.cache/theme/tmux.conf\" 2>/dev/null || true", "tmux reload");
    }

    // -------------------------------------------------------------------------
    // hyprlock: sourced at the END of hyprlock.conf — single source for the
    // lock background + input-field. Keep geometry in sync with the build-time
    // fallback seedHyprlockColors in modules/apps/essentials.nix.
    // -------------------------------------------------------------------------
    function _syncHyprlock(colors) {
        var hyprlockFile = themeService.homeDir + "/.config/hypr/quickshell-colors.conf";
        // (I8: content in ../lib/theme-sync.mjs.)
        themeService._atomicWrite(hyprlockFile, ThemeSync.hyprlockConf(colors), function(ok) {
            themeService._markSyncer("hyprlock", ok, ok ? "" : "write failed");
        });
    }

    // NOTE: Hyprland window borders are intentionally NOT themed (read-only
    // Lua config; hyprctl keyword rejected; reload reverts). Border colour is
    // a deliberate OLED burn-in mitigation hardcoded in configs/hypr/look-and-feel.lua.
    // NOTE: mako removed — notifications handled by Quickshell NotificationCenter.

    // -------------------------------------------------------------------------
    // nvim (base16): Lua table the nvim-base16 plugin dofile()s on launch +
    // FocusGained. ~/.cache/theme (runtime-owned). 16 slots: 11 direct + 5 fb.
    // -------------------------------------------------------------------------
    function _syncNvim(colors) {
        // (I8: content in ../lib/theme-sync.mjs.)
        themeService._atomicWrite(themeService.homeDir + "/.cache/theme/nvim-base16.lua",
                                  ThemeSync.nvimLua(colors), function(ok) {
            themeService._markSyncer("nvim", ok, ok ? "" : "write failed");
        });
    }

    // -------------------------------------------------------------------------
    // rofi: rasi palette config.rasi @imports (ABSOLUTE path → read-only nix
    // store workaround). Hyphen-free var names; UNQUOTED hex (quoting breaks it).
    // -------------------------------------------------------------------------
    function _syncRofi(colors) {
        if (!themeService._optionalTools["rofi"]) return;
        // (I8: content in ../lib/theme-sync.mjs.)
        themeService._atomicWrite(themeService.homeDir + "/.cache/theme/rofi.rasi",
                                  ThemeSync.rofiRasi(colors), function(ok) {
            themeService._markSyncer("rofi", ok, ok ? "" : "write failed");
        });
    }

    // -------------------------------------------------------------------------
    // btop: pure-black .theme generated from the live palette
    // (~/.config/btop/themes/velocity.theme). btop themes are FLAT theme[key]="#hex"
    // assignments (no INI sections); graphs are 3-stop gradients (start/mid/end).
    // btop has no CLI theme flag, so ~/.config/btop/btop.conf must hold
    // color_theme = "velocity" (theme_background=true so the black main_bg paints).
    // The conf edit is idempotent: creates a minimal conf if absent, else
    // sed-replaces ONLY the color_theme line, preserving the user's other btop
    // settings. btop reads the theme at launch (no file watcher); the bar spawns
    // btop fresh each click, so palette switches apply on the next open.
    // -------------------------------------------------------------------------
    function _syncBtop(colors) {
        // (I8: content in ../lib/theme-sync.mjs. The btop.conf color_theme
        // edit below stays here — path-dependent sh.)
        var themeFile = ThemeSync.btopTheme(colors)

        // Mark health once, after BOTH writes settle — the conf edit used to
        // bypass the health map entirely (review: its failure was invisible).
        var pending = 2
        var failed = false
        function done(ok) {
            pending -= 1
            if (!ok) failed = true
            if (pending === 0)
                themeService._markSyncer("btop", !failed, failed ? "write failed" : "")
        }

        themeService._atomicWrite(themeService.homeDir + "/.config/btop/themes/velocity.theme", themeFile, function(ok) {
            done(ok)
        })

        // Point btop.conf at velocity WITHOUT clobbering other btop settings.
        var conf = themeService.homeDir + "/.config/btop/btop.conf"
        var line = "color_theme = \"velocity\""
        if (line === themeService._lastBtopConfLine) {
            done(true) // identical edit already on disk — skip the sed process
            return
        }
        var script =
            "CONF=" + JSON.stringify(conf) + " ; " +
            "if [ ! -f \"$CONF\" ]; then " +
              "mkdir -p \"$(dirname \"$CONF\")\" ; " +
              "printf '" + line + "\\ntheme_background = true\\n' > \"$CONF\" ; " +
            "elif grep -q '^color_theme' \"$CONF\"; then " +
              "sed -i 's|^color_theme.*|" + line + "|' \"$CONF\" ; " +
            "else " +
              "printf '" + line + "\\n' >> \"$CONF\" ; " +
            "fi"
        themeService._lastBtopConfLine = line
        themeService._runSh(script, "btop conf color_theme", function(ok) {
            if (!ok) themeService._lastBtopConfLine = "" // retry on next apply
            done(ok)
        })
    }

    // -------------------------------------------------------------------------
    // GTK (4/libadwaita + 3): GTK auto-loads gtk.css as user CSS; colors.css
    // alone is NOT an entry point (it was never imported — the old syncer was
    // inert). Write both: gtk.css for GTK, colors.css for tools that @import
    // it. GTK3 and GTK4 use different @define-color dialects, so each root
    // gets its own content. Read at app STARTUP — running apps do not recolor
    // live; newly opened GTK apps pick up the change. No collision with HM
    // (apps.nix writes settings.ini, no gtk.extraConfig). Qt is NOT covered
    // here (platformTheme=gtk won't read named colors).
    // -------------------------------------------------------------------------
    function _syncGtk(colors) {
        var gtk4 = ThemeSync.gtk4ColorsCss(colors);
        var gtk3 = ThemeSync.gtk3ColorsCss(colors);
        var pending = 4;
        var failed = false;
        function done(ok) {
            if (!ok) failed = true;
            pending--;
            if (pending === 0)
                themeService._markSyncer("gtk", !failed, failed ? "write failed" : "");
        }
        themeService._atomicWrite(themeService.homeDir + "/.config/gtk-4.0/gtk.css", gtk4, done);
        themeService._atomicWrite(themeService.homeDir + "/.config/gtk-4.0/colors.css", gtk4, done);
        themeService._atomicWrite(themeService.homeDir + "/.config/gtk-3.0/gtk.css", gtk3, done);
        themeService._atomicWrite(themeService.homeDir + "/.config/gtk-3.0/colors.css", gtk3, done);
    }
}
