from contextlib import redirect_stderr
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import gamebar


class GamebarTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.env = {"HOME": str(self.root), "XDG_CONFIG_HOME": str(self.root / "config"),
                    "XDG_RUNTIME_DIR": str(self.root / "run")}
        (self.root / "run").mkdir()
        self.calls = []

    def runner(self, argv):
        self.calls.append(argv)
        if "getoption" in argv:
            option = argv[2]
            values = {"animations:enabled": 1, "decoration:blur:enabled": 1,
                      "decoration:shadow:enabled": 0}
            return SimpleNamespace(stdout=json.dumps({"int": values[option]}))
        return SimpleNamespace(stdout="")

    def test_defaults_config_and_profile_validation(self):
        config = gamebar.load_config(self.env)
        self.assertFalse(config["enabled"])
        self.assertEqual(config["fps_limit"], 0)
        config["fps_limit"] = 60
        config["show_fps"] = True
        saved = gamebar.save_config(config, self.env)
        self.assertEqual(saved["fps_limit"], 60)
        path = gamebar.config_path(self.env)
        self.assertTrue(path.is_relative_to(self.root / "config/mntg/gamebar"))
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        gamebar.set_profile("steam_app_123", {"fps_limit": 120, "mangohud": False}, self.env)
        config = gamebar.load_config(self.env)
        self.assertEqual(config["profiles"]["steam_app_123"],
                         {"fps_limit": 120, "mangohud": False})
        profile = gamebar.game_profile(config, "steam_app_123")
        self.assertEqual(profile["fps_limit"], 120)
        self.assertFalse(profile["mangohud"])
        for invalid in (19, 241, -1, True, "60"):
            with self.assertRaises(ValueError):
                gamebar.save_config({**config, "fps_limit": invalid}, self.env)
        with self.assertRaises(ValueError):
            gamebar.set_profile("../malo", {"fps_limit": 60}, self.env)
        with self.assertRaises(ValueError):
            gamebar.set_profile("ok", {"foo": True}, self.env)

    def test_mangohud_config_and_env_are_private(self):
        config = gamebar.load_config(self.env)
        config["fps_limit"] = 60
        config["enabled"] = True
        path = gamebar.write_mangohud_config(config, self.env)
        text = path.read_text()
        self.assertIn("fps\n", text)
        self.assertIn("fps_limit=60", text)
        self.assertIn("fps_limit_method=early", text)
        self.assertIn("position=top-left", text)
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        env_vars = gamebar.mangohud_env(config, self.env)
        self.assertEqual(env_vars, {"MANGOHUD_CONFIGFILE": str(path)})
        config["enabled"] = False
        self.assertEqual(gamebar.mangohud_env(config, self.env), {})
        config["enabled"] = True
        config["show_fps"] = False
        self.assertIn("no_display", gamebar.mangohud_config(config))
        config["fps_limit"] = 0
        self.assertNotIn("fps_limit=", gamebar.mangohud_config(config))

    def test_run_game_applies_distinct_private_profiles(self):
        config = gamebar.load_config(self.env)
        config["fps_limit"] = 60
        gamebar.save_config(config, self.env)
        shared_path = gamebar.write_mangohud_config(config, self.env)
        shared_config = shared_path.read_text()
        gamebar.set_profile("steam_app_123", {"fps_limit": 120, "show_fps": False}, self.env)
        self.env["MANGOHUD_CONFIG"] = "fps_limit=30"
        original_env = dict(self.env)
        command = ["/usr/bin/juego", "--mapa", "mapa con espacios", "--", "$literal"]

        with (patch.dict(os.environ, self.env, clear=True),
              patch.object(gamebar, "mangohud_available", return_value=True),
              patch.object(os, "execvpe") as execute):
            self.assertEqual(gamebar.main(["run", "steam_app_123", "--", *command]), 0)
            gamebar.run_game("otro", command)
            self.assertEqual(os.environ, original_env)

        private_paths = []
        for call in execute.call_args_list:
            executable, argv, child_env = call.args
            self.assertEqual(executable, gamebar.MANGOHUD)
            self.assertEqual(argv, [gamebar.MANGOHUD, *command])
            self.assertEqual(child_env["HOME"], self.env["HOME"])
            self.assertNotIn("MANGOHUD_CONFIG", child_env)
            path = Path(child_env["MANGOHUD_CONFIGFILE"])
            self.assertEqual(path.parent, shared_path.parent / "profiles")
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            private_paths.append(path)

        game_path, other_path = private_paths
        self.assertNotEqual(game_path, other_path)
        self.assertIn("fps_limit=120\n", game_path.read_text())
        self.assertIn("no_display\n", game_path.read_text())
        self.assertIn("fps_limit=60\n", other_path.read_text())
        self.assertEqual(shared_path.read_text(), shared_config)
        self.assertFalse(gamebar.load_config(self.env)["enabled"])

    def test_run_game_without_mangohud_executes_directly(self):
        gamebar.set_profile("juego", {"mangohud": False}, self.env)
        command = ["juego", "--mapa", "mapa con espacios"]
        with (patch.object(os, "execvpe") as execute,
              patch.object(gamebar, "mangohud_available") as available):
            gamebar.run_game("juego", command, dict(self.env, MANGOHUD="1"))
        execute.assert_called_once_with(command[0], command, self.env)
        available.assert_not_called()
        self.assertFalse((gamebar.mangohud_path(self.env).parent / "profiles").exists())

    def test_run_game_rejects_invalid_requests(self):
        with (patch.object(os, "execvpe") as execute,
              patch.object(gamebar, "mangohud_available", return_value=False)):
            with self.assertRaisesRegex(ValueError, "ID de juego inválido"):
                gamebar.run_game("../juego", ["juego"], self.env)
            with self.assertRaisesRegex(ValueError, "ID de juego inválido"):
                gamebar.run_game("juego\n", ["juego"], self.env)
            with self.assertRaisesRegex(ValueError, "MangoHud no está disponible"):
                gamebar.run_game("juego", ["juego"], self.env)
            with redirect_stderr(io.StringIO()) as stderr, self.assertRaises(SystemExit) as error:
                gamebar.main(["run", "juego", "programa"])
            self.assertEqual(error.exception.code, 2)
            self.assertIn("GAME_ID -- PROGRAMA", stderr.getvalue())
        execute.assert_not_called()

    def test_mode_belongs_to_one_compositor(self):
        self.env["HYPRLAND_INSTANCE_SIGNATURE"] = "first"
        gamebar.set_limit(90, self.env)
        gamebar.set_game_mode(True, self.env, runner=self.runner)
        self.calls.clear()
        self.env["HYPRLAND_INSTANCE_SIGNATURE"] = "next"
        state = gamebar.set_game_mode(False, self.env, runner=self.runner)
        self.assertFalse(state["game_mode"])
        self.assertEqual(state["previous_hypr"], {})
        self.assertEqual(state["fps_limit"], 90)
        self.assertFalse(self.calls)

    def test_unreadable_effects_abort_and_save_failure_rolls_back(self):
        with self.assertRaises(ValueError):
            gamebar.set_game_mode(True, self.env, runner=lambda cmd: "{}")
        with patch.object(gamebar, "save_config", side_effect=OSError), self.assertRaises(OSError):
            gamebar.set_game_mode(True, self.env, runner=self.runner)
        self.assertIn("blur = { enabled = true }", self.calls[-1][2])
        self.assertIn("shadow = { enabled = false }", self.calls[-1][2])

    def test_game_mode_saves_restores_and_toggles(self):
        config = gamebar.set_game_mode(True, self.env, runner=self.runner)
        self.assertTrue(config["game_mode"])
        self.assertEqual(config["previous_hypr"],
                         {"animations:enabled": True, "decoration:blur:enabled": True,
                          "decoration:shadow:enabled": False})
        eval_call = self.calls[-1]
        self.assertEqual(eval_call[0:2], ["/usr/bin/hyprctl", "eval"])
        self.assertIn("animations = { enabled = false }", eval_call[2])
        self.assertIn("blur = { enabled = false }", eval_call[2])
        self.assertIn("shadow = { enabled = false }", eval_call[2])
        # Desactivar restaura cada valor observado, no todo a true.
        self.calls.clear()
        restored = gamebar.set_game_mode(False, self.env, runner=self.runner)
        self.assertFalse(restored["game_mode"])
        eval_call = self.calls[-1]
        self.assertIn("animations = { enabled = true }", eval_call[2])
        self.assertIn("blur = { enabled = true }", eval_call[2])
        self.assertIn("shadow = { enabled = false }", eval_call[2])
        # Toggle enciende game mode y escribe MangoHud.
        self.calls.clear()
        toggled = gamebar.toggle_gamebar(self.env, runner=self.runner)
        self.assertTrue(toggled["enabled"])
        self.assertTrue(toggled["game_mode"])
        self.assertTrue(gamebar.mangohud_path(self.env).is_file())
        self.assertEqual(len(self.calls), 4)

    def test_status_includes_recording_and_available_flags(self):
        (self.root / "run/mntg-recording.json").write_text(json.dumps({"active": True}))
        result = gamebar.status(self.env)
        self.assertTrue(result["config"]["version"] == 1)
        self.assertTrue(result["recording"]["active"])
        self.assertIn("mangohud_available", result)
        self.assertTrue(result["config_path"].startswith(str(self.root)))

    def test_recording_wrapper_and_capture_validation(self):
        script = self.root / "recording.py"
        script.write_text("# simulated")
        env = dict(self.env, MNTG_RECORDER=str(script))
        calls = []
        gamebar.toggle_recording(env, runner=lambda argv: calls.append(argv))
        self.assertEqual(calls[-1], ["/usr/bin/python3", "-B", "-E", "-s", str(script), "toggle"])
        missing = dict(env, MNTG_RECORDER=str(self.root / "no-existe.py"))
        with self.assertRaises(ValueError):
            gamebar.toggle_recording(missing, runner=lambda _argv: None)
        with self.assertRaises(ValueError):
            gamebar.capture("invalida")

    def test_fps_telemetry_reads_mangohud_csv_and_runtime_json(self):
        # Sin archivos -> no disponible, sin estimaciones falsas
        empty = gamebar.read_fps_telemetry(self.env, now=1000.0)
        self.assertFalse(empty["available"])
        self.assertIsNone(empty["fps"])
        self.assertFalse(empty["stale"])

        # CSV real de MangoHud en $XDG_RUNTIME_DIR/mntg/mangohud
        log_dir = gamebar.telemetry_log_dir(self.env)
        log_dir.mkdir(parents=True, exist_ok=True)
        csv_file = log_dir / "game_2026-12-21.csv"
        csv_file.write_text(
            "os,cpu,gpu,ram,kernel,driver,cpuscheduler\n"
            "Arch,CPU,GPU,16GB,6.12,mesa,none\n"
            "fps,frametime,cpu_load,gpu_load\n"
            "92.0,10.87,30,85\n"
            "118.5,8.44,32,88\n"
            "120.0,8.33,31,87\n",
            encoding="utf-8",
        )
        os.utime(csv_file, (999.0, 999.0))
        fresh = gamebar.read_fps_telemetry(self.env, now=1000.0)
        self.assertTrue(fresh["available"])
        self.assertEqual(fresh["source"], "mangohud-csv")
        self.assertEqual(fresh["fps"], 120.0)
        self.assertEqual(fresh["frametime_ms"], 8.33)
        self.assertEqual(fresh["low_1pct_fps"], 92.0)
        self.assertEqual(fresh["samples"], [92.0, 118.5, 120.0])

        # Archivo antiguo -> stale=True, available=False (nunca congela FPS viejos)
        stale = gamebar.read_fps_telemetry(self.env, now=1020.0)
        self.assertFalse(stale["available"])
        self.assertTrue(stale["stale"])

        # Fallback a runtime JSON fresco
        json_file = gamebar.telemetry_json_path(self.env)
        json_file.write_text(json.dumps({"fps": 88.2, "frametime_ms": 11.3, "samples": [80.0, 88.2]}))
        os.utime(json_file, (1019.0, 1019.0))
        via_json = gamebar.read_fps_telemetry(self.env, now=1020.0)
        self.assertTrue(via_json["available"])
        self.assertEqual(via_json["source"], "runtime-json")
        self.assertEqual(via_json["fps"], 88.2)

        # Acción IPC "telemetry"
        ipc = gamebar.handle({"action": "telemetry"}, env=self.env)
        self.assertIn("telemetry", ipc)


if __name__ == "__main__":
    unittest.main()
