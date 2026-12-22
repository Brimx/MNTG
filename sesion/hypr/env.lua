-- Entorno para clientes lanzados desde Hyprland. Se excluyen variables de
-- tema global (QT_QPA_PLATFORMTHEME, escalas automáticas y GSettings): esas
-- pertenecen a las aplicaciones del usuario y no se imponen globalmente.
hl.env("GDK_BACKEND", "wayland,x11")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("SDL_VIDEODRIVER", "wayland,x11,windows")
hl.env("CLUTTER_BACKEND", "wayland")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-- Rendimiento de juegos en Intel/AMD
hl.env("DXVK_ASYNC", "1")
hl.env("ANV_ALLOW_GPL", "true")

-- Compatibilidad Java/AWT en Wayland
hl.env("_JAVA_AWT_WM_NONREPARENTING", "1")
