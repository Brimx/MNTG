# Adaptadores opcionales

[English](README.md)

MNTG general no depende de hardware ASUS. Cada adaptador detecta su capacidad y
devuelve «no disponible» cuando falta el equipo, el controlador o el permiso.
Se pueden desactivar por nombre con `MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.

| Adaptador | Archivo | Capacidad | Dependencia externa |
| --- | --- | --- | --- |
| Carga ASUS | `sesion/adapters/charge.py` | Límite de carga de batería (20–100 %) | ASUS Vivobook S5406SA + `asusctl` |
| Política de energía | `sesion/adapters/power_status.py` | Lectura sin escrituras de PPD, perfil ASUS, EPP, turbo y LAVD | Power Profiles Daemon; `asusctl`/`scxctl` opcionales |
| RGB | `sesion/adapters/rgb.py` | Color, brillo, arcoíris y restauración | `vrgb` (o ruta en `MNTG_RGB`) |
| Gestos | `sesion/adapters/gestures.py` | Bordes, toques y cuatro dedos sobre touchpad físico | Touchpad ASCP1200 + `python-libevdev` |

Los adaptadores no crean unidades systemd ni cambian configuración global. La
carga de batería y el RGB son estado del equipo y se comparten entre sesiones,
por eso sus paneles muestran confirmación y degradan a solo lectura si faltan
permisos. Las notas locales de validación del Vivobook están en `local/historial/Vivobook-S14.md`.
