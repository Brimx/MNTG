# MNTG in Qt 6 and Quickshell

[Español](README.es.md)

The current revision separates the bar into workspaces, clock, and status.
Selected buttons use ivory paper, ink, and an accent mark. Current visual
composition and decisions are in [Patterns and decisions](REFERENCIAS.md).

![Preview with simulated data](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/preview.webp)

## Tests without opening windows on the desktop

From this folder, `./preview.sh` runs Qt Quick Test offscreen
(`tst_preview.qml`, `tst_surface.qml`, `tst_notices.qml`, `tst_tray.qml`,
`tst_connectivity.qml`, `tst_displays.qml`, and `tst_fixes.qml`) in a temporary directory,
leaving no captures in the tree. To regenerate the gallery's 76 captures,
run `python3 tools/build_gallery.py` from the repository root.
`python3 -B test_shell.py` tests Quickshell IPC, Live loading, and the preview,
plus REC indicator changes through an atomic file. It uses temporary paths and
a temporary bus. Warnings from offline backends are intentional in this second
test. It does not use real Wayland layers. Local Quickshell was built with Qt
6.12.0 and warns about possible incompatibility with the 6.12.1 runtime.

## Session

The [supervisor](../sesion/README.md) provides paths and the MNTG session
environment. `shell.qml` is launched from the supervised session. The
notification server and connectivity actions belong to MNTG; controls act on
real hardware when the session is enabled.

- Super+A and the status group toggle Control. Super+N shows notifications.
  Escape goes back one level when the panel has focus. IPC `desktop` offers
  control, session, alerts, close, current, ready, rec, and restartShell.
- Fixed 32 px bar with centered clock, workspaces, REC indicator, status, and
  lock. Workspaces 1 to 5 remain available even when empty. Other active
  numbered workspaces are added when width permits. The clock opens Activity.
  While recording, REC shows the elapsed time, as do the floating indicator,
  the Control tile, and the Gamebar button. It comes from `started` in
  `mntg-recording.json`.
- Notices use a temporary list with no persistence and a Do Not Disturb mode
  with per-app exceptions. Clicking the body of a notice runs its primary action
  (for MNTG notices, opening the screenshot or video), with up to three buttons
  below. In the center, Enter or Space activate the focused body.
- A critical notice passes through Do Not Disturb, does not close on its own
  (dismiss it with ×), and the next one does not cover it. It does not pop up
  while the screen is locked or another panel is open.
- Plugging or unplugging the charger immediately shows a notice with the active
  profile, updated if the profile changes within the next 10 s.
