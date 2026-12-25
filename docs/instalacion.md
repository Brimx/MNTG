# Installation, update, and rollback

[Español](instalacion.es.md)

MNTG installs into your user space and does not modify other sessions:

- Versioned code: `~/.local/share/mntg/versions/<version>` and the `current` symlink.
- Command: `~/.local/bin/mntg`.
- Private configuration and state: `~/.config/mntg`, `~/.cache/mntg`,
  `~/.local/share/mntg` (emoji data), `~/.local/state/mntg`.
- Optional SDDM entry: `/usr/share/wayland-sessions/mntg.desktop`.

## Install

From the repository root:

```sh
./install.sh                 # versioned copy + dependency check
./install.sh --sddm          # also installs the MNTG SDDM entry
./install.sh --install-deps  # installs missing base dependencies with pacman
```

If you do not want to install dependencies automatically, check the output of
`./install.sh` or `./bin/mntg doctor` first (it shows missing base and optional
packages). Installation never overwrites existing files in `~/.config/hypr`,
`hyprland.desktop`, or user units.

To use MNTG as your session: log out of the current session, choose **MNTG** in
the SDDM selector, and log in. Other installed sessions remain available in
the selector. SDDM remembers the last selected session
(`RememberLastSession=true`).

## Update and roll back

With a new copy of the repository at `/path/MNTG`:

```sh
mntg update --source /path/MNTG
mntg rollback
mntg rollback --restore-config   # also restores the last ~/.config/mntg backup
```

`update` saves a backup of `~/.config/mntg` under `backups/`, applies an
additive migration that only creates missing paths, and keeps the previous
version installed for rollback. The SDDM entry points to `current`, so it keeps
working after updating or rolling back; if it was installed, it is refreshed.

## Uninstall

```sh
mntg uninstall           # removes code, command, and SDDM entry; keeps your configuration
mntg uninstall --purge   # also removes ~/.config/mntg
```

The installer only removes the SDDM entry if it carries the MNTG installer
mark. It does not touch other Wayland session entries.

## Manual SDDM entry installation

If you prefer not to use `mntg install`, the installer can generate the entry at
`/usr/share/wayland-sessions/mntg.desktop` with an absolute `Exec=` pointing to
the installed supervisor. The template is in `packaging/mntg.desktop.in`. Do not
add `TryExec`: the greeter runs as the `sddm` user and cannot traverse a `0700`
home directory.

## Optional local resources

`local/malorian/` is in `.gitignore` and is not distributed. The included fonts
are in `assets/fonts` with their licenses; without Malorian, the Fastfetch
greeting appears without a logo. The gallery wallpaper is in
`assets/wallpaper/` and is a public-domain work. See
[licenses](licencias.md).
