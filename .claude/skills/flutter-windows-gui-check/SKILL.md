---
name: flutter-windows-gui-check
description: >
  Run a live check of the Windows build of Projector Grid: launch the release exe against the
  projector simulator with an isolated config dir, click, scroll and press keys in the real
  window, and screenshot the result. Use it when a change must be seen or exercised in the
  running app (a new tab or dialog, a send path, a migration on first start), not only in
  widget tests. The live check moves the owner's mouse: run it only when the owner has said
  the desktop is free.
---

# Flutter Windows GUI check

Everything goes through one script in the owner's notes repo:
`../projector-grid-notes/tools/gui/pg_gui.ps1` (its header lists every step and why it works
the way it does). A fork does not have it; there, drive the window by hand.

## Rules

- Only when the owner said the desktop is free; one agent drives it at a time.
- Never the owner's real config (`%APPDATA%\ProjectorGrid\`): always `-ConfigDir` in a scratch
  folder, and check the `Config dir:` line in `<ConfigDir>\logs\app-*.log`.
- Never a real projector: only `tool/projector_simulator.dart`. If `127.0.0.1` is taken by
  another simulator, start yours with `--base=127.0.0.21`.
- Stop only what you started: `pg_gui.ps1 stop`, and the simulator by its task.
- Look at every screenshot with the Read tool before the next step; read coordinates off it
  (window pixels, the title bar included).

## Recipe

```bash
# 1. Simulator (background task); it prints the .pgrid path to open.
dart run tool/projector_simulator.dart 3
```

```powershell
$g = "..\projector-grid-notes\tools\gui\pg_gui.ps1"   # from the repo root
$o = "<scratch>\gui"                                   # state + screenshots

# 2. Launch the build with an isolated config dir; -Project puts the file in Open Recent.
& $g launch -Out $o -Exe "build\windows\x64\runner\Release\projector_grid.exe" `
  -ConfigDir "$o\cfg" -Project "$env:TEMP\projector_simulator_3.pgrid"

# 3. Open the project: the whole menu walk in one call (bringing the window forward
#    closes an open menu, so do not split it).
& $g do -Out $o -Name open -Steps "click 38 62; move 110 221; move 340 221; move 450 221; click 450 221; wait 2500"

# 4. Then one call per check: steps, then a screenshot named -Name.
& $g do -Out $o -Name panel -Steps "click 1403 237"
& $g do -Out $o -Name scrolled -Steps "wheel 1370 600 -10"
& $g do -Out $o -Name selectall -Steps "click 700 600; key 0x11+0x41"
#    Keep a menu or dropdown the last call opened: add -NoActivate.

# 5. Done.
& $g stop -Out $o
```

The coordinates above fit a 1600 x 900 window at 125% scaling; take yours from the first
screenshot.

## Checking what was sent

- The simulator's console log shows every command each fake projector received
  (`127.0.0.1  VPM:CIN -> VPM:CIN`). Read the task's output file to confirm a send.
- App-side files (panel, settings, logs) are in `-ConfigDir`; read them to confirm what was
  saved.
- Before a destructive step (delete, overwrite, Save over a file), screenshot first and
  confirm the target is inside the scratch folder.
