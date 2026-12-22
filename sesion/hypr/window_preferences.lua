-- Datos privados, sin evaluar código de la configuración del usuario.
local prefs = {}
local limits = { rounding = 30, border = 6, shadow = 1, blur = 1,
                 music = 1, communication = 1, todo = 1, sysmon = 1 }
local config = os.getenv("XDG_CONFIG_HOME")
local path = os.getenv("MNTG_WINDOW_PREFS")
if not path or path == "" then path = config and (config .. "/mntg/windows.conf") end
if path and path:sub(1, 1) == "/" then
    local file = io.open(path, "r")
    if file then
        for line in file:lines() do
            local key, raw = line:match("^(%a+)=(%d+)$")
            local value = tonumber(raw)
            if limits[key] and value and value <= limits[key] then prefs[key] = value end
        end
        file:close()
    end
end
return prefs
