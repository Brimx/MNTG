local vars = require("variables")
local prefs = require("window_preferences")

-- Tags an array of window matches. If `field` is given, matches should be an
-- array of strings. Otherwise, it should be an array of tables.
local function tagged_rule(tag, matches, field)
    for _, match in ipairs(matches) do
        if field then
            local table = {}
            table[field] = match
            match = table
        end
        hl.window_rule({ match = match, tag = "+" .. tag })
    end
end

local function create_tag(tag, rules)
    local rule = { match = { tag = tag } }
    for k, v in pairs(rules) do
        rule[k] = v
    end
    hl.window_rule(rule)
end

-- All tags
local opaque_tag = "opaque"
local float_tag = "float"
local float_60_70_tag = "float_60_70"
local float_70_80_tag = "float_70_80"
local float_50_60_tag = "float_50_60"
local game_tag = "game"
local xwl_popup_tag = "xwl_popup"
local system_monitor_tag = "system_monitor"
local music_player_tag = "music_player"
local communication_app_tag = "communication_app"
local todo_app_tag = "todo_app"


----------------------
---- Window rules ----
----------------------

-- Apply default opacity to all windows except fullscreen
hl.window_rule({ match = { fullscreen = false }, opacity = vars.windowOpacity .. " override" })

-- Center all floating windows except xwayland windows (xwayland popups count as windows)
hl.window_rule({ match = { float = true, xwayland = false }, center = true })

-- Picture in picture
hl.window_rule({
    match             = { title = "Picture(-| )in(-| )[Pp]icture" },
    move              = "(monitor_w*0.98-window_w) (monitor_h*0.97-window_h)", -- Initial move so window doesn't jump so much
    pin               = true,
    float             = true,
    keep_aspect_ratio = true,
})

