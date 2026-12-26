# MNTG Session

[Español](README.es.md)

The supervisor in `sesion/` starts Hyprland, prepares MNTG's own
configuration, and keeps session helpers alive. The normal session (`session`)
shares the user's `HOME`, XDG directories, and D-Bus bus; MNTG only writes its
configuration under `$XDG_CONFIG_HOME/mntg`. `lab` is reserved for isolated
automated tests with a temporary `HOME` and private bus.

## Checks

From this directory:

```sh
./supervisor.py check
./supervisor.py check --profiles
python3 -B -m unittest discover -p 'test_*.py'
./supervisor.py admit
```

`check` validates Lua with Hyprland in a temporary root, and the `--profiles`
variant checks load order with `hyprmoncfg doctor`. `admit` only queries
admission; inside an active desktop it must reject it. Tests use the real
daemon in a temporary directory and simulate the compositor, hyprctl, and
wl-paste.

## Graphical session

- The SDDM entry is generated from `packaging/mntg.desktop.in` with
  `session --sddm --energy`; the installer places it with `./install.sh --sddm`.
- `admit(--sddm)` requires an active local Wayland logind session started by
  SDDM (`Service=sddm`), with `sddm-helper` as parent and no inherited
  `WAYLAND_DISPLAY` or `HYPRLAND_INSTANCE_SIGNATURE`. It rejects another active
  graphical session for the same UID and graphics units in use
  (`graphical-session.target`, `hyprland-session.target`,
  `monitor-watch.service`, `trackpad-gestures.service`).
- The supervisor serializes instances with `$XDG_RUNTIME_DIR/mntg.lock`, passes
  the absolute Lua root to `start-hyprland`, and does not stop or disable
  shared units.
- On exit, child processes are cleaned up (Quickshell, energy, clipboard,
  services socket) and the private audio filter is removed if active.
- `--profiles` copies `~/.config/hyprmoncfg` once to
  `~/.config/mntg/hyprmoncfg` and starts a private `hyprmoncfgd`; it is not used
  by default, and Hyprland uses preferred/automatic mode.

## Optional adapters

Hardware-specific adapters live in `sesion/adapters/` and are enabled by
capability:

| Adapter | Purpose | Dependency |
| --- | --- | --- |
| `charge.py` | Battery charge limit | ASUS Vivobook S5406SA + `asusctl` |
| `power_status.py` | Read-only PPD/ASUS/EPP/turbo/LAVD readings | Power Profiles Daemon; `asusctl`/`scxctl` optional |
| `rgb.py` | Color, brightness, and rainbow | `vrgb` or `MNTG_RGB` |
| `gestures.py` | Physical touchpad taps and gestures | ASCP1200 touchpad; `python-libevdev` only for the fallback |

