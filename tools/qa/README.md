# tools/qa — live QA harness

Scenario-driven verification against the **resident** shells. Adapted from
Ryoku 1.0.3's `launcher/qa` contract (string-step DSL, evidence dirs,
no-partial-pass, BLOCKED verdicts) onto our two-process IPC setup.

    tools/qa/run                  # full suite
    tools/qa/run --only popup-dashboard-cycle
    tools/qa/run --list           # ids + names, run nothing
    QA_OUT=/tmp/x tools/qa/run    # evidence root (default /tmp/velocity-qa)

## The two rules that make this safe

1. **Never spawns Quickshell.** The runner talks to the resident bar/settings
   processes over `qs -c … ipc call` only. If preflight can't reach them it
   refuses (exit 2) and tells you to restart the unit. A second
   `quickshell -c` instance has frozen the session before — this harness is
   structurally incapable of causing that.
2. **No partial pass.** Asserts run only after clean steps; teardown runs
   ALWAYS and a teardown failure fails the scenario; any `-p err` journal
   line from the shells during a scenario fails it (cursor-gated, so
   concurrent activity can't cross-contaminate; `allowJournalErrors` exempts
   known-noisy lines). Every scenario leaves evidence in
   `$QA_OUT/run-<stamp>/<id>/`: `scenario.json`, `steps.log`, IPC outputs,
   screenshots, layer dumps, `results.tsv` at the run root.

## Step DSL (whitespace-split strings in `scenarios.json`)

| Step | Effect |
|------|--------|
| `ipc <bar\\|settings> <target> <fn> [args…]` | `qs -c … ipc call`; nonzero/timeout = FAIL; output → evidence |
| `ipc? …` | same, exit code tolerated (failure is data) |
| `sh <command>` | `bash -c`; nonzero = FAIL |
| `sleep <s>` | fractional ok |
| `key <wtype args…>` | wtype VERBATIM (e.g. `-M super -k k -m super`); keys land in the FOCUSED window — make that safe; scenario SKIPs if wtype absent |
| `cursor <x> <y>` | synthetic cursor via the Lua dispatcher (`movecursor` is a no-op here) |
| `shot <label>` | grim → evidence PNG |
| `layers <label>` | hyprctl layer dump + two counts (below) |

## Scenario fields

`id` `name` `covers` `steps[]` `asserts[]` (bash -c, `$QA_EV` = evidence dir,
exit 0 = pass) `teardown[]` (always runs; failure fails) `requires[]`
(missing tool → SKIP) `units[]` (journal gate scope, default both shells)
`allowJournalErrors` (ERE) `blocked` (reason — a FAIL reports as BLOCKED,
a documented defect outside the harness, without failing the run).

Verdicts: `PASS` / `FAIL` / `SKIP` / `BLOCKED`. Exit code is nonzero iff any FAIL.

## Layer counts — read this before writing popup scenarios

