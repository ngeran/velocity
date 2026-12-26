# nikos.llmgateway — gateway state pill + controls

Velocity bar plugin (api 2). A pill in the right section that follows the
`llm-gateway` user unit: its glyph and colour show whether the gateway is
running, starting, stopped or failed. Clicking it opens a popup with the unit
state, uptime and health latency, Start / Stop / Restart, and a link to the
dashboard.

## Host requirements

- `systemctl` on PATH, with the user bus reachable.
- The `llm-gateway` user unit, owned by the `omni-nix` plan "llm-gateway as a
  supervised user unit". Until it is applied the pill reads NOT INSTALLED and
  Start stays disabled.

## Behavior

- **State** — `systemctl --user show llm-gateway -p LoadState -p ActiveState
  -p SubState -p ExecMainStartTimestamp`, one short-lived process per poll.
  `not-found` wins over ActiveState; anything systemd reports besides active /
  activating / deactivating / inactive / failed reads UNKNOWN.
- **Pill** — glyph and colour follow the state: active = success,
  activating / deactivating = warning, failed = error, everything else dim.
  The hover label adds the uptime.
- **Popup** — state, uptime and health; START / STOP / RESTART, each enabled
  only where it can succeed (Start on inactive or failed, Stop on active or
  activating, Restart on active); OPEN DASHBOARD opens the dashboard under
  the configured `baseUrl` (default `http://127.0.0.1:24681`).
- **Health** — `GET <baseUrl>/healthz` (default `http://127.0.0.1:24681/healthz`),
  at most one request per poll and only while the unit is active. A 200 within
  4 s is healthy and its round-trip is the latency shown; anything else reads
  NOT ANSWERING.
- **Polling** — every `refreshIntervalSec` at rest, every second while the
  popup is open. A probe or an action that hangs is reaped by a watchdog.
  Polling stops while the plugin is disabled: the service root attaches on
  mount and detaches on destruction, and the service probes only while it has
  an owner.
- **IPC verbs** — `toggle open close refresh status start stop restart`
  (`velocity-plugin call nikos.llmgateway <verb>`). `status` returns one JSON
  line: `unit`, `state`, `loadState`, `activeState`, `subState`, `startedAt`,
  `uptimeMs`, `isHealthy`, `healthMs`, `lastError`.

## Settings

- `refreshIntervalSec` (default 5, min 2) — seconds between polls at rest.
- `baseUrl` (default `http://127.0.0.1:24681`) — where the gateway listens; the
  health probe and the dashboard link are paths under it. A value that is not
  an http(s) address falls back to the default.
- `unitName` (default `llm-gateway`) — the systemd user unit the pill follows
  and the Start / Stop / Restart buttons act on. Anything that is not a single
  systemd word falls back to the default.

## Security

- The admin token never enters the bar process. The only request the plugin
  makes is `GET /healthz` (to the configured `baseUrl`); the dashboard asks
  for the token in the browser.
- `commands` lists exactly what runs: `systemctl`.