-- Video players - prevent idle/lock/suspend while playing (stremio doesn't send wayland idle-inhibit) (custom)
hl.window_rule({
    match        = { class = "com.stremio.stremio|stremio|celluloid|mpv" },
    idle_inhibit = "always",
})
hl.window_rule({
    match        = { class = "firefox" },
    idle_inhibit = "fullscreen",
})

-- Video calls in browser (Meet/Teams/Zoom put their name in the tab title) (custom)
hl.window_rule({
    match        = { class = "firefox", title = ".*(Meet|Zoom|Microsoft Teams|Teams).*" },
    idle_inhibit = "always",
})

-- Audio activity (custom): audio-inhibit.py tags sounding windows via
-- `hl.dsp.window.tag` so any playback/capture blocks idle (lock/dpms/suspend)
hl.window_rule({ match = { tag = "audio_active" }, idle_inhibit = "always" })

-- Bottles / Wine / Proton (XWayland no manda idle-inhibit solo, ej. Sekiro vive como steam_proton + sekiro.exe) (custom)
hl.window_rule({
    match        = { class = "steam_proton|com.usebottles.bottles|bottles|wine.*|proton.*|.*\\.exe" },
    idle_inhibit = "always",
})
hl.window_rule({
    match        = { initial_class = "steam_proton|.*\\.exe" },
    idle_inhibit = "always",
})


----------------------
---- Tagged rules ----
----------------------

-- Opaque apps (only media viewers/editors and shell surfaces)
tagged_rule(opaque_tag, {
    "org.quickshell",                -- Quickshell
    "feh|imv|swappy",                -- Image viewers
    "krita|gimp|inkscape|darktable", -- Image editors
    "resolve|kdenlive|shotcut",      -- Video editors
    "blender|godot",                 -- 3D editors
}, "class")


-- Floating apps
tagged_rule(float_tag, {
    "guifetch",                           -- System info
    "yad|zenity",                         -- Dialogs
    "wev",                                -- Input detector
    "org.gnome.FileRoller|file-roller",   -- Archive manager
    "blueman-manager",                    -- Bluetooth GUI
    "com.github.GradienceTeam.Gradience", -- GTK themer (deprecated)
    "feh|imv|swappy",                     -- Image viewers
    "org.quickshell",                     -- Quickshell
}, "class")
tagged_rule(float_tag, {
    "File (Operation|Upload)( Progress)?", -- File manager operation progress (upload, move, copy, etc)
    ".* Properties",                       -- File properties
    'Rename ".*"',                         -- File renaming
}, "title")


-- Sized floaters
-- 60% x 70%
tagged_rule(float_60_70_tag, {
    "(Select|Open)( a)? (File|Folder)(s)?", -- File dialogs
    "Save As",                              -- Save dialogs
    "Library",                              -- * I don't remember what this matches...
}, "title")
tagged_rule(float_60_70_tag, {
    { title = "(Save|Export) Image", class = "gimp" }, -- GIMP export/save
})
tagged_rule(float_60_70_tag, {
    { title = "Blender File View", class = "blender" }, -- Blender file dialogs
})
tagged_rule(float_60_70_tag, {
    "org.pulseaudio.pavucontrol|com.saivert.pwvucontrol", -- Audio control
    "yad-icon-browser",                                   -- GTK icon browser
}, "class")
tagged_rule(float_60_70_tag, {
    { title = "nmtui", class = "foot" }, -- custom
})

-- 70% x 80%
tagged_rule(float_70_80_tag, {
    "org.gnome.Settings", -- System settings
}, "class")

-- 50% x 60%
tagged_rule(float_50_60_tag, {
    "nwg-look",              -- GTK theme manager
    "system-config-printer", -- Printer config
}, "class")


-- Games
tagged_rule(game_tag, {
    "steam_app_[0-9]+",  -- Steam games
    "steam_app_default", -- Lutris games
    "gamescope",         -- Gamescope
}, "class")


-- Xwayland popups
tagged_rule(xwl_popup_tag, {
    { xwayland = true, title = "win[0-9]+" },
    { xwayland = true, title = "",         class = "", initial_title = "", initial_class = "" }
})


-- Special workspaces
tagged_rule(system_monitor_tag, { "btop" }, "class")
tagged_rule(music_player_tag, {
    "feishin|Supersonic|Plexamp",                                  -- Self hosted
    "Spotify",                                                     -- Spotify
    "Cider",                                                       -- Apple music
    "com.github.th-ch.youtube-music|com-maxrave-simpmusic-MainKt", -- YouTube music
}, "class")
tagged_rule(music_player_tag, {
    "Spotify|Spotify Free" -- Spotify wayland, it has no class for some reason
}, "initial_title")
tagged_rule(communication_app_tag, {
    "discord|equibop|vesktop", -- Discord clients
    "whatsapp"                 -- Whatsapp
}, "class")
tagged_rule(todo_app_tag, {
    "todoist" -- Todoist
}, "class")


-----------------------
---- Per app rules ----
-----------------------

-- Steam
tagged_rule(float_tag, { { class = "steam", title = "Friends List" } })
tagged_rule(xwl_popup_tag, { { class = "steam", title = "" } })
hl.window_rule({ match = { class = "steam" }, rounding = 10 }) -- custom

-- Ueberzugpp
hl.window_rule({ match = { class = "ueberzugpp_.*" }, float = true, no_initial_focus = true })

-- Autodesk Fusion 360
hl.window_rule({ match = { class = "fusion360.exe", title = "Fusion360|(Marking Menu)" }, no_blur = true })

-- Minecraft launcher consoles
tagged_rule(float_tag, {
    { class = "com-atlauncher-App", title = "ATLauncher Console" },
    { class = "PandoraLauncher",    title = "Minecraft Game Output" },
})


-------------------------
---- Tag definitions ----
-------------------------
-- These have to come after all uses of window tagging. Thank you Hyprland...

create_tag(opaque_tag, { opaque = true })
create_tag(float_tag, { float = true })
create_tag(float_50_60_tag, { float = true, size = "(monitor_w*0.5) (monitor_h*0.6)", center = true })
create_tag(float_60_70_tag, { float = true, size = "(monitor_w*0.6) (monitor_h*0.7)", center = true })
create_tag(float_70_80_tag, { float = true, size = "(monitor_w*0.7) (monitor_h*0.8)", center = true })
create_tag(game_tag, { opaque = true, immediate = true, idle_inhibit = "always", float = true, center = true, keep_aspect_ratio = true, workspace = "10 silent", opacity = "1.0 override" }) -- custom: float/center/ws10/opacity re-agregados
create_tag(xwl_popup_tag, {
    no_dim = true,
    no_shadow = true,
    no_blur = true,
    opaque = true,
    rounding = math.min(10, vars.windowRounding), -- Popups are usually small, so we want to limit the rounding
})
if prefs.sysmon ~= 0 then create_tag(system_monitor_tag, { workspace = "special:sysmon" }) end
if prefs.music ~= 0 then create_tag(music_player_tag, { workspace = "special:music" }) end
if prefs.communication ~= 0 then create_tag(communication_app_tag, { workspace = "special:communication" }) end
if prefs.todo ~= 0 then create_tag(todo_app_tag, { workspace = "special:todo" }) end


-------------------------
---- Workspace rules ----
-------------------------

hl.workspace_rule({ workspace = "w[tv1]s[false]", gaps_out = vars.singleWindowGapsOut })
hl.workspace_rule({ workspace = "f[1]s[false]", gaps_out = vars.singleWindowGapsOut })
-- Contenido multimedia opaco: el blur/mica (opacity 0.95 + override en
-- rules.lua + ignore_opacity) lavaba videos e imágenes. Hyprland solo ve
-- ventanas completas, no regiones de video, así que esto va por clase y,
-- para YouTube/etc. en Firefox, por título (se reevalúa al cambiar de pestaña).

-- Reproductores y visores: siempre opacos, sin blur
hl.window_rule({
    match   = { class = "mpv|celluloid|io.github.celluloid_player.Celluloid|com.stremio.stremio|stremio|org.gnome.Loupe|loupe|feh|imv|swappy" },
    opaque  = true,
    no_blur = true,
})

-- YouTube y plataformas de video dentro de Firefox (por título de pestaña)
hl.window_rule({
    match   = { class = "firefox", title = "[Yy]ou[Tt]ube|Netflix|Twitch|Prime Video|Disney%+|Max|Crunchyroll|Vimeo|Dailymotion" },
    opaque  = true,
    no_blur = true,
})

-- Picture-in-Picture: opaco también (extiende la regla PiP de rules.lua)
hl.window_rule({
    match   = { title = "Picture(-| )in(-| )[Pp]icture" },
    opaque  = true,
    no_blur = true,
})

-- Blur en capas del shell (barra y paneles translúcidos de Quickshell)
hl.layer_rule({
    match = { namespace = "quickshell" },
    blur = true,
    ignore_alpha = 0.4,
})
