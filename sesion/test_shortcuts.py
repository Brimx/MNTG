"""Prueba los callbacks de entrada con una API simulada, sin compositor ni actions."""
import os
from pathlib import Path
import subprocess
import unittest


LUA = r"""
local binds, gestures, dispatched = {}, {}, {}
local workspace = { id = 1 }
local monitor = { active_workspace = workspace }
local special = nil

local function dispatcher(name)
    return setmetatable({}, {
        __index = function(_, key) return dispatcher(name .. "." .. key) end,
        __call = function(_, args) return { name = name, args = args } end,
    })
end

hl = {
    dsp = dispatcher("dsp"),
    bind = function(key, action, flags)
        key = key:lower()
        assert(not binds[key], "Atajo duplicado: " .. key)
        binds[key] = { action = action, flags = flags or {} }
    end,
    gesture = function(gesture)
        local key = gesture.fingers .. ":" .. gesture.direction
        assert(not gestures[key], "Gesto duplicado: " .. key)
        gestures[key] = gesture
    end,
    config = function() end,
    dispatch = function(action) table.insert(dispatched, action) end,
    get_active_workspace = function() return workspace end,
    get_active_monitor = function() return monitor end,
    get_active_special_workspace = function() return special end,
}

package.path = "hypr/?.lua"
require("keybinds")
require("gestures")

local function press(key)
    dispatched = {}
    local bind = assert(binds[key:lower()], key)
    if type(bind.action) == "function" then
        bind.action()
    else
        hl.dispatch(bind.action)
    end
    return dispatched[1], bind.flags
end

local function check(start, key, target, name, follow)
    workspace = { id = start }
    local call = press(key)
    if target == nil then
        assert(call == nil, key)
        return
    end
    assert(call and call.name == name, key)
    assert(call.args.workspace == target, key .. ": " .. tostring(call.args.workspace))
    assert(call.args.follow == follow, key)
end

check(1, "CTRL + SUPER + 2", 11, "dsp.focus")
check(9, "CTRL + SUPER + 2", 19, "dsp.focus")
check(10, "CTRL + SUPER + 2", 20, "dsp.focus")
check(20, "CTRL + SUPER + 1", 10, "dsp.focus")
check(100, "CTRL + SUPER + ALT + 1", 10, "dsp.window.move")
check(19, "SUPER + 0", 20, "dsp.focus")
check(19, "SUPER + SHIFT + 1", 11, "dsp.window.move", false)
check(1, "CTRL + SUPER + Left", nil)
check(10, "CTRL + SUPER + mouse_up", nil)
check(1, "CTRL + SUPER + mouse_down", 11, "dsp.focus")
check(11, "CTRL + SUPER + mouse_up", 1, "dsp.focus")
check(5, "SUPER + ALT + mouse_down", 6, "dsp.window.move")
check(3, "SUPER + ALT + G", 10, "dsp.focus")
check(10, "SUPER + ALT + G", "previous", "dsp.focus")
check(12, "CTRL + SUPER + SHIFT + Up", "special:special", "dsp.window.move")
monitor.active_workspace = { id = 24 }
check(-99, "SUPER + 1", 21, "dsp.focus")
check(-99, "CTRL + SUPER + SHIFT + Down", 24, "dsp.window.move")

assert(press("SUPER + SHIFT + Escape").name == "dsp.exit")
assert(press("CTRL + ALT + Tab").name == "dsp.group.next")
assert(press("CTRL + ALT + SHIFT + Tab").name == "dsp.group.prev")
assert(press("SUPER + SHIFT + Comma").name == "dsp.group.lock")
assert(press("SUPER + SHIFT + P").name == "dsp.window.pin")
assert(not binds["super + l"])
assert(not binds["super + page_up"] and not binds["super + alt + page_down"])
local prefix = [[/usr/bin/python3 -I "$MNTG_ACTIONS" ]]
if os.getenv("MNTG_GAME") then
    assert(press("SUPER + G").args == prefix .. "gamebar")
else
    assert(not binds["super + g"])
end
local shot, shot_flags = press("F12")
assert(shot.args == prefix .. "screenshot" and not shot_flags.locked)
local volume, volume_flags = press("XF86AudioRaiseVolume")
local has_daemon = (os.getenv("MNTG_DAEMON") or "") ~= ""
assert(volume.args == (has_daemon and [["$MNTG_DAEMON" volume volume-up]]
    or "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"))
assert(volume_flags.locked and volume_flags.repeating)
local player, player_flags = press("XF86AudioPlay")
local daemon = os.getenv("MNTG_DAEMON")
if daemon == "" then daemon = nil end
local media = daemon and [["$MNTG_DAEMON" media ]] or prefix
assert(player.args == media .. "play-pause" and not player_flags.locked)

assert(gestures["4:horizontal"].action == "workspace")
assert(gestures["3:up"].action == "special")
assert(gestures["3:up"].workspace_name == "special")
special = { name = "special:music" }
dispatched = {}
gestures["3:down"].action()
assert(#dispatched == 1 and dispatched[1].args == "music")
for key, expected in pairs({ ["4:down"] = has_daemon and [["$MNTG_DAEMON" volume mute]] or "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle",
                             ["3:left"] = media .. "previous", ["3:right"] = media .. "next" }) do
    dispatched = {}
    gestures[key].action()
    assert(#dispatched == 1 and dispatched[1].args == expected)
end

local lab = os.getenv("MNTG_LAB") == "1"
for _, key in ipairs({ "super + w", "super + c", "super + e", "ctrl + alt + v" }) do
    assert((binds[key] == nil) == lab, key)
end
local shell = os.getenv("MNTG_SHELL")
if shell and shell ~= "" then
    local drawer = [[/usr/bin/qs ipc -p "$MNTG_SHELL" call drawers toggle ]]
    assert(press("SUPER + I").args == [[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop settings]])
    assert(press("CTRL + SUPER + R").args == [[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop restartShell]])
    assert(press("CTRL + ALT + Delete").args == [[/usr/bin/qs ipc -p "$MNTG_SHELL" call desktop session]])
    local launch, flags = press("SUPER + SUPER_L")
    assert(press("SUPER + P").args:find("call desktop project", 1, true))
    assert(launch.args == drawer .. "launcher" and flags.release and not flags.locked)
    assert(press("SUPER + V").args == drawer .. "clipboard")
    assert(press("SUPER + Period").args == drawer .. "emoji")
    assert(press("SUPER + SPACE").args == "hyprctl switchxkblayout all next")
    local overview, overview_flags = press("SUPER + Tab")
    assert(overview.name == "dsp.exec_cmd" and overview.args == prefix .. "overview")
    assert(not overview_flags.locked and not overview_flags.repeating)
else
    assert(not binds["super + super_l"] and not binds["super + i"])
    assert(not binds["super + tab"] and not binds["super + v"] and not binds["super + period"])
    assert(not binds["ctrl + super + r"] and not binds["ctrl + alt + delete"])
end
if os.getenv("MNTG_FREEZE") == "1" then
    assert(press("SUPER + SHIFT + S").args == prefix .. "freeze")
else
    assert(not binds["super + shift + s"])
end
"""


