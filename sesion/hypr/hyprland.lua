-- El supervisor fija la raíz absoluta incluso en recargas.
local root = assert(os.getenv("MNTG_HYPR_DIR"), "Falta MNTG_HYPR_DIR")
package.path = root .. "/?.lua"
package.cpath = ""
for _, name in ipairs({
    "env", "monitors", "general", "input", "misc", "animations",
    "decoration", "group", "rules", "gestures", "keybinds", "execs",
}) do
    require(name)
end