They can be disabled by name with `MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.
The rest of the backend uses common APIs: PipeWire/WirePlumber,
NetworkManager, BlueZ, UPower/sysfs, and Power Profiles Daemon.

## Services and helpers

- `mntg-daemon serve` replaces `recording.py serve`, `gestures.py`,
  `monitor_watch.py`, and `audio_inhibit.py`, and `mntg-daemon energy` replaces
  `energy.py daemon`. The `.py` files remain as clients and as a fallback if the
  binary does not start. `hosts.py` supervises them and starts `pickers.py` on
  demand.
- Volume, mute, and brightness run `wpctl` and `brightnessctl` directly
  (`hypr/commands.lua`); media keys use `mntg-daemon media`.
- To rebuild: `RUSTFLAGS="--remap-path-prefix=$HOME=/build" cargo build --release`
  in `daemon/` (keeps personal paths out of the binary) and copy
  `target/release/mntg-daemon` to `bin/`.
- The normal session reuses the user's D-Bus bus and updates the activation
  environment with MNTG's graphics variables. In `lab`, a private bus is
  created.
- `polkit-gnome` and `mpris-proxy` are started if installed and none is already
  running. `monitor_watch.py` and `audio_inhibit.py` are skipped if equivalent
  units from another session are still active.
- `energy.py` prepares `hypridle.conf` and `hyprlock.conf` in
  `~/.config/mntg/energy`, exposes a local socket, and applies the inactivity
  policy: 180 s lock, 210 s display off, and 300 s suspend. `Super+L` and
  `Super+Shift+L` use the same daemon.
- `recording.py` is enabled by default when the shell starts; it saves MP4
  files in `~/Vídeos/Recordings` (change with `MNTG_RECORD_DIR` or
  `--record-dir`). Shortcuts: `Ctrl+Alt+R` monitor without audio, `Super+Alt+R`
  with output audio, `Super+Shift+Alt+R` region. It publishes REC state in
  `mntg-recording.json`, including the start time (`started`, seconds since the
  epoch), and stops on lock or exit. When it ends, a notice gives the path;
  clicking it opens the MP4.
- Screenshots are copied to the clipboard and saved to `Capturas` inside the XDG
  pictures directory (change with `MNTG_SCREENSHOT_DIR`). OCR saves no image.
  The notice shows the path; clicking it opens the image, and its buttons edit
  it or open the folder. In clipboard history, **Edit** or `Ctrl+E` open the
  selected image in `swappy`.
- `F12` captures the focused monitor. `Super+Shift+S` (when `hyprpicker` is
  present) freezes the screen: a click captures the window and dragging captures
  a region; `Super+Shift+Alt+S` does the same without freezing. Neither `F12`
  nor `Super+Shift+S` shows an intermediate interface before capturing: that is a
  design decision.
- Settings → Captures writes `~/.config/mntg/capture.json`: screenshot and
  recording folders, save or copy only, success notice, and swappy editing.
  `MNTG_SCREENSHOT_DIR`, `MNTG_RECORD_DIR`, and `--record-dir` take precedence;
  the supervisor marks its own default recording folder with
  `MNTG_RECORD_DIR_DEFAULT` so the saved one can replace it.
- Two `wl-paste` watchers feed the private `cliphist` history
  (`$XDG_CACHE_HOME/mntg/cliphist/db`).
- Appearance, windows, shortcuts, texture, weather, and services preferences
  are stored in `~/.config/mntg/*.json` / `*.conf` / `*.tsv`; the generated
  palette lives in `~/.config/mntg/generated/appearance.lua`.

## Input and actions

`Super+T` opens Foot with the MNTG profile (Fish, Starship, and Fastfetch); the
rescue terminal remains available from the desktop menu.
`Super+Ctrl+R` (or `mntg shell restart` from the terminal) restarts the shell
by reloading QML without closing the session. `Ctrl+Alt+Del` opens Control's
Session panel; its actions run on the first click.
`Super+Space` switches the keyboard layout; numbered workspaces use blocks of
ten; `Super+Alt+G` toggles 10; `Super+Shift+P` pins a window; `Super+P`
projects; `Ctrl+Shift+Escape` opens btop. Settings → Shortcuts and gestures can
change `F12`, `Super+Shift+S`, `Super+Shift+Alt+S`, `Super+Alt+O`,
`Super+Shift+C`, and `Super+Tab`, among others, and restore them all; a lone F
key can only replace another F key. `Super+W`, `Super+C`, and `Super+E`
open the user's browser, editor, and file manager. The gesture reader and the
F12/capture/OCR/color-picker keys live in `actions.py` and
`adapters/gestures.py`; the physical keyboard still uses `/etc/keyd/default.conf`.

## History, catalog, and external applications

| Resource | Location |
| --- | --- |
| Database of up to 750 entries | `$XDG_CACHE_HOME/mntg/cliphist/db` |
| Clipboard preferences | `$XDG_CONFIG_HOME/mntg/clipboard.json` |
| Emoji catalog | `$XDG_DATA_HOME/mntg/emoji-categorized.json` |
| Recent emojis | `$XDG_CONFIG_HOME/mntg/emoji/recientes.txt` |
| Firefox/Thunar overlays | `$XDG_CONFIG_HOME/mntg/apps/` and `app-theme.json` |

In the normal session these paths are persistent and private to MNTG; in `lab`
they are created under the temporary root. `app_theme.py` never writes global
GTK/Qt, GSettings, MIME, or shared profiles: it launches Firefox/Thunar with
private XDG and Fontconfig directories only when the user enables that profile.

## Audio, lyrics, and games

`audio.py` and `audio_effects.py` control PipeWire sinks, volume, balance, mono,
and equalizer; the filter is removed on exit. `check_audio_filter.py` starts a
temporary PipeWire instance without devices to validate the nodes.

`lyrics.py` looks for LRC/TXT files in `MNTG_MUSIC_DIR` and `MNTG_LYRICS_DIR`
(Música/Music and its lyrics folder by default). `gamebar.py` maintains
per-game MangoHud profiles, FPS limits, and telemetry; it is launched with
`python3 -B sesion/gamebar.py run GAME_ID -- PROGRAM [ARGS...]`.

## More documentation

- [Architecture and three layers](../docs/arquitectura.md)
- [Optional adapters](../docs/adapters/README.md)
- [Installation and rollback](../docs/instalacion.md)
- [QML shell](../quickshell/README.md) · [Terminal](../Terminal/README.md)