class AtajosTest(unittest.TestCase):
    def test_native_daemon_clients(self):
        self.run_lua(MNTG_LAB="0", MNTG_SHELL="/tmp/mntg/quickshell", MNTG_DAEMON="/tmp/mntg-daemon")

    def test_settings_labels_direct_and_native_commands(self):
        import settings_info
        for daemon in ({}, {"MNTG_DAEMON": "/tmp/mntg-daemon"}):
            entries = settings_info._input_config(
                {"MNTG_LAB": "1", "MNTG_SHELL": "/tmp/mntg/quickshell", **daemon}, "keybinds")
            labels = {(kind, key): settings_info._binding_label(key, action)
                      for kind, key, action in entries if kind == "bind"}
            for key, label in (("XF86AudioRaiseVolume", "Subir volumen"), ("XF86AudioMute", "Silenciar audio"),
                               ("XF86AudioMicMute", "Silenciar micrófono"), ("XF86MonBrightnessDown", "Bajar brillo"),
                               ("XF86AudioPlay", "Reproducir o pausar"), ("SUPER + SHIFT + M", "Silenciar audio")):
                self.assertEqual(labels["bind", key], label, (daemon, key))
            gestures = {key: action for kind, key, action in entries if kind == "gesture"}
            self.assertEqual((gestures["4:down"], gestures["3:left"]), ("mute", "previous"))

    def test_direct_commands_match_actions(self):
        import actions
        script = 'package.path="hypr/?.lua"; local c=require("commands"); print(c(arg[1]))'
        for name, argv in actions.COMMANDS.items():
            if name == "picker":
                continue
            output = subprocess.check_output(["/usr/bin/lua", "-e", "arg={os.getenv('NAME')}", "-e", script],
                                             text=True, cwd=Path(__file__).resolve().parent,
                                             env={"NAME": name}, timeout=5)
            self.assertEqual(output.strip().split(), argv)

    def test_volume_goes_through_the_daemon_when_present(self):
        script = 'package.path="hypr/?.lua"; local c=require("commands"); print(c("volume-up")); print(c("mic-mute"))'
        output = subprocess.check_output(["/usr/bin/lua", "-e", script], text=True, timeout=5,
                                         cwd=Path(__file__).resolve().parent, env={"MNTG_DAEMON": "/x"})
        self.assertEqual(output.splitlines()[0], '"$MNTG_DAEMON" volume volume-up')
        self.assertTrue(output.splitlines()[1].startswith("wpctl "))

    def test_lab(self):
        self.run_lua(MNTG_LAB="1", MNTG_SHELL="/tmp/mntg/quickshell")

    def test_without_shell(self):
        self.run_lua(MNTG_LAB="1")
        self.run_lua(MNTG_LAB="1", MNTG_SHELL="")

    def test_daily(self):
        self.run_lua(MNTG_LAB="0", MNTG_SHELL="/tmp/mntg/quickshell", MNTG_FREEZE="1",
                     MNTG_GAME="enabled")

    def test_daily_keeps_mntg_shell_even_when_current_exists(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            current = Path(tmp) / "mntg/current/quickshell"
            current.mkdir(parents=True)
            (current / "shell.qml").write_text("")
            self.run_lua(MNTG_LAB="0", MNTG_SHELL="/tmp/mntg/versions/0.2.0/quickshell", XDG_DATA_HOME=tmp)

    def test_every_editable_shortcut_applies_its_override(self):
        import tempfile
        import settings_info
        editable = ["F12", "SUPER + A", "SUPER + ALT + O", "SUPER + I", "SUPER + P", "SUPER + PERIOD",
                    "SUPER + SHIFT + ALT + S", "SUPER + SHIFT + C", "SUPER + SHIFT + S", "SUPER + TAB",
                    "SUPER + V"]
        # Ajustes lee la lista de keybinds.lua: no mantiene otra que pueda quedarse atrás.
        _, _, declared = settings_info._shortcut_config(
            {"MNTG_LAB": "1", "MNTG_SHELL": "/tmp/mntg/quickshell", "MNTG_FREEZE": "1"})
        self.assertEqual(declared, set(editable))
        with tempfile.TemporaryDirectory() as tmp:
            prefs = Path(tmp) / "shortcuts.tsv"
            keys = {original: f"CTRL + ALT + F{index}" for index, original in enumerate(editable, 1)}
            prefs.write_text("".join(f"{original}\t{key}\n" for original, key in keys.items()))
            script = """
local bound = {}
hl = {bind = function(key) bound[key:upper()] = true end}
local function node() return setmetatable({}, {__index = node, __call = node}) end
hl.dsp = node()
package.path = "hypr/?.lua"
require("keybinds")
for key in (os.getenv("EXPECTED")):gmatch("[^;]+") do assert(bound[key], "Sin aplicar: " .. key) end
"""
            result = subprocess.run(
                ["/usr/bin/lua", "-"], input=script, text=True, capture_output=True, timeout=5,
                cwd=Path(__file__).resolve().parent,
                env={"XDG_CONFIG_HOME": tmp, "MNTG_SHORTCUT_PREFS": str(prefs), "MNTG_LAB": "1",
                     "MNTG_SHELL": "/tmp/mntg/quickshell", "MNTG_FREEZE": "1",
                     "EXPECTED": ";".join(keys.values())})
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_bare_function_key_only_replaces_another_one(self):
        import tempfile
        script = """
local bound = {}
hl = {bind = function(key) bound[key:upper()] = true end}
local function node() return setmetatable({}, {__index = node, __call = node}) end
hl.dsp = node()
package.path = "hypr/?.lua"
require("keybinds")
assert(bound["F9"] and not bound["F12"], "F12 no se movió a F9")
assert(bound["SUPER + ALT + O"] and not bound["F8"], "F8 sola reemplazó a una combinación")
"""
        with tempfile.TemporaryDirectory() as tmp:
            prefs = Path(tmp) / "shortcuts.tsv"
            prefs.write_text("F12\tF9\nSUPER + ALT + O\tF8\n")
            result = subprocess.run(
                ["/usr/bin/lua", "-"], input=script, text=True, capture_output=True, timeout=5,
                cwd=Path(__file__).resolve().parent,
                env={"XDG_CONFIG_HOME": tmp, "MNTG_SHORTCUT_PREFS": str(prefs), "MNTG_LAB": "1"})
            self.assertEqual(result.returncode, 0, result.stderr)

    def run_lua(self, **variables):
        env = {**os.environ, "MNTG_FREEZE": "", "MNTG_GAME": "", "MNTG_DAEMON": "",
               "XDG_DATA_HOME": "/nonexistent-mntg-test"}
        for key in ("MNTG_SHELL", "MNTG_POWER", "MNTG_ENERGY"):
            env.pop(key, None)
        env.update(variables)
        result = subprocess.run(
            ["/usr/bin/lua", "-"], input=LUA, text=True, capture_output=True,
            env=env, cwd=Path(__file__).resolve().parent, timeout=5,
        )
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
