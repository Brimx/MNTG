# Instalación, actualización y reversión

[English](instalacion.md)

MNTG se instala en tu espacio de usuario y no modifica otras sesiones:

- Código versionado: `~/.local/share/mntg/versions/<versión>` y enlace `current`.
- Comando: `~/.local/bin/mntg`.
- Configuración y estado propios: `~/.config/mntg`, `~/.cache/mntg`,
  `~/.local/share/mntg` (datos de emojis), `~/.local/state/mntg`.
- Entrada SDDM opcional: `/usr/share/wayland-sessions/mntg.desktop`.

## Instalar

Desde la raíz del repo:

```sh
./install.sh                 # copia versionada + comprueba dependencias
./install.sh --sddm          # además instala la entrada SDDM de MNTG
./install.sh --install-deps  # instala dependencias base ausentes con pacman
```

Si no quieres instalar dependencias automáticamente, revisa primero la salida de
`./install.sh` o `./bin/mntg doctor` (muestra paquetes base y opcionales
ausentes). La instalación nunca sobrescribe archivos existentes de
`~/.config/hypr`, `hyprland.desktop` ni unidades del usuario.

Para usar MNTG como sesión: cierra la sesión actual, elige **MNTG** en el
selector de SDDM e inicia sesión. Las demás sesiones instaladas siguen
disponibles en el selector. SDDM recuerda la última sesión elegida
(`RememberLastSession=true`).

## Actualizar y revertir

Con una copia nueva del repo en `/ruta/MNTG`:

```sh
mntg update --source /ruta/MNTG
mntg rollback
mntg rollback --restore-config   # además restaura el último respaldo de ~/.config/mntg
```

`update` guarda un respaldo de `~/.config/mntg` en `backups/`, aplica una
migración aditiva que solo crea rutas ausentes y deja la versión anterior
instalada para revertir. La entrada SDDM apunta a `current`, así que sigue
funcionando tras actualizar o revertir; si estaba instalada se refresca.

## Desinstalar

```sh
mntg uninstall           # quita código, comando y entrada SDDM; conserva tu configuración
mntg uninstall --purge   # además elimina ~/.config/mntg
```

El instalador solo borra la entrada SDDM si lleva la marca del instalador de
MNTG. No toca las entradas de otras sesiones de Wayland.

## Instalación manual de la entrada SDDM

Si prefieres no usar `mntg install`, el instalador puede generar la entrada en
`/usr/share/wayland-sessions/mntg.desktop` con `Exec=` absoluto al supervisor
instalado. La plantilla está en `packaging/mntg.desktop.in`. No añadas
`TryExec`: el greeter corre como usuario `sddm` y no puede atravesar un home
`0700`.

## Recursos locales opcionales

`local/malorian/` está en `.gitignore` y no se distribuye. Las fuentes
incluidas están en `assets/fonts` con sus licencias; si falta Malorian, el
saludo de Fastfetch sale sin logo. El fondo de la galería está en
`assets/wallpaper/` y es una obra de dominio público. Consulta
[licencias](licencias.es.md).
