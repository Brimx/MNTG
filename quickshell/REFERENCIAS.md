# Bar and Control

[Español](REFERENCIAS.es.md)

Revision 05 sets the hierarchy. Revision 06 keeps that order. The first glance
must be enough to locate status, time, and lock. Control concentrates frequent
settings and returns to the origin when closed.

- [GNOME Quick Settings](https://help.gnome.org/gnome-help/quick-settings.html.th) · flow, guide read · separate radio action and connection status query · capsule geometry discarded. Two connections, active, off, and absent states. Button and detail in Qt Quick, cost A.
- [W3C APG Slider](https://www.w3.org/WAI/ARIA/apg/patterns/slider/) · accessibility, guide read · arrows, Home, End, and visible keyboard value · browser ARIA implementation discarded. Two tracks with percentage and unavailable state. Qt Quick Controls Slider, cost A.
- The preview texture is a test Canvas background drawn once per size. It is not part of the installed desktop.

## Hierarchy and paper review

- [GNOME Quick Settings](https://help.gnome.org/gnome-help/quick-settings.html.th) · flow, guide read · two radios, independent arrow, and list by origin. Direct action is kept and capsules are discarded. Off, scanning, connected, no device, and error. Buttons and virtualized ListView, cost A.
- [W3C APG Button](https://www.w3.org/WAI/ARIA/apg/patterns/button/) · accessibility, guide read · recognizable persistent state with keyboard and action name. Relying on color and HTML markup is discarded. One selection or multiple activations, focus, idle, and pressed. AbstractButton with paper/ink inversion and mark, cost A. Paper grain is drawn once per size on Canvas.

## Layers · revision 06

- Keyboard · [W3C APG](https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/), textual guide. A, portable behavior. Keyboard input, Tab, and Escape from confirmation, device, detail, and panel. The compositor recovers keyboard focus when the layer is unmounted. Dimming the desktop and grabbing the keyboard for brief notices is discarded.
- Input · [Quickshell Region](https://quickshell.org/docs/v0.2.1/types/Quickshell/Region/), textual API and local drawer modules. C, mask for the three bar groups. Gaps remain free. Requires no blobs or a full-screen surface.
- Motion · [Caelestia 2.6](https://github.com/caelestia-dots/shell/releases/tag/v2.6.0), changelog. B, keep Tap hover and paper focus with blue border. Brief entry from above, immediate exit to release the keyboard. No imported lock controls. `Ink.motion` at zero removes travel.
- Scale and testing · zero or one interactive layer, one virtualized list for 0/1/10/5000 notices, bounded height. Test states, interruptions, and navigation in Qt, switch between IPC and bar. Verify mask and real focus return in TTY.

## Overview · revision 04

- A · [GNOME, moving between workspaces](https://help.gnome.org/gnome-help/shell-workspaces-movewindow.html), textual guide. Direct window drag, highlighted destination, and keyboard alternative. Side strip discarded; the grid preserves each number's position.
- A · [W3C APG Grid](https://www.w3.org/WAI/ARIA/apg/patterns/grid/), keyboard pattern. One entry point and spatial arrows. Do not Tab through every thumbnail. Direction 04 asks to activate the real workspace while navigating.
- C · [ScreencopyView](https://quickshell.org/docs/v0.2.1/types/Quickshell.Wayland/ScreencopyView/), textual API. Static capture on open or window change. Continuous video discarded. Geometry and icon if capture is unavailable.
- Scale · 0 windows keeps the active row, 1 respects geometry, 10 workspaces per block, large collections limit captures. Ink for the canvas, paper for the header, and stamp for the active workspace. Test dozens, disappearance, drag, and lock.

## Clipboard and symbols

- A · [W3C Combobox](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/), textual guide. Keep focus in the filter while navigating, Enter copies, and Escape goes back. Autocomplete replacing the query is discarded. In emoji, use spatial navigation.
- B · [GNOME Dialogs](https://developer.gnome.org/hig/patterns/feedback/dialogs.html), textual guide. Explicit cancellation and identified confirmation for each irreversible deletion. Do not accept the destructive action when pressing Enter in search.
- C · Own composition. Paper header, list or grid, side detail, and bottom filter. Blue for selection and stamp for risk. Empty, one entry, ten, and thousands with virtualized views. Verify categories, composite characters, errors, cleanup on close, and rapid panel changes.

## Appearance and wallpapers

- A · [W3C Listbox](https://www.w3.org/WAI/ARIA/apg/patterns/listbox/), keyboard guide. Arrows, Home, and End move through the wallpaper strip. Applying on selection change is discarded. Enter confirms the draft and Escape discards it.
- C · [Qt Quick Image](https://doc.qt.io/qt-6/qml-qtquick-image.html), textual API. Async thumbnails with bounded size, retaining the applied image during loading. Without decoding originals in every cell or video while idle.
- B · Direction 04. Paper in the header, desktop sample, palette editable by role, carousel, and bottom filter. Check empty catalog, one and multiple images, virtualized lists, rapid changes, contrast, and rollback.

## Activity and mixer

- A · [W3C, tabs](https://www.w3.org/WAI/ARIA/apg/patterns/tabs/), keyboard guide. Arrows change focus and Enter or Space opens the section. Requesting each tab's data while traversing is discarded. Transport stays in place.
- B · [W3C, sliders](https://www.w3.org/WAI/ARIA/apg/patterns/slider/), interaction guide. Arrows, home and end, marks, Notch times, and gain values in dB. No writes while dragging the control.
- C · MNTG Direction 04 and 06. Ink, paper, stamp, accent, and real output level. No microphone for the meter. Zero or one player plus several streams, virtualized list. Verify transport without lyrics, pause, close, player changes, and routes.

## Gamebar

- [Xbox Game Bar, keyboard guide](https://support.microsoft.com/en-us/accessibility/windows/use-a-screen-reader-to-record-your-screen-with-xbox-game-bar) · Direct access to capture and recording together, with explicit stop state. Windows combinations discarded to preserve lab shortcuts. Tap buttons with keyboard focus, cost A.
- Surface decision · One compact action band and one limits band. Widget grid discarded. Paper marks the active state, and the measured value is separated from the configured limit.

## Launcher 06

- [GNOME, opening applications](https://help.gnome.org/gnome-help/shell-apps-open.html) · Flow · type immediately and open the result with Enter. Using the overview as a previous step is discarded. Local search over the launch catalog, cost A.
- [W3C APG, combobox](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/) · Keyboard · keep edit focus and change selection with arrows. Floating dropdown discarded. Recents and A–Z lists keep their position while searching. TextField and ListView, cost A.
- Direction 06 · Composition · strip of real icons, folder tiles, titles, and secondary information aligned to the right. Search occupies the paper footer. Avoid repeating names below each pinned item.

## Settings

- [GNOME HIG, sidebars](https://developer.gnome.org/hig/patterns/nav/sidebars.html) · Navigation · index controls above the list and recognizable selection. Reordering by usage is discarded because the 14 ASCII routes keep their group position. ListView with categories, cost A.
- [GNOME HIG, search](https://developer.gnome.org/hig/patterns/nav/search.html) · Search · filter while typing and keyboard access. Globally capturing text is discarded to respect password, filter, and color fields. TextField, Ctrl+F, and local terms, cost A.
- Direction 04 and revision 06 · Composition · paper header, Personal, Hardware, and System index, Panels subpages, same editors and services as pickers and Control.

## Clock, storage, desktop, and interactive settings

- **Weather.** [Open-Meteo](https://open-meteo.com/en/docs) separates observation, hours, and days. Temperature and precipitation are aligned by local hour. From [Apple Weather](https://support.apple.com/es-es/105038), the multi-day horizon is kept, limited to the seven days returned by the adapter. Maps and automatic location are omitted. The curve is redrawn when the series changes.
- **Disks.** [GNOME Disks](https://apps.gnome.org/DiskUtility/) guides the drive and volume hierarchy. One selector replaces a second sidebar. The [GNOME dialog guide](https://developer.gnome.org/hig/patterns/feedback/dialogs.html) guides confirmations with an explicit verb and focus on Cancel.
- **Desktop.** [GNOME HIG](https://developer.gnome.org/hig/patterns/controls/menus.html) guides action grouping and [W3C APG](https://www.w3.org/WAI/ARIA/apg/patterns/menubar/) guides navigation and closing. Rule editing occupies the same panel to avoid floating submenus near the edge.
- **Input and texture.** The [GNOME keyboard guide](https://developer.gnome.org/hig/guidelines/keyboard.html) guides capture and [Carbon](https://www.carbondesignsystem.com/building-blocks/core/components/slider/guidelines) guides the visible brightness value. Entering the combination is allowed if the compositor intercepts it. Texture uses three intensities instead of giving the level artificial precision.
- **Services.** [Switches](https://developer.gnome.org/hig/patterns/controls/switches.html) are reserved for the startup preference. Immediate state changes use buttons and [visible feedback next to the action](https://www.nngroup.com/articles/visibility-system-status/).
