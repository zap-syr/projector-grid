# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Projector Grid is a Flutter **desktop** app (Windows + macOS only) for controlling and monitoring multiple
Panasonic projectors over a local network. It talks two protocols: **NTCONTROL** over TCP to each projector,
and **OSC** over UDP to/from show-control systems.

See `DEVELOPMENT.md` for the contributor-facing setup guide; this file is the quick reference for working in the code.

Design plans and research notes (`*_PLAN.md`, `REVIEW_BACKLOG.md`, …) live in the owner's private
`projector-grid-notes` repo, checked out next to this one (`../projector-grid-notes/`): plans in
`plans/`, research in `research/`, `ROADMAP_PLAN.md`, `REVIEW_BACKLOG.md` and `HANDOVER.md` in the
root. References like `projector-grid-notes/plans/EDGE_BLENDING_PLAN.md` point there; a fork
doesn't have them.

### Agent skills

- **In this repo** (`.claude/skills/`): `projector-grid-visual-rules` (the UI rules; they win over
  `flutter-desktop-ui`) and `flutter-windows-gui-check` (a live check of the running Windows app
  against the projector simulator, through the notes repo's `tools/gui/pg_gui.ps1`; only when
  the owner has said the desktop is free).
- **From the owner's private `my-skills` marketplace**, enabled in the owner's
  `.claude/settings.local.json`: `flutter-desktop-arch` and `flutter-desktop-ui` (plugin
  `flutter`), `panasonic-ntcontrol` (plugin `projectors`). A fork doesn't have them. Without
  them, use this file (Network protocols, Deliberate deviations), the comments in
  `panasonic_protocol_service.dart`, and Panasonic's command list for the projector model.
  Never guess an NTCONTROL command string: take it from that list or ask.

## Commands

```bash
# First clone / after pulling changes to @riverpod or @freezed files
dart run build_runner build --delete-conflicting-outputs
dart run build_runner watch --delete-conflicting-outputs   # auto-regen during active work

flutter run -d windows        # or: -d macos
dart analyze --fatal-infos .  # must be clean before committing; runs riverpod_lint
# Suppress a riverpod_lint finding with `// ignore: riverpod_lint/<rule>` (the plain rule
# name does not work), above the doc comment if the member has one.
# (on Flutter 3.50 `flutter analyze` and `dart analyze lib test` report riverpod_lint too,
# but CI and this file keep `dart analyze --fatal-infos .`, the gate checked since 3.47)
dart format .                 # must be run before committing
flutter test                  # full suite: test/unit, test/providers, test/widgets
flutter test test/unit/telemetry_parsing_test.dart   # a single file
# What a PR's CI runs for the commits since <rev>: the list in <file>, the reason on stdout
dart run tool/select_tests.dart --base=<rev> --shard=1/1 --out=<file>

flutter build windows --release
flutter build macos --release

# Device setup values (gitignored secrets.json, see secrets.example.json): add
# --dart-define-from-file=secrets.json to run / test / build. Without them setup of new
# projectors is off and the captured-packet tests skip. Local release: tool/build_release.ps1
```

```bash
# Web Access page (web_ui/, Svelte 5 + Vite; Node 24.15+) — run inside web_ui/
npm ci
npm run dev:mock      # page + fake API from mocks/, no app needed (PINs 1234 / 5678)
npm run dev           # /api proxied to the running app on :8080
npm run gen:api       # after editing api/openapi.yaml → src/lib/api/types.gen.ts
npm run check && npm run lint && npm test   # all must pass before committing
npm run build         # → ../assets/web/ (gitignored; the app bundles it)

# After changing a Web API JSON shape: rewrite the golden fixtures the web contract test reads
flutter test --update-goldens test/unit/web_api_dto_test.dart

