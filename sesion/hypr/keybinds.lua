local apps = require("variables")
local d = hl.dsp
local mouse = { mouse = true }
local repeating = { repeating = true }
local locked = { locked = true }
local locked_repeating = { locked = true, repeating = true }

local overrides = {}
local bindings = {}
local function bind(key, callback, flags)
    bindings[#bindings + 1] = { key = key, callback = callback, flags = flags }
end

local function customizable(key, callback)
    bind(key, callback)
    bindings[#bindings].customizable = true
end

local config_home = os.getenv("XDG_CONFIG_HOME")
if config_home then
    local path = os.getenv("MNTG_SHORTCUT_PREFS") or config_home .. "/mntg/hypr/shortcuts.tsv"
    local file = path:sub(1, 1) == "/" and io.open(path, "r")
    if file then
        for line in file:lines() do
            local original, replacement = line:match("^([A-Z0-9 +]+)\t([A-Z0-9 +]+)$")
            if original then
                overrides[#overrides + 1] = { original, replacement }
            end
        end
        file:close()
    end
end

local command = require("commands")
local daemon = os.getenv("MNTG_DAEMON")
if daemon == "" then daemon = nil end

local function action(name)
    return d.exec_cmd(command(name))
end

bind("SUPER + T", d.exec_cmd(apps.terminal))
bind("SUPER + SHIFT + Escape", d.exit())
bind("SUPER + SPACE", d.exec_cmd("hyprctl switchxkblayout all next"), locked)
if os.getenv("MNTG_LAB") ~= "1" then
    bind("SUPER + W", d.exec_cmd(apps.browser))
    bind("SUPER + C", d.exec_cmd(apps.editor))
    bind("SUPER + E", d.exec_cmd(apps.fileExplorer))
    bind("CTRL + ALT + V", d.exec_cmd(apps.audioSettings))
end

bind("SUPER + Q", d.window.close())
bind("SUPER + F", d.window.fullscreen({ mode = "fullscreen" }))
bind("SUPER + ALT + F", d.window.fullscreen({ mode = "maximized" }))
bind("SUPER + ALT + Space", d.window.float())
bind("SUPER + SHIFT + P", d.window.pin())
bind("SUPER + Z", d.window.drag(), mouse)
bind("SUPER + X", d.window.resize(), mouse)
bind("SUPER + mouse:272", d.window.drag(), mouse)
bind("SUPER + mouse:273", d.window.resize(), mouse)
bind("ALT + Tab", d.window.cycle_next(), repeating)
bind("ALT + SHIFT + Tab", d.window.cycle_next({ next = false }), repeating)
bind("CTRL + ALT + Tab", d.group.next(), repeating)
bind("CTRL + ALT + SHIFT + Tab", d.group.prev(), repeating)
bind("SUPER + Comma", d.group.toggle())
bind("SUPER + U", d.window.move({ out_of_group = true }))
bind("SUPER + SHIFT + Comma", d.group.lock())

local function resize_window(width, height)
    return function()
        local win = hl.get_active_window()
        if win and win.size then
            hl.dispatch(d.window.resize({
                x = math.floor(win.size.x * width / 100),
                y = math.floor(win.size.y * height / 100),
                relative = true,
            }))
        end
    end
end

for direction, delta in pairs({
    Left = { -10, 0 }, Right = { 10, 0 }, Up = { 0, -10 }, Down = { 0, 10 },
}) do
    bind("SUPER + " .. direction, d.focus({ direction = direction:lower() }))
    bind("SUPER + SHIFT + " .. direction, d.window.move({ direction = direction:lower() }))
    bind("SUPER + ALT + " .. direction, resize_window(delta[1], delta[2]), repeating)
end

bind("CTRL + SUPER + Backslash", d.window.center())
bind("CTRL + SUPER + ALT + Backslash", function()
    local monitor = hl.get_active_monitor()
    if monitor and hl.get_active_window() then
        hl.dispatch(d.window.resize({
            x = math.floor(monitor.width / monitor.scale * 0.55),
            y = math.floor(monitor.height / monitor.scale * 0.7),
            relative = false,
        }))
        hl.dispatch(d.window.center())
    end
end)

bind("SUPER + ALT + Backslash", function()
    local win = hl.get_active_window()
    local monitor = hl.get_active_monitor()
    if not win or not win.size or win.size.x <= 0 or win.size.y <= 0 or not monitor then
        return
    end
    local width, height = monitor.width / monitor.scale, monitor.height / monitor.scale
    local scale = math.min(width * 0.4 / win.size.x, height * 0.25 / win.size.y)
    local x, y = math.floor(win.size.x * scale), math.floor(win.size.y * scale)
    local margin = math.floor(math.min(width, height) * 0.03)
    local target = "address:" .. win.address
    if not win.floating then
        hl.dispatch(d.window.float({ window = target }))
    end
    hl.dispatch(d.window.resize({ x = x, y = y, relative = false, window = target }))
    hl.dispatch(d.window.move({
        x = math.floor(monitor.x + width - x - margin),
        y = math.floor(monitor.y + height - y - margin),
        relative = false,
        window = target,
    }))
    hl.dispatch(d.window.set_prop({ prop = "keep_aspect_ratio", value = "true", window = target }))
    hl.dispatch(d.window.pin({ action = "on", window = target }))
end)

-- La superficie especial se superpone al espacio normal del monitor.
local function normal_workspace()
    local active = hl.get_active_workspace()
    if active and active.id and active.id > 0 then
        return active.id
    end
    local monitor = hl.get_active_monitor()
    local workspace = monitor and monitor.active_workspace
    if workspace and workspace.id and workspace.id > 0 then
        return workspace.id
    end
end

local function workspace_binding(destination, dispatch)
    return function()
        local id = normal_workspace()
        local target = id and destination(id)
        if target and target > 0 then
            hl.dispatch(dispatch(target))
        end
    end
end

local function focus(target)
    return d.focus({ workspace = target })
end

local function move(target)
    return d.window.move({ workspace = target })
end

local function move_silently(target)
    return d.window.move({ workspace = target, follow = false })
end

for i = 1, 10 do
    local key = tostring(i % 10)
    local function in_block(id)
        return math.floor((id - 1) / 10) * 10 + i
    end
    local function other_block(id)
        return (i - 1) * 10 + (id - 1) % 10 + 1
    end
    bind("SUPER + " .. key, workspace_binding(in_block, focus))
    bind("SUPER + ALT + " .. key, workspace_binding(in_block, move))
    bind("SUPER + SHIFT + " .. key, workspace_binding(in_block, move_silently))
    bind("CTRL + SUPER + " .. key, workspace_binding(other_block, focus))
    bind("CTRL + SUPER + ALT + " .. key, workspace_binding(other_block, move))
end

for _, direction in ipairs({
    { arrow = "Left", wheel = "mouse_up", step = -1 },
    { arrow = "Right", wheel = "mouse_down", step = 1 },
}) do
    local step = direction.step
    local adjacent = function(id) return id + step end
    bind("CTRL + SUPER + " .. direction.arrow, workspace_binding(adjacent, focus), repeating)
    bind("SUPER + " .. direction.wheel, workspace_binding(adjacent, focus))
    bind("CTRL + SUPER + " .. direction.wheel, workspace_binding(function(id) return id + step * 10 end, focus))
    bind("CTRL + SUPER + SHIFT + " .. direction.arrow, workspace_binding(adjacent, move), repeating)
    bind("SUPER + ALT + " .. direction.wheel, workspace_binding(adjacent, move))
end

bind("SUPER + ALT + G", function()
    local id = normal_workspace()
    if id then
        hl.dispatch(focus(id == 10 and "previous" or 10))
    end
end)

if os.getenv("MNTG_GAME") then
    bind("SUPER + G", action("gamebar"))
end

bind("SUPER + S", function()
    local active = hl.get_active_special_workspace()
    local target = active and active.name:gsub("^special:", "") or "special"
    hl.dispatch(d.workspace.toggle_special(target))
end)
bind("SUPER + ALT + S", move("special:special"))
bind("CTRL + SUPER + SHIFT + Up", move("special:special"))
bind("CTRL + SUPER + SHIFT + Down", workspace_binding(function(id) return id end, move))

bind("SUPER + M", d.workspace.toggle_special("music"))
bind("SUPER + D", d.workspace.toggle_special("communication"))
bind("SUPER + R", d.workspace.toggle_special("todo"))
bind("CTRL + SHIFT + Escape", function()
    local active = hl.get_active_special_workspace()
    if active and active.name == "special:sysmon" then
        hl.dispatch(d.workspace.toggle_special("sysmon"))
        return
    end

    for _, win in ipairs(hl.get_windows()) do
        if win.workspace and win.workspace.name == "special:sysmon" then
            hl.dispatch(d.workspace.toggle_special("sysmon"))
            return
        end
    end
    hl.dispatch(d.exec_cmd("foot -a btop -T btop /usr/bin/btop", { workspace = "special:sysmon silent" }))
    hl.dispatch(d.workspace.toggle_special("sysmon"))
end)

if os.getenv("MNTG_FREEZE") == "1" then
    customizable("SUPER + SHIFT + S", action("freeze"))
end

local shell = os.getenv("MNTG_SHELL")
if shell and shell ~= "" then
    customizable("SUPER + Tab", action("overview"))
    bind("CTRL + SUPER + R", d.exec_cmd([[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop restartShell]]))
    bind("CTRL + ALT + Delete", d.exec_cmd([[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop session]]))
    customizable("SUPER + P", d.exec_cmd([[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop project]]))
    local drawer = [[/usr/bin/qs ipc -p "$MNTG_SHELL" call drawers toggle ]]
    customizable("SUPER + I", d.exec_cmd([[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop settings]]))
    bind("SUPER + SUPER_L", d.exec_cmd(drawer .. "launcher"), { release = true })
    customizable("SUPER + V", d.exec_cmd(drawer .. "clipboard"))
    customizable("SUPER + Period", d.exec_cmd(drawer .. "emoji"))
end

customizable("F12", action("screenshot"))
customizable("SUPER + SHIFT + ALT + S", action("region"))
customizable("SUPER + ALT + O", action("ocr"))
customizable("SUPER + SHIFT + C", action("picker"))

for name, keys in pairs({
    next = { "CTRL + SUPER + Equal", "XF86AudioNext" },
    previous = { "CTRL + SUPER + Minus", "XF86AudioPrev" },
    ["play-pause"] = { "CTRL + SUPER + Space", "XF86AudioPlay", "XF86AudioPause" },
    stop = { "CTRL + SUPER + BackSpace", "XF86AudioStop" },
}) do
    for _, key in ipairs(keys) do
        bind(key, action(name))
    end
end

for name, keys in pairs({
    mute = { "SUPER + SHIFT + M", "XF86AudioMute" },
    ["mic-mute"] = { "XF86AudioMicMute" },
    ["volume-up"] = { "XF86AudioRaiseVolume" },
    ["volume-down"] = { "XF86AudioLowerVolume" },
    ["brightness-up"] = { "XF86MonBrightnessUp" },
    ["brightness-down"] = { "XF86MonBrightnessDown" },
}) do
    local flags = name == "mute" or name == "mic-mute"
    for _, key in ipairs(keys) do
        bind(key, action(name), flags and locked or locked_repeating)
    end
end

-- Las acciones de sesión siguen disponibles si la interfaz se reinicia.
if os.getenv("MNTG_POWER") then
    local power = daemon and [["$MNTG_DAEMON" energy-call ]]
        or [[/usr/bin/python3 -B -E -s "$MNTG_POWER" ]]
    bind("SUPER + L", d.exec_cmd(power .. "lock"))
    bind("SUPER + SHIFT + L", d.exec_cmd(power .. "lock-suspend"))
end
if os.getenv("MNTG_SHELL") then
    local desktop = [[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop ]]
    customizable("SUPER + A", d.exec_cmd(desktop .. "control"))
    bind("SUPER + N", d.exec_cmd(desktop .. "alerts"))
end
if os.getenv("MNTG_RECORDER") then
    local recorder = daemon and [["$MNTG_DAEMON" record ]]
        or [[/usr/bin/python3 -B -E -s "$MNTG_RECORDER" ]]
    bind("CTRL + ALT + R", d.exec_cmd(recorder .. "toggle"))
    bind("SUPER + ALT + R", d.exec_cmd(recorder .. "toggle-audio"))
    bind("SUPER + SHIFT + ALT + R", d.exec_cmd(recorder .. "toggle-region"))
end

local function binding_id(key)
    local parts = {}
    for part in key:gmatch("[^ +]+") do
        parts[#parts + 1] = part:upper()
    end
    local trigger = table.remove(parts)
    table.sort(parts)
    return trigger and table.concat(parts, "+") .. ":" .. trigger
end

local function valid_override(original, key)
    -- Una tecla de función sola solo puede reemplazar a otra (F12, captura de pantalla).
    local number = tonumber(key:match("^F(%d+)$"))
    if number then return original:match("^F%d+$") ~= nil and number >= 1 and number <= 12 end
    local modifiers, trigger = key:match("^(.*) %+ ([A-Z0-9]+)$")
    if not trigger or not (trigger:match("^[A-Z0-9]$") or trigger == "PERIOD"
        or trigger:match("^F[1-9]$") or trigger:match("^F1[012]$")) then return false end
    local seen, ordered = {}, {}
    for modifier in modifiers:gmatch("[^ +]+") do
        if seen[modifier] or not (modifier == "CTRL" or modifier == "ALT"
            or modifier == "SUPER" or modifier == "SHIFT") then return false end
        seen[modifier] = true
        ordered[#ordered + 1] = modifier
    end
    return table.concat(ordered, " + ") == modifiers and (seen.CTRL or seen.ALT or seen.SUPER)
end

local defaults, editable, active = {}, {}, {}
for _, binding in ipairs(bindings) do
    defaults[binding_id(binding.key)] = true
    if binding.customizable then editable[binding.key:upper()] = binding end
end
for _, override in ipairs(overrides) do
    local binding = editable[override[1]]
    local id = binding_id(override[2])
    if binding and valid_override(override[1], override[2]) and not binding.replacement and not defaults[id] and not active[id] then
        active[id] = true
        binding.replacement = override[2]
    end
end
for _, binding in ipairs(bindings) do
    hl.bind(binding.replacement or binding.key, binding.callback, binding.flags)
end

-- Ajustes lee de aquí qué atajos se pueden cambiar.
local editable_keys = {}
for key in pairs(editable) do editable_keys[#editable_keys + 1] = key end
table.sort(editable_keys)
return editable_keys
