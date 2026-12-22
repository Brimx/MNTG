-- Paleta privada de arranque. Si MNTG publicó appearance.lua en su
-- configuración privada, se usa esa; de lo contrario se conserva Sala.
local function generated_scheme()
    local path = os.getenv("MNTG_APPEARANCE")
    if not path or path == "" then
        local config = os.getenv("XDG_CONFIG_HOME")
        if config and config ~= "" then
            path = config .. "/mntg/generated/appearance.lua"
        end
    end
    if not path or path == "" then
        return nil
    end
    local file = io.open(path, "r")
    if not file then
        return nil
    end
    file:close()
    local ok, value = pcall(dofile, path)
    if ok and type(value) == "table" and type(value.primary) == "string" then
        return value
    end
    return nil
end

local generated = generated_scheme()
if generated then
    return generated
end

return {
    primary = "abcae9", secondary = "b8c8db", onPrimary = "173248",
    surfaceContainer = "151a20", outline = "8d949c",
    onSurfaceVariant = "c2c7cf", inversePrimary = "406280",
}