- Control lets you toggle radios, adjust brightness and audio, mute output and
  microphone, and check battery and profile. Keep-awake, lock, and recording
  depend on optional services. The gear opens [Settings](#mntg-settings).
  Session groups lock, suspend, log out, restart, and shut down in a column,
  each with icon and name;
  `Ctrl+Alt+Del` opens its panel directly, and each acts on the first click.
- The first bar uses the default output. Per-monitor bars, mixed scaling, layer
  focus, device testing, and service recovery are still pending. The wave
  background exists only in Preview.qml.
- The five interface fonts are included in `assets/fonts` with their licenses
  (Stack Sans and IBM Plex OFL; Phosphor MIT) and are loaded only in the MNTG
  process.

## Layers and focus

The bar and the `desktop` and `drawers` IPC share ScreenState. Available views
are `control`, `clock` (Activity), `alerts`, `toast` (notice without keyboard),
`overview`, `clipboard`, `emoji`, `appearance`, `gamebar`, and `launcher`. The
bar can hide; while recording with the bar hidden, a small clickable REC
indicator (`RecPill`) shows the elapsed time, steps aside after 4 s, and returns
when the pointer reaches the bottom-right corner. Other drawer-reserved names
keep state for exclusion tests, with no surface or content yet.

Panels is shared by the lab and Preview. Escape cancels a confirmation,
deselects the device, goes back from detail, or closes. Opening travels 8 px in
150 ms unless reduced motion is enabled. Closing releases the keyboard
immediately. Locking depends on state published by `energy.py`. Fullscreen
detection follows the normal or special workspace of the bar's output.

In TTY, open an application with editable text and verify that bar gaps pass
clicks through. Open Control, traverse it with Tab and Shift+Tab, test Escape
by levels and outside click. Verify that typing returns to the application and
that a brief notice does not interrupt the keyboard. Repeat with fullscreen,
special workspace, and lock. Confirm that no panel or password reappears when
returning.

## Surface Engine

`SurfaceWindow.qml` groups the bar, main panel, bottom picker, and OSD into a
single transparent surface per screen (`Variants` over `Quickshell.screens`).
The window covers the output without reserving extra space. The mask limits
input to the bar and controls. Free monitor corners remain square.
`SurfaceFrame.qml` keeps a 0 px perimeter. It only draws inward curves up to
12 px with the neighboring surface material. The frame hides when the bar is
disabled, the session is locked, or fullscreen is active on that output. It is
kept while the bar is auto-hidden. `SurfaceReserve.qml` is a separate 1 px
minimum layer with `exclusiveZone: 32` to keep the stable reserve without
input. `SurfaceSensor.qml` is the 2 px trigger layer when the bar is hidden.

- **Registration and layout** (`SurfaceEngine.qml`, `SurfaceLayout.js`): each
  view declares origin, desired size, minimum, priority, progress, input,
  reserve, focus, and model. The solver computes in logical coordinates with
  base widths 820/622/1120 (55/45)/620 and side width 360–428. If the side
  panel invades the center area, it shifts the group to free space; if the
  minimum does not fit, it suspends the previous view while keeping its model.
  On vertical overlap it first reduces movable slack down to the protected
  minimum and only then uses alternate views. It never leaves two active views
  overlapping.
- **Contact** (`SurfaceMath.js`): measures vertical gap `g` and overlap `w`
  with bar islands; joins at `w >= 32` and `g <= 6`, separates only above
  `g > 14`. When joining, it aligns both edges to the same physical coordinate
  and computes inward shoulders with radius up to 12 px bounded by half the
  adjacent edge. Equal widths generate no shoulders and different outputs
  never join.
- **Contour and joins**: horizontal bands, interval union, perimeter per
  connected component, and removal of internal edges. `SurfaceSilhouette.qml`
  reuses `SurfaceFrame.qml` curves on bar-panel joins, without displaced
  shadows; internal controls get no curve. `SurfaceRegion.qml` approximates
  the same geometry with conservative interior bands from physical pixels
  (48 bands), excluding shadow, gaps, and decoration.
- **Motion and focus**: 240 ms opening with travel from the edge, 167 ms
  closing starting from current progress, reduced motion goes directly to
  final geometry, and no per-frame timers at rest. Focus is stored as an
  identifier (`search`) and restored on the current view, not as a reference
  to a destroyed view. During closing, the panel remains visible with
  `pageOverride` in `Panels.qml`.
- **Multi-panel coexistence** (`SurfaceViews.js`, `ScreenState.qml`,
  `SurfaceSlot.qml`): the bottom picker (`clipboard`, `emoji`, `launcher`) and
  a top companion view (`control`, `alerts`, `clock`) can be open at once.
  `page` keeps the main view and `companion` the bottom view; `closePage`
  closes only one layer and promotes the other. Each `SurfaceSlot` keeps its
  model and query even if the engine temporarily suspends geometry; focus
  belongs to search when a bottom picker is open, and the audio meter has a
  single owner. Other views remain exclusive. `drawers list`,
  `drawers closePage`, and `drawers isOpen` reflect the real state.
- **Visible contact** (`SurfaceContacts.qml`). A white accent with a dark
  hairline marks the joined span between bar and panel or between two stacked
  panels. It is computed over effective overlap without adding input regions.
  Control and Activity keep their height when sharing space with a scrollable
  picker.
- **Interactive OSD** (`Osd.qml`): appears on the left edge, vertically
  centered, on volume, brightness, or mute changes, when passing over the side
  sensor, or with `drawers toggle osd`; it stacks a dynamic icon, vertical bar
  filled from the bottom, and percentage, and uses `—` when data is missing.
  Hover mode requires staying 220 ms on the sensor, shows volume and
  brightness, and lets both be dragged without collapsing to one metric; it
  hides on leave or after 1.3 s without activity. Single-metric automatic mode
  also supports click and drag, pauses hiding while held, and closes after
  1.2–1.8 s without interaction. The engine can suspend it when there is no
  room.

`Preview.qml` uses the same `SurfaceEngine` and `SurfaceSilhouette` to position
panels, so captures show bar-panel joins and engine shoulders. `surface.png`
adds a demonstration with Control + Clipboard and the OSD on the same surface.

`./preview.sh` now runs `tst_preview.qml` and `tst_surface.qml`. Tests cover
`g = 5/6/10/14/15`, `w = 31/32`, inverted widths, a monitor removed during
opening, scales 1/1.25/1.5/2, gaps with zero clicks, excluded shadows, two
panels with vertical split, clean private text, reserve with hidden bar,
multi-panel suspension and search focus, inputless OSD, and declared 2 px
sensors. **Pending in TTY/Wayland:** validate real loading of
`SurfaceWindow`/`SurfaceReserve`/`SurfaceSensor`, click pass-through on the
mask, outside focus, seam, multi-panel coexistence on a real screen, and
consumption. **Reminder:** the UI still has one main visual instance per
screen; the engine solves several and preserves suspended models, but current
wiring covers main + bottom picker + OSD. The offscreen backend does not load
`PanelWindow`.

### TTY validation · Surface Engine

In the isolated session, with `MNTG_SHELL` pointing to the lab instance:

```bash
qs ipc -p "$MNTG_SHELL" call drawers toggle clipboard
qs ipc -p "$MNTG_SHELL" call drawers toggle control
qs ipc -p "$MNTG_SHELL" call drawers list
qs ipc -p "$MNTG_SHELL" call drawers closePage control
qs ipc -p "$MNTG_SHELL" call drawers closePage clipboard
qs ipc -p "$MNTG_SHELL" call drawers toggle osd
qs ipc -p "$MNTG_SHELL" call drawers toggle bar   # hide and test the 2 px sensor
```

Check: (1) Control and the bottom picker coexist when they fit; on a short
screen the top view can be suspended, but the picker query is preserved.
(2) Type in the picker, click or interact in Control, and verify that the
query and search focus remain; Escape closes only one layer. (3) The
bar-panel seam shows no double shadow or line and clicks in gaps pass through.
(4) The OSD is visible over the desktop and over fullscreen, does not
intercept clicks or keyboard, and shows `—` without data. (5) Hiding the bar
leaves only a 2 px sensitive strip at the top; a click there reveals it.
(6) Repeat with scales 1/1.25/1.5/2, monitor disconnected during opening,
fullscreen, lock, and `--reduced-motion`; open/close 30 times and compare idle
memory/CPU.

## Atmosphere and relief

The visual revision applies relief, atmosphere, and focus principles to MNTG's
paper/ink identity:

- **Tokens** in `Ink.qml`: `paperLift` 3 / `paperLiftSmall` 2,
  `paperCantoWidth` 2, `focusRingWidth` 2 + `focusRingOffset` 2,
  `selectionBarWidth` 2, `rowDividerWidth` 1.5, radii 0/3/6/999, hard shadows
  `shadowInk`/`shadowInk2`, `accentHalo`, `rowDivider`, `hover`, and
  purpose-based durations 90/120/167/200/300 ms. `textureIntensity` supports
  `subtle` (0.18), `normal` (0.34), and `vivid` (0.52).
- **`Atmosphere.qml`**: linear wash + broad radial glows + 2 px bottom rim;
  supports `seigaiha`, `grain`, or `none`. Painted once per size on Canvas,
  with no per-frame timers. `InkSurface` uses `none` by default: Seigaiha
  texture remains as a subtle background only in Settings, Launcher, Clipboard,
  and Emoji; the bar, Control, Activity, Overview, cards, and other surfaces
  use a flat background with relief/glows. `Paper.qml` keeps its own grain.
- **`InkSurface.qml`**: `Rectangle` with atmosphere behind content; used by
  Panels, Control, Activity, Clipboard/Emoji, Overview, Appearance,
  Gamebar/OSD, PinEditor, bar, Settings, and Launcher (subtle Seigaiha only in
  Settings, Launcher, Clipboard, and Emoji).
- **`FadeHairline.qml`**: horizontal gradient hairline transparent → halo →
  center → halo → transparent; used below the Settings header.
- **`Paper.qml` and `Tap.qml`**: paper with warm wash, grain, and edge; buttons
  with 3 px hard shadow (2 px compact), second layer on standard buttons, 2+2
  outer focus ring, and 2 px selection mark. Navigation bar and launcher use
  the 2 px side mark.
- MNTG keeps its Ink, Engraving, Fixed, Vivid, and Monochrome appearance modes
  and their tokens.

`./preview.sh`, `test_launcher_ui.py`, and `test_settings_ui.py` run offscreen
tests; the gallery is regenerated with `tools/build_gallery.py`. **Pending in
TTY/Wayland:** validate atmosphere, relief, text contrast, and real performance.

## Overview

![Overview grid simulation with two outputs and four special workspaces](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/overview.webp)

Overview opens directly to the grid without a header. Tab switches to the next
monitor. The [Performance](https://github.com/Brimx/MNTG/blob/gallery/screenshots/activity-performance.webp) tab
opens from the clock, in Activity. It shows load, capacity, per-interface
traffic, battery, and maximum temperature. Leaving the tab unloads the
monitor. Settings keeps detailed processes and sensors.

Super+Tab, the top touchpad tap, and the + button toggle the view. IPC is
`qs ipc -p "$MNTG_SHELL" call overview toggle`. It uses the same Quickshell
process. It works on the focused monitor. Switching monitors activates its
current workspace.

- Numbers 1 to 0 select the workspace in the current block of ten. Arrows,
  HJKL, and wheel navigate. Empty rows are hidden except the active row. Enter
  and Escape close. Navigation changes the real workspace.
- Click a window to focus it, middle-click to request close. Drag between
  existing normal and special workspaces. Movement checks identity, direction,
  monitor, source workspace, and destination. Shift + number moves the active
  window, in addition to desktop Lua shortcuts.
- Windows come from Hyprland. Thumbnails use static ScreencopyView with each
  window's Wayland object. Up to 20 visible captures are prioritized by focus
  history. The limit is count, not GPU bytes. If the compositor does not
  deliver an image, geometry with an icon or initial is kept. Closing or
  locking unloads the view. The simulation draws local examples without
  capturing the desktop.

### TTY validation

In the lab, verify the ASCP1200 top tap, 10 → 11 → 20 switching, and outside
close. Test a disposable window for middle-click. Check geometry at different
scales, an inactive output, and a special workspace. Drop onto a special
workspace and repeat while removing the window or disconnecting the output
during the gesture. Verify lock, fullscreen, and focus return. Measure memory
after opening and closing 30 times and confirm that images are no longer
captured at rest.

## Clipboard and emojis

Both pickers appear centered on the bottom edge. Show preview and Hide preview
toggle the side detail without losing selection. Clipboard starts with detail
open and emojis with the full grid. Each panel remembers its choice until
Quickshell restarts.

**Super+V** opens history and **Super+.** opens emojis and symbols. Super+Space
keeps keyboard layout switching. With the lab running, IPC targets are
`drawers toggle clipboard` and `drawers toggle emoji`. The bottom picker can
coexist with Control, Activity, or Notices as a top panel; it unloads on close,
lock, or fullscreen.

![Simulated history](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/clipboard.webp)

![Simulated emojis](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/emoji.webp)

Typing filters with fuzzy matches. In the clipboard, ← and → move across
sections when the cursor is at the edge of the text; Ctrl+← and Ctrl+→ always do,
emojis included. Shift+↑↓ or Ctrl+click mark several entries, Ctrl+A marks all,
Delete asks for confirmation, and Enter removes them. Up and down change selection. Enter, double click, or Copy places the
entry in the Wayland selection. Pasting is handled by the application. Escape
cancels a confirmation, clears the filter, or closes the view. In emojis, Load
more expands the limit in batches of 300. Up to 24 recents are kept.

In history, Open requires an explicit action on an HTTP(S) link or a supported
local path. The text view reaches 4000 characters. Images up to 4 MiB are
delivered as embedded data without creating disk thumbnails. Delete and Clear
history require separate confirmation. Clear also affects entries outside the
filter. Pause prevents saving new entries and keeps existing history. The
maximum row limit applies to what is shown, not capture. See
[storage and dependencies](../sesion/README.md#history-catalog-and-external-applications).

### Pending check in Wayland

In TTY with the isolated lab, verify both shortcuts and focus return. Copy and
paste text, an image, and a composed emoji between two test applications. Use
a test URL and temporary path for Open. Confirm that pause prevents saving new
entries. Test Escape in both dialogs, deleting one entry, clearing the
temporary database, and locking with the panel visible. Measure key-to-draw
latency and check real glyphs and scales.

## Appearance and wallpapers

![Selector with simulated landscapes](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/appearance.webp)

The selector palette is computed from a thumbnail up to 320 px. The applied
image keeps its original resolution. The catalog loads visible images on
demand and the launcher keeps up to 24 previews during the query.

From Control → Settings → Appearance or via
`qs ipc -p "$MNTG_SHELL" call drawers toggle appearance` in the lab. It uses
the wallpaper folder of the user starting the supervisor, by default
`~/Imágenes/Wallpapers`. Another folder can be set with `MNTG_WALLPAPERS`.
Static local images in subfolders without symlinks are supported. The catalog
writes thumbnails to `$XDG_CACHE_HOME/mntg/wallpapers`. Navigating and changing
the palette does not write the wallpaper or configuration.

- Filter by name and move through the carousel with arrows, Home, and End.
  Space with an empty field or clicking the sample zooms the image. Escape
  returns from zoom or discards the draft.
- Choose Ink, Engraving, Fixed, Vivid, or Monochrome. Fixed preserves the scheme
  while moving through other images. Click a color sample to edit its hex
  value. The circular arrow resets that role and Reset removes manual
  adjustments.
- Enter or Use wallpaper confirms the image and palette for all screens, with
  cover framing. The shell only updates wallpaper and colors after
  confirmation. Undo toggles to the previous revision. Originals must remain
  available and unmodified. The first Undo returns to the initial state without
  a custom wallpaper.
- Contrast between palette text and background (4.5:1) and between focus and
  surface (3:1) is checked. A simultaneous revision or content change cancels
  the operation. Private files are restored if publication or reload fails.
  The lab uses ephemeral XDG paths. Other applications' appearance is not
  changed.

### Pending graphical verification

In TTY, validate in Hyprland the inputless background layer, framing at
different scales, borders, group bar, shadow, and focus return. Compare the
palette before and after Undo. Check entry from the bottom and detail toggling
in both pickers. Measure memory and CPU before considering video.

## Gamebar

[Simulated view](https://github.com/Brimx/MNTG/blob/gallery/screenshots/gamebar.webp). Control includes a Gamebar
shortcut. Super+G opens or closes Gamebar on the active monitor. Escape closes
it. The panel supports fullscreen and is dismissed on lock. Super+Alt+G keeps
the jump to workspace 10.

- **Game mode** saves animations, blur, and shadows of that Hyprland instance.
  A second press restores those values. Opening or closing Gamebar preserves
  the mode.
- **Capture** closes the panel before copying the active screen to the
  clipboard. **Record** uses the optional recording service with REC.
- The empty field edits the general limit. Type an ID and choose a limit to
  save an exception. The cross next to the field returns to the general profile
  and keeps the exception. Free removes the limit. The value applies on the
  next [instrumented start](../sesion/README.md).
- MangoHud shows FPS inside the game and writes private logs in
  `$XDG_RUNTIME_DIR/mntg/mangohud` when launched with `gamebar.py run`. Gamebar
  reads real telemetry (MangoHud CSV or runtime JSON with 5 s expiry) to show
  current FPS, frametime, average, 1% low, and mini chart; without recent data
  it returns to "—" without estimating. Validate focus, capture without panel,
  REC, and the counter with a real title in Wayland.

## Desktop and windows

Right-click on a free background area opens the
[monitor menu](https://github.com/Brimx/MNTG/blob/gallery/screenshots/desktop-menu.webp). The window is placed in
the output's local coordinates. It supports arrows, Home, End, Enter, Escape,
and closes when focus is lost. Terminal and Thunar use the XDG desktop or the
lab's home directory. Random wallpaper is previewed before applying.
Wallpapers remain shared across outputs. Displays opens the query page.

[Windows and rules](https://github.com/Brimx/MNTG/blob/gallery/screenshots/desktop-windows.webp) lets you preview
border and corners, enable shadow and blur, and choose which groups of new
windows go to their special workspaces. Restore prepares the initial values.
Apply saves and reloads Hyprland. If reload fails, the previous configuration
is recovered.

In TTY, check the four background edges and a gap between tiles, with a
secondary output on the left and mixed scaling. Verify right-click in
applications, outside close, lock, fullscreen, monitor switching, window
restoration, and opening Thunar.

## Activity and audio

The [Weather](https://github.com/Brimx/MNTG/blob/gallery/screenshots/weather.webp) tab queries the chosen
location. Search sends the name and selecting a result activates the query by
coordinates. Disabling keeps the location so it can be re-enabled. The view
uses the next 24 hours from the reading time and seven days of highs and lows.
The pointer and arrows traverse the chart. Hours are local to the destination.
The panel warns when using old data. There is no resident service.

Forecast from [Open-Meteo](https://open-meteo.com/) and places from
[GeoNames](https://www.geonames.org/), with rounded values and derived charts
under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Check the
[API terms](https://open-meteo.com/en/terms) before distributing.

The clock opens Music when a player exists and
[Calendar](https://github.com/Brimx/MNTG/blob/gallery/screenshots/calendar.webp) otherwise. Calendar works without
network or an agenda. Arrows move by day or week, Home and End go to Monday
and Sunday, Page Up and Page Down change month, and Shift with those keys
changes year. Today returns to the local date. Changing day keeps a selection
different from today.

The clock opens [Activity](https://github.com/Brimx/MNTG/blob/gallery/screenshots/activity.webp). Transport
remains visible in [Lyrics](https://github.com/Brimx/MNTG/blob/gallery/screenshots/lyrics.webp) and
[Equalizer](https://github.com/Brimx/MNTG/blob/gallery/screenshots/equalizer.webp). With compatible MPRIS,
playback can be scrubbed from the track or a synchronized line. The meter shows
output peaks and can include other applications.

The [mixer](https://github.com/Brimx/MNTG/blob/gallery/screenshots/mixer.webp) lets you change devices, balance,
mono, volume, and per-stream destination. To remove the filter, disable mono
and apply flat bands. If the output changes while editing, verify the
destination before applying again. Validating routes and sound with hardware is
still pending.

Main titles and quick control names use Stack Sans Notch. Preferred monospace
font is JetBrainsMono Nerd Font Mono. If unavailable, IBM Plex Mono is used.

## Launcher 06

[Simulated view](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher.webp) ·
[Pinned organization](https://github.com/Brimx/MNTG/blob/gallery/screenshots/pins.webp) ·
[Carousel](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-walls.webp)

Releasing left Super makes Hyprland send `drawers toggle launcher`. The bottom
`apps` picker uses SurfaceWindow and can coexist with Control. Type to search
by name, alias, keyword, or category. Ctrl+Tab toggles Recents and A–Z. Arrows
and Enter select and open. Escape goes back by levels.

- With an empty search, ← and → move through pins; ↑ from the first row enters
  them and ↓ returns to the list. Enter opens the selected pin or folder.
- Right-click, Ctrl+Enter, Shift+F10, or the Menu key shows open, numbered and
  special workspaces, follow, desktop actions, pins, locations, and recents.
  Show location opens the folder in Thunar, with xdg-open as fallback. The
  path can also be copied. Ambiguous executables show the reason.
- The pencil edits a pin draft with single-level folders, drag, keyboard, and
  undo. The gear changes initial tab, history, and rows. Preferences and up to
  30 recent IDs live in private XDG. The temporary lab discards this data on
  exit.
- Type `>` to see commands in English. Actions resolve inside the launcher. Add
  text to filter and press Esc to go back.
- [`> wallpaper`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-walls.webp) or `> wall` shows a
  horizontal row of wallpapers. [`> theme`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-theme.webp)
  shows the five variants of the applied wallpaper. If there is no wallpaper
  yet, Enter opens the gallery. Use ← and →, wheel, or click to preview. Only
  Enter saves. Esc or close cancels the preview.
- [`> power`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-power.webp) shows power profiles in
  a row. Use ← and → and confirm with Enter. The system receives a request via
  Power Profiles Daemon. The launcher checks the result on the Vivobook and
  flags unconfirmed components. Power policy is queried in
  `sesion/adapters/power_status.py`.
  [`> audio`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-audio.webp) shows volume and mute
  for each output and microphone. Choose with ↑ and ↓ and press Enter to
  activate the profile or change the default device.
- [`> monitors`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-monitors.webp) queries active
  displays, resolution, refresh rate, scale, and position. Enter refreshes
  data.
- The catalog is read on open. Hot updates while open, reliable single-instance
  detection, and checking launch in Wayland with Steam, Flatpak, terminal,
  scales, and Super combinations are still pending. Windows are not moved by
  title.

From quickshell, `python3 -B test_launcher_ui.py` runs the launcher and editor
offscreen in addition to the general `./preview.sh` tests.
`python3 -B test_shell.py` validates reading a temporary catalog over IPC. Test
mode simulates launches and locations.

## MNTG Settings

Super+I and the Control gear open the same window. Wi-Fi, Bluetooth, battery,
audio, and display details have a shortcut to their page. MNTG IPC offers
`desktop settings` and `desktop settingsPage`. In the lab, size is stored in
`$XDG_CONFIG_HOME/mntg/settings-window.json`. On lock the window closes and
drafts are discarded without applying.

Pages share a centered column (up to 900 units; 1280 for Appearance,
Displays, Performance, and Storage) with titled sections. Shortcuts are listed
one per row, grouped by category.

Ctrl+F searches by option or synonym. Arrows and Enter open the result. Back
and Alt+← return from details and traverse section history in the wide window.
Escape goes back or closes. Reducing width below 860 logical units alternates
index and page. The window starts at 960 × 660 if there is space. Interface
preferences belong to MNTG's private environment.

| Group | Page | Scope in this version |
|---|---|---|
| Personal | [Appearance](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-appearance.webp) | Gallery, color modes, palette editing, apply, and undo. Session reduced motion and persistent [texture intensity](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-texture.webp). |
| | [Panels](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-panels.webp) | Bar visibility, auto-hide with top threshold (`4/6/10/16 px`), unified or island bar compatible with Surface Engine, density, history, preferences, and launcher pin editor. |
| | [Notifications](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-notifications.webp) | Temporary or indefinite Do Not Disturb, notice duration, and apps allowed through Do Not Disturb (chosen among those that have notified). [Critical](https://github.com/Brimx/MNTG/blob/gallery/screenshots/notices-critical.webp) notices always pass through, and their [pop-up](https://github.com/Brimx/MNTG/blob/gallery/screenshots/notices-critical-toast.webp) does not expire. All persist in `shell.json`; a timed mute keeps its end time across shell restarts. Nothing is shown while locked. [Grouped center](https://github.com/Brimx/MNTG/blob/gallery/screenshots/notices.webp) with in-memory history (100/25 per app), actions, and [collapsible tray](https://github.com/Brimx/MNTG/blob/gallery/screenshots/tray.webp) in the bar. |
| | Shortcuts and gestures | [Gestures](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-gestures.webp) shows five ASCP1200 touchpad zones and gestures configured in Hyprland. Selecting a zone explains its function without running it. Keyboard keeps the filterable query. These can be customized, by capture or typing, with [conflict detection](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-shortcut-conflict.webp): Settings, Project, clipboard, emojis, Control, F12, Super+Shift+S (when `hyprpicker` is present), Super+Shift+Alt+S, Super+Alt+O, Super+Shift+C, and Super+Tab. Each can be restored on its own, and **Restore all** asks for confirmation. A lone F key can only replace another F key. Original combinations are reserved for restoring them. |
| | [Captures](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-captures.webp) | Screenshot and recording folders (typed or with **Choose…**, labeled *Elegir…*), save or copy only, notice, and automatic editing with swappy. Stored in `capture.json`; `MNTG_SCREENSHOT_DIR` and `MNTG_RECORD_DIR` take precedence. |
| | [Applications](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-apps-theme.webp) | Private profiles for Firefox (`userChrome.css`, `userContent.css`, `user.js`) and Thunar (GTK 3/4 overlay, settings, and private fonts). Enable prepares files; Remove deletes them. Does not touch global GTK/Qt, GSettings, MIME, or shared profiles. |
| Hardware | [Displays](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-displays.webp) | Interactive map with drag/keyboard, mode, sharp scaling, rotation, mirroring, profiles, and 30 s reversible test countdown. [Project](https://github.com/Brimx/MNTG/blob/gallery/screenshots/control-project.webp) in Control with four modes. |
| | [Network and VPN](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-connectivity.webp) | Wi-Fi, Ethernet, saved profiles, and VPN with editing, activation, and confirmed forgetting without exposing secrets; nmtui access with Foot. |
| | Bluetooth | Radio, manual scan, device detail (pair, trust, alias, block, and confirmed forget), and Audio access. |
| | [Audio](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-audio.webp) | Session mixer. Ports and profiles through pwvucontrol. |
| | [Energy](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-energy.webp) | Status, profile query, limit with direct apply and verification read, keep-awake, lock, and suspend when available (suspend is disabled while recording). |
| | [Keyboard and RGB](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-keyboard.webp) | Saved color and brightness. Rainbow only with a compatible provider and access to the control UI. |
| System | [Apps and startup](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-startup.webp) | Pins, launcher, and launch of private helpers. External XDG entries are shown read-only. |
| | [Services](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-services.webp) | Start and stop the five available private helpers: authorization (Polkit), Bluetooth media (MPRIS), gestures, monitor watcher (`monitor_watch.py`), and audio inhibitor (`audio_inhibit.py`), avoiding duplicates with already-active `systemd --user` units. `keyd` and portals remain read-only. |
| | Privacy | Pause new captures without reading history, previews, and capture/lock state. |
| | Diagnostics | Point-in-time read of memory, versions, battery, and portal. No FPS estimates. |
| | [Performance](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-performance.webp) | CPU, RAM, network, temperatures, GPU, battery, root, activity, and processes by memory. Direct `/proc` and `/sys` read; automatic query after 1 s idle while the view is visible, shared pause, interface selector, and charts of the last 60 CPU, RAM, and GPU reads. Gaps indicate pauses or missing data. |
| | [Storage](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-storage.webp) | Disk and partition selector, usage, free and available space. [Mount, unmount, and eject](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-storage-usb.webp) with confirmation and fresh identity check. UDisks events and backup query every 30 s while the panel is visible. |

From quickshell, `python3 -B test_settings_ui.py` traverses the 18 pages and
tests Control, drafts, keyboard, lock, system metrics, private app profiles, and
narrow layouts in Qt offscreen. Captures use simulated data.
`python3 -B test_shell.py` tests IPC with temporary paths. Focus and geometry
validation in Wayland, physical devices, and external tools requires the
graphical lab.