The `layers` op saves `<n>.json` (full dump), `<n>.count` (ALL
quickshell-namespace surfaces) and `<n>.alive` (surfaces owned by the bar
unit's live `MainPID`). **Assert on `.alive`, never `.count`**: full-height
`pid:-1` zombie layers from past restarts linger until Hyprland reaps them
asynchronously — a run can legitimately watch the raw count decay. The bar
unit's MainPID filter is the zombie-immune open/close signal.
(currently: unit-less dev `-p` mode degrades `.alive` to the raw count).

## Suite inventory (26)

| Scenario | What it proves |
|----------|----------------|
| `bar-resident-health` | ping; plugins.list invariants (unique ids, clock present, id/name strings); layout shape |
| `settings-resident-health` | wallpaper getters coherent (`getList` line count == `getCount`); engine status JSON; search index ≥10 |
| `plugins-layout-noop-roundtrip` | save path + Layout.prune + rescan leave the layout byte-identical (place at live position) |
| `plugins-settings-roundtrip` | settings schema serves; noop `setSetting` replies ok; a bad enum value is rejected by the schema; values byte-identical — the transport the Plugins pane form uses |
| `keyboard-layout-status` | nikos.keyboard status serves ≥1 layout |
| `popup-dashboard-cycle` | Settings dashboard (the hosted card) maps exactly one alive surface and closes clean; screenshot evidence; journal silence |
| `overlay-keybinds-cycle` | same contract for the keybinds overlay (toggleOverlay family) |
| `launcher-toggle-cycle` | the native launcher (SUPER-space overlay) maps exactly one alive surface and closes clean |
| `barconfig-style-roundtrip` | bar-side style/edge picks travel `SettingsWindow.setBar*` → settings save funnel → `config reload` nudge; live swap shot; bad names rejected; `bar-config.json` byte-identical after the roundtrip (single-writer proof) |
| `clock-calendar-toggle-cycle` | the calendar popup (clock click, C1) maps exactly one alive surface and closes clean; the weather state cache holds a real Open-Meteo payload (`raw.current.temperature_2m` numeric) before the panel opens |
| `storage-toggle-cycle` | the storage popup (drive click, C2) maps exactly one alive surface and closes clean; the headless service mounted and warmed the inventory (journal); local `lsblk` serves ≥1 block device |
| `network-toggle-cycle` | the NETWORK tray card (C3, `plugins call velocity.network toggle`) maps exactly one alive surface and closes clean; card renders hero + AP list + speed row (shot) |
| `wallpaper-noop-set` | re-setting the current wallpaper is a render exercise with zero state drift |
| `wallpaper-engine-live` | with the engine installed: daemon reports running, a live-library video routes to mpvpaper (instance count ≥ 1), the service state follows, and the previous wallpaper is restored. **SKIPs until the engine binary lands (post-rebuild)** — restart `quickshell-bar` once first so the engine probe re-runs |
| `settings-search-index` | search index serves well-formed query hits (title/tab/section) |
| `settings-search-keyboard` | OPT-IN keyboard path: `/` and Ctrl+K open the search in place, `04.3` + Return lands on CONTROL, Esc closes the search before the card. Keys go to the FOCUSED window and the card takes keyboard focus only on a click, so it reports BLOCKED (SKIP if `wtype` is absent) unless `QA_KEYS=1` is exported — show the card, click a blank part of the index, then run. A focus proof (one Ctrl+Tab must change `SettingsWindow.activeTab`) stops it before any text is typed when the card is not focused |
| `keybinds-via-keybind` | the REAL SUPER+K keybind end-to-end through the compositor — needs wtype; BLOCKED on this host, where virtual keys never trigger Hyprland binds |
| `logs-toggle-cycle` | enabling `velocity.logs` maps exactly one alive surface and closes clean, then disables again (the plugin is disabled at rest) |
| `clipboard-toggle-cycle` | `velocity.clipboard` (J8) toggle path with a clean journal; no layer assert until wl-clipboard lands |
| `record-status` | `velocity.record` (J9) status verb answers valid JSON (enable, status, disable, like logs) |
| `power-menu-cycle` | the settings power menu (SUPER+P path) toggles through IPC with a clean journal; a settings-process toplevel, so no layer assert |
| `dnd-state-roundtrip` | notifications DND switches on and back off through IPC; the resting state is dnd=false |
| `wallpaper-cycling-noop` | toggling wallpaper cycling twice leaves the flag byte-identical |
| `settings-pages-deeplink` | settings deep-links land on the requested page and the window hides clean (openCore remap, CONTROL sub-pages) |
| `lock-static-contract` | the lock screen contract holds: wrapper binary, QML entry, PAM service (static checks) |
| `launcher-via-keybind` | the REAL SUPER+SPACE keybind opens the launcher and closes it — needs wtype; BLOCKED on this host, where virtual keys never trigger Hyprland binds |

## Adding scenarios

Add an object to `scenarios.json`. Rules of thumb: start from the state you
expect (the suite assumes all popups closed); capture a `layers before` as
teardown baseline; restore in `teardown` anything a step mutated, using the
same verb that mutated it (teardown failure = FAIL is the enforcement); never
mutate user state without restoring it (why there is no notifications
add/clear scenario yet — the service has add/clear/restore but no per-item
remove, so a test notification cannot be removed without touching real ones).

## Deliberately not in `check-all`

The gates are headless-fast (~4s) and must run on every commit; this harness
drives the LIVE desktop (toggles real popups, re-sets wallpapers, takes
screenshots) and takes ~40s. Run it explicitly — especially after engine/
plugin/style changes and before commits that touch surfaces a scenario
covers. Post-rebuild candidates: wallpaper-engine scenarios (engine status
is `{}` until the Nix rebuild lands the engine binary), island-style popup
embedding (suite assumes vector-style layer behavior for screenshots).
