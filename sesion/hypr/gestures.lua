local vars = require("variables")

hl.config({
    gestures = {
        workspace_swipe_distance                 = 700,
        workspace_swipe_cancel_ratio             = 0.15,
        workspace_swipe_min_speed_to_force       = 5,
        workspace_swipe_direction_lock           = true,
        workspace_swipe_direction_lock_threshold = 10,
        workspace_swipe_create_new               = true,
    },
})

hl.gesture({ fingers = vars.workspaceSwipeFingers, direction = "horizontal", action = "workspace" })
hl.gesture({ fingers = vars.gestureFingers, direction = "up", action = "special", workspace_name = "special" })
hl.gesture({
    fingers   = vars.gestureFingers,
    direction = "down",
    action    = function()
        local active = hl.get_active_special_workspace()
        local target = active and active.name:gsub("^special:", "") or "special"
        hl.dispatch(hl.dsp.workspace.toggle_special(target))
    end,
})
-- Teclado y touchpad comparten la selección del reproductor.

local command = require("commands")

local function media_action(name)
    return function()
        hl.dispatch(hl.dsp.exec_cmd(command(name)))
    end
end

hl.gesture({ fingers = vars.gestureFingersMore, direction = "down", action = media_action("mute") })
hl.gesture({ fingers = vars.gestureFingers, direction = "left", action = media_action("previous") })
hl.gesture({ fingers = vars.gestureFingers, direction = "right", action = media_action("next") })