# After changing what a panel item shows: rewrite the fixture the web page's test reads
flutter test --update-goldens test/unit/panel_faces_fixture_test.dart
```

Code generation is mandatory: every `@riverpod` provider and every `@freezed` model has a generated
`.g.dart` / `.freezed.dart` sibling. **Never edit generated files.** If a build fails right after pulling,
re-run `build_runner` first.

### Tests (`test/`)

- `test/unit/` pure logic, `test/providers/` Riverpod (`ProviderContainer`), `test/widgets/`
  widget tests; shared fakes and harnesses in `test/helpers/`.
- Network is always faked: override `protocolServiceProvider` with `FakeProtocolService`.
  Only `test/unit/protocol_service_test.dart` touches sockets (a loopback
  `FakeProjectorServer`).
- **Any test that builds a provider or the app must call `useTempConfigDir()`** — otherwise
  it reads and can overwrite the real user's settings in the platform config dir.
- Widgets branch on `defaultTargetPlatform == TargetPlatform.macOS`, never `dart:io` `Platform.isMacOS`:
  tests run as a non-Mac target on every host, so the macOS CI runner sees the same tree as Windows.
- Keep logic testable by putting it in pure functions under `domain/` (see
  `telemetry_parsing.dart`, `geometry_values.dart`, `schedule_due.dart`) rather than private
  widget/notifier methods.
- On the dev laptop `flutter_tester.exe` can crash with the same Dart VM profiler AV as the
  debug app (see below) — a batch of "did not complete" tests with no error. Rerun, or use
  `flutter test --concurrency=1`.
- CI (`.github/workflows/ci.yml`) runs codegen, `dart format --set-exit-if-changed lib test`
  and `dart analyze --fatal-infos .` once on Linux (`Format and analyze`), and `flutter test`
  in shards of whole files on each of Windows and macOS (the count is `SHARDS` in the `plan`
  job) with `--concurrency` set to the core count (by default it is half the cores). The jobs
  `Test (windows-latest)` and `Test (macos-latest)` only gather those results: they are the
  names branch protection requires, so keep them when changing the jobs, also while the macOS
  shards run on `macos-26-intel`. A `web` job checks `types.gen.ts` matches `openapi.yaml`,
  then `check`, `lint`, `test` and `build` in `web_ui/`. The release workflow builds `web_ui/`
  before the Flutter build.
- **A pull request runs only the test files its change can reach** (`tool/select_tests.dart`:
  the import graph of `lib/`, `test/` and `tool/`); `main` and the release run all of them,
  and only the release tests on ARM Macs (`inputs.release`). So run the full `flutter test`
  locally before a PR. Everything runs too when the graph does not cover a changed file
  (dependencies, assets, fixtures, the CI, a deleted source, a `lib/` file no test imports);
  `isHarmless` lists what is skipped. **A test that reads repo files by path** (scans
  sources, reads a file under `web_ui/`) must be in `alwaysRunTests`, else
  `test/unit/select_tests_test.dart` fails.
- CI and release pin Flutter 3.50.3 (`flutter-version`, four steps in the two workflows);
  move all four together. macOS release builds are Apple Silicon only
  (`flutter config --enable-macos-arm64-only` in `release.yml`).

### Standalone protocol scripts (`tool/`)

`tool/*_test.dart` are **not** `flutter test` files — they are manual integration scripts run with
`dart run tool/<name>.dart`. Several have hard-coded projector IPs / OSC ports near the top that you edit
before running. `tool/osc_test.dart` requires the app to be running with OSC enabled.
`tool/projector_simulator.dart [count]` is the opposite direction: it runs fake projectors on
127.0.0.1…N (port 1024; `--base=<ip>` starts elsewhere, e.g. LAN-looking addresses for screenshots) and writes a matching `.pgrid` to the temp dir — open it in the app to
test polling, controls and Alignment mode without hardware (macOS needs `lo0` aliases, see its header).
It also takes `ERRS2` error codes for alert testing: `--demo-errors` at start, or `err 3 F305` /
`clear all` / `list` typed into its console while it runs.
`tool/svg2png/` is a Node helper (`npm ci` in it first) that renders `assets/launcher_icon/preview.svg` to
`app_icon.png`; `tool/generate_icon.dart` draws the same file in Dart.
The Python scripts that film a projector's Keystone / Curved Correction, fit the reference model of the
Geometry preview and write its test fixture are in `projector-grid-notes/tools/geometry_measure/`
(plan: `projector-grid-notes/plans/GEOMETRY_PREVIEW_PLAN.md`).

## Architecture

### Layering

Feature-first under `lib/features/workspace/`:

- `domain/` — models. `ProjectorNode`, `ProjectorGroup`, `ScheduledTask` are **Freezed** immutable classes
  (add a field → edit `.dart` → run `build_runner`). `CustomCommand` and `LogEvent` are **plain Dart**
  (no codegen; `CustomCommand` has hand-written `toJson`/`fromJson`).
- `presentation/providers/` — all state, Riverpod `@riverpod` codegen Notifiers.
- `presentation/{screens,widgets}/` — UI. `main_workspace_screen.dart` owns the top-level `Shortcuts`/`Actions`
  tree and the window-close flow.

`lib/core/` holds cross-cutting services (protocols, theme, config-dir, embedded OSC docs). `lib/main.dart`
does window setup; `lib/app/app.dart` is just `MaterialApp` + theme.

### State (Riverpod)

| Provider | Responsibility |
|---|---|
| `workspaceProvider` | projector node list, group assignments, undo/redo stack, polling timers, optimistic-update timers (`keepAlive`) |
| `projectStateProvider` | current file path, dirty flag, recent-projects list (`keepAlive`) |
| `protocolServiceProvider` | the shared `PanasonicProtocolService` (`keepAlive`); a provider so tests can override it with a fake |
| `appSettingsProvider` | theme mode, polling interval, OSC port/enabled, which view is active, log panel visibility (`keepAlive`) |
| `oscProvider` | OSC UDP server/client lifecycle (`keepAlive`) |
| `customCommandsProvider` | user-defined commands + auto-generated OSC slugs (`keepAlive`) |
| `eventLogProvider` | rolling event log, capped at 5000 *rows* (`keepAlive`): a batch command or a run of folded repeats is one row however many events it holds (`capLogRows` in `domain/event_log_rows.dart`) |
| `scheduledTasksProvider` | timed/recurring task list + its scheduler `Timer` (`keepAlive`) |
| `selectionProvider` / `pollStatusProvider` | current card selection; per-projector poll-in-flight state (`keepAlive`) |
| `editHistoryStatusProvider` / `statusSummaryProvider` | small derived/selector providers (undo-redo availability for the Edit menu; online/offline/warning counts for the status bar) that dedupe by structural equality so they don't rebuild on every telemetry tick |
| `alertsProvider` | active alerts (`keepAlive`), reconciled from workspace state and the signal watch by pure functions in `domain/alerts.dart` |
| `signalWatchProvider` | Signal lost detection (`keepAlive`): `QVX:NSGS1` every 2 s on powered-on projectors while the rule is on, staggered, at most 16 in flight, skipping nodes `WorkspaceNotifier.isNodeBusy`; logic in `domain/signal_watch.dart` |
| `alertNotificationsProvider` | turns raised alerts into desktop notifications and the alert sound (`keepAlive`), batching alerts raised close together; the services behind it are in `alert_delivery_providers.dart` so tests can fake them |
| `alignmentProvider` | Alignment mode: the focused projector, neighbours/others patterns, and what entry captured so exit puts every shutter and pattern back; holds no widget state so the web page drives it too |
| `remotePreviewProvider` / `previewSignalStatusProvider` | per-projector "Remote Preview" (RemoView) WebSocket feed and its web-UI-driven signal status — see `remote_preview_service.dart` below |
| `preShowProvider` | one projector's Pre-show state while a Remote Preview of it is open in the app or on a web page (not `keepAlive`) |
| `webServerProvider` / `webClientsProvider` | Web Access server lifecycle (`keepAlive`), also the `WebApiSource` its routes read from; the signed-in clients for the status bar and Preferences |
| `monitoringViewProvider` / `monitoringFilterProvider` / `monitoringPanelProvider` | Monitoring layout (saved to `monitoring_view.json`), search and quick filter (session only), the open projector panel |

`workspaceProvider` polls every projector on an interval. Undo/redo snapshots **strip transient telemetry**
before storing and **merge live telemetry back** on restore (`_stripTransient` / `_mergeWithTelemetry`) so
undoing a layout change never rolls back power/temperature readings.

### Network protocols (`lib/core/services/`)

- **`panasonic_protocol_service.dart`** — opens a **new** TCP connection per command and closes it
  right after the response; there is no persistent per-projector socket. Auth = MD5 hash of a
  challenge token. Commands are plain text (`PON` power on, `OSH:1` shutter close). See the
  `panasonic-ntcontrol` skill (`projectors` plugin) for the wire format, the command set per
  model and the connection-concurrency limits.
  The app's instance (`protocolServiceProvider`) is an `IsolateProtocolService`
  (`isolate_protocol_service.dart`) that runs every call on a worker isolate so polling
  doesn't stall the UI — a new public method on the service must be routed there too.
  - **Which method:** `sendCommand()` for control commands (`bool`); `sendRawCommand()` for a
    query where any `ERxxx` means "couldn't get it" (`null`); `sendRawCommandPreservingErrorCodes()`
    when an `ERxxx` reply is data (e.g. `ER401` = no signal) — `null` only on a transport failure.
  - **Adding a telemetry field:** add the query to `pollProjectorTelemetry()`'s `_runBounded` list
    (positional: the `results[N]` index must match), read it with `valueOrNull`, parse it in
    `WorkspaceNotifier._pollSingleProjector`, and add the field to `ProjectorNode` (Freezed) if
    the UI needs it.
  - **Concurrency caps in this app:** polling runs 3 queries per projector at a time, 2 above 40
    projectors (`_telemetryConcurrencyFor`); one-off bursts go in chunks of ≤8 (`_loadCorner()` in
    `geometry_correction_dialog.dart`). Before raising a cap for a model, measure it with
    `dart run tool/projector_stress_test.dart <ip> <login> <password>`.
  - **Keep the wait for the projector's close** (up to 200 ms, before `destroy()`) in
    `_sendSingleCommandEx` when changing the send path — the comment there explains the
    TIME_WAIT port exhaustion it prevents.
- **`osc_service.dart`** — UDP. Inbound: maps OSC addresses to projector actions; custom commands get slugs
  like `/pgrid/all/custom/dynamic-contrast` (or `/pgrid/group/<group-name>/custom/<slug>`). Outbound: broadcasts `/pgrid/status/{online,offline,critical,warning}` to a
  configured send IP/port on every status change (`critical`/`warning` count unacknowledged alerts), and
  `/pgrid/alert/<rule>` / `/pgrid/alert/acknowledged` from `alertsProvider.events`.
- **`remote_preview_service.dart`** — "Remote Preview" (RemoView) live view: a WebSocket client to
  the projector's own web UI (`ws://<ip>:80/remotepreview`, or `ws://<ip>:8080/` on a PT-RZ34K,
  tried in that order — not the NTCONTROL port),
  receiving ~1fps JPEG frames and text status messages. Transport-only, no Riverpod/UI in this
  file — `remote_preview_provider.dart` and `preview_signal_status_provider.dart` wrap it for
  state, `remote_preview_dialog.dart`/`preview_viewport.dart` render it. Full design in
  `projector-grid-notes/plans/REMOTE_PREVIEW_PLAN.md`.

### Persistence

Project files and app settings are JSON in the platform config dir (`app_config_dir.dart`):
`%APPDATA%\ProjectorGrid\` (Windows), `~/Library/Application Support/ProjectorGrid/` (macOS).
Window geometry is persisted separately (`window_prefs_service.dart`), debounced during drag and saved once on close.
`--config-dir=<path>` (`launch_args.dart`) moves all of these, and the logs, to another folder; live
checks of a release build use it so they never touch the real profile, and the app log names the
active folder in a `Config dir:` line at startup.
The macOS build is **not sandboxed** (no `com.apple.security.app-sandbox` in the entitlements), so
saves and `--config-dir` can use any folder and the default config dir is the real
`~/Library/Application Support/ProjectorGrid/`. Releases up to 2.0.1 were sandboxed and kept their
data in `~/Library/Containers/com.projectorGrid.projectorGrid/Data/Library/Application Support/ProjectorGrid/`;
`mac_config_migration.dart` copies that folder (not `logs/`) once at startup, only when the new one does
not exist yet, and never deletes the old one. `--config-dir` is probed with a small file at startup: if it
cannot be written the app prints `Projector Grid: the config dir is not writable: <path> (<reason>)` to
stderr and exits with code 2.

### Window close / quit flow (subtle)

`setPreventClose(true)` is set so the app can show an unsaved-changes dialog before closing.

- `_MainWorkspaceScreenState.onWindowClose` (`main_workspace_screen.dart`) is the **only** place that decides
  whether the window actually closes — it runs the confirm dialog, then `windowManager.destroy()`.
- `_WindowGeometryPersistence` in `main.dart` is a second `WindowListener` that **only ever saves geometry**;
  it must never call `destroy()` or it would race the confirmation dialog and lose unsaved changes.
- macOS system-menu Quit bypasses `onWindowClose`; it comes in via the `projector_grid/quit` MethodChannel
  (`confirmQuit` / `markTerminationApproved`).

### IndexedStack focus quirk

`_WorkspaceBody` keeps a `FocusScopeNode` per view and re-focuses after every Controls/Monitoring switch.
`IndexedStack` wraps inactive children in `Visibility` → `ExcludeFocus`, which otherwise leaves
`primaryFocus == null` and silently kills all `Shortcuts` (Ctrl+A, Ctrl+Z, …). Don't remove the
`_requestViewFocus` post-frame callback.

### Windows debug-mode crash

JIT (debug) builds on the dev laptop can die with an access violation inside `flutter_windows.dll`
(Dart VM `ThreadInterrupter` / profiler stack-walk race). Release builds are unaffected. There is no
workaround in the runner (`windows/runner/main.cpp` is the stock template): rerun the debug app, or
test in a release build.

## Deliberate deviations from the flutter-desktop-arch skill

The `flutter-desktop-arch` skill's generic guidance doesn't match this project in a few places.
These are intentional choices, not gaps to "fix":

- **No routing.** The skill defaults to `go_router` (`app/router.dart`). This app is a single
  window with two views (Controls/Monitoring) switched via `IndexedStack` in
  `main_workspace_screen.dart` — there's nothing to deep-link or navigate between, so a router
  would add indirection with no payoff. See the "IndexedStack focus quirk" note above before
  touching that switch.
- **No `Result<T>`/`Either<Failure, T>`.** The skill's error-handling section recommends wrapping
  data-layer calls in a Result/Either sum type. This project already has a stricter rule under
  Conventions below — no fallback handling or validation for cases that cannot occur at
  runtime — and layering a Result type on top of that would just be ceremony around errors the
  code already isn't meant to swallow. Exceptions propagate to `AsyncValue.error` or get logged
  via `eventLogProvider`.
- **No `path_provider`/`drift`/`Hive`.** The skill recommends `path_provider` for file paths and
  `drift`/`Hive` for persistence. This app hand-rolls its per-platform config directory in
  `app_config_dir.dart` (`%APPDATA%`/`HOME` env vars) and persists everything as plain JSON files
  — there's no relational data or large key-value store that would justify a database dependency.
  Don't introduce these packages when working on persistence.

## Conventions

- One responsibility per provider/widget file. Never mutate state in place — Freezed `copyWith` or a new
  plain-Dart instance.
- Do **not** add fallback handling or validation for cases that cannot occur at runtime.
- Import Material widgets from `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`
  (deprecated since Flutter 3.50). SDK `foundation.dart`, `services.dart` and `widgets.dart` imports stay.
- Comments explain *why*, not *what*.
- Commit subjects are imperative with a prefix: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`.
- The analyzer excludes all platform folders (`windows/`, `macos/`, `build/`, …); only `lib/` and `test/` are linted.
