local scheme = require("scheme")
local prefs = require("window_preferences")
local terminal = os.getenv("MNTG_TERMINAL")

return {
    ------------------
    ---- HYPRLAND ----
    ------------------

    -- Apps
    terminal                   = terminal and terminal ~= "" and terminal or "foot /bin/bash --noprofile --norc",
    browser                    = "firefox",
    editor                     = "/usr/bin/zeditor",
    fileExplorer               = "thunar",
    audioSettings              = "pwvucontrol",

    -- Touchpad
    touchpadDisableTyping      = true,
    touchpadScrollFactor       = 0.5,
    gestureFingers             = 3,
    workspaceSwipeFingers      = 4,
    gestureFingersMore         = 4,

    -- Blur
    blurEnabled                = prefs.blur ~= 0,
    blurSpecialWs              = false,
    blurPopups                 = true,
    blurInputMethods           = true,
    blurSize                   = 10,
    blurPasses                 = 3,
    blurXray                   = false,

    -- Shadow
    shadowEnabled              = prefs.shadow ~= 0,
    shadowRange                = 15,
    shadowRenderPower          = 4,
    shadowColour               = "rgba(00000059)",

    -- Gaps
    workspaceGaps              = 20,
    windowGapsIn               = 4,
    windowGapsOut              = 8,
    singleWindowGapsOut        = 15,

    -- Window styling
    windowOpacity              = 1.0,
    windowRounding             = prefs.rounding or 0,
    windowRoundingPower        = 2, -- restaurado 2026-10-30 (copia vieja lo había perdido; decoration.lua lo usa)
    windowBorderSize           = prefs.border or 1,
    activeWindowBorderColour   = "rgba(" .. scheme.primary .. "e6)",
    inactiveWindowBorderColour = "rgba(" .. scheme.onSurfaceVariant .. "11)",

}
