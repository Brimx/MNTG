import json
from pathlib import Path
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import audio
import audio_effects


class FakeRunner:
    def __init__(self):
        self.sinks = [
            {"index": 37, "name": "mono_speaker", "description": "Mono", "state": "RUNNING",
             "mute": True, "volume": {"mono": {"value": 45875}}, "balance": 0.0},
            {"index": 67, "name": "alsa_output.speakers", "description": "Altavoces",
             "state": "SUSPENDED", "mute": False,
             "volume": {"front-left": {"value": 65536}, "front-right": {"value": 32768}},
             "balance": 0.0},
        ]
        self.sources = [
            {"index": 70, "name": "alsa_input.mic", "description": "Micrófono",
             "state": "SUSPENDED", "mute": False,
             "volume": {"mono": {"value": 65536}}},
            {"index": 37, "name": "mono_speaker.monitor", "description": "Monitor of Mono",
             "state": "RUNNING", "mute": False,
             "volume": {"mono": {"value": 65536}}},
        ]
        self.sink_inputs = [
            {"index": 100, "sink": 67, "mute": False,
             "volume": {"front-left": {"value": 65536}, "front-right": {"value": 65536}},
             "balance": 0.0,
             "properties": {"application.name": "Firefox", "application.process.binary": "firefox",
                            "application.process.id": "12", "media.name": "YouTube",
                            "node.name": "Firefox"}},
            {"index": 101, "sink": 37, "mute": False,
             "volume": {"front-left": {"value": 32768}, "front-right": {"value": 32768}},
             "balance": 0.0,
             "properties": {"application.name": "Firefox", "media.name": "Spotify",
                            "node.name": "Firefox"}},
            {"index": 102, "sink": 37, "mute": True,
             "volume": {"mono": {"value": 65536}}, "balance": 0.0,
             "properties": {"media.name": "Mono output", "node.name": "output.mono_speaker"}},
        ]
        self.source_outputs = []
        self.calls = []
        self.default_sink = "alsa_output.speakers"

    def __call__(self, argv):
        self.calls.append(list(argv))
        if argv[:3] == ["pactl", "-f", "json"]:
            kind = argv[4] if len(argv) > 4 else ""
            if argv[3] == "info":
                return SimpleNamespace(stdout=json.dumps({
                    "default_sink_name": self.default_sink,
                    "default_source_name": "alsa_input.mic",
                }))
            if kind == "sinks":
                return SimpleNamespace(stdout=json.dumps(self.sinks))
            if kind == "sources":
                return SimpleNamespace(stdout=json.dumps(self.sources))
            if kind == "sink-inputs":
                return SimpleNamespace(stdout=json.dumps(self.sink_inputs))
            if kind == "source-outputs":
                return SimpleNamespace(stdout=json.dumps(self.source_outputs))
        if argv[:2] == ["pactl", "move-sink-input"]:
            index, sink = int(argv[2]), int(argv[3])
            for row in self.sink_inputs:
                if row["index"] == index:
                    row["sink"] = sink
            return SimpleNamespace(stdout="")
        return SimpleNamespace(stdout="")


def pw_object(kind, index, **props):
    return {"id": index, "type": f"PipeWire:Interface:{kind}", "info": {"props": props}}


class FilterRunner(FakeRunner):
    def __init__(self):
        super().__init__()
        self.sink_inputs[0]["properties"].update({"object.serial": "1000", "object.id": "81"})
        self.sink_inputs[0]["format"] = "pcm, format.sample_format = s16le"
        self.sink_inputs[1]["properties"]["object.serial"] = "1001"
        self.sink_inputs[1]["format"] = "pcm"
        self.preferred = ""
        self.processes = {}
        self.events = []
        self.has_physical_output = True
        self.fails_move = False
        self.fails_ready = False

    def __call__(self, argv):
        if argv == ["pw-dump", "-N"]:
            self.calls.append(argv)
            return json.dumps(self.graph())
        if argv == ["pactl", "-f", "json", "info"]:
            self.calls.append(argv)
            return json.dumps({"server_name": "PulseAudio (on PipeWire 1.6.12)",
                               "default_sink_name": self.default_sink,
                               "default_source_name": "alsa_input.mic"})
        if argv[:2] == ["pactl", "set-default-sink"]:
            self.events.append(("default", argv[2]))
            self.preferred = "" if argv[2] == "@NONE@" else argv[2]
            self.default_sink = self.preferred or "alsa_output.speakers"
        if argv[:2] == ["pactl", "move-sink-input"] and self.fails_move:
            if argv[3] != "67":
                self.fails_move = False
                super().__call__(argv)
                raise RuntimeError("fallo después de mover el flujo")
        return super().__call__(argv)

    def graph(self):
        objects = [
            pw_object("Device", 10, **{"device.api": "alsa"}),
            {"type": "PipeWire:Interface:Metadata", "props": {"metadata.name": "default"},
             "metadata": [{"subject": 0, "key": audio_effects.DEFAULT_KEY,
                           "value": {"name": self.preferred}}] if self.preferred else []},
        ]
        if self.has_physical_output:
            objects.append(pw_object("Node", 67, **{"device.id": 10, "media.class": "Audio/Sink",
                                                    "node.name": "alsa_output.speakers",
                                                    "object.serial": 670}))
        for record, index in self.processes.values():
            objects.append(pw_object("Node", index + 10,
                                     **{"node.name": audio_effects._output_name(record)}))
            for offset, side in enumerate(("FL", "FR")):
                objects.extend([pw_object("Port", index + 20 + offset, **{"audio.channel": side}),
                                pw_object("Port", index + 30 + offset, **{"audio.channel": side})])
                if self.has_physical_output:
                    objects.append({
                        "type": "PipeWire:Interface:Link",
                        "info": {"state": "paused", "output-node-id": index + 10,
                                 "input-node-id": 67, "output-port-id": index + 20 + offset,
                                 "input-port-id": index + 30 + offset},
                    })
        return objects

    def launch(self, record):
        name = audio_effects._sink_name(record)
        index = 200 + len(self.processes)
        self.processes[record["id"]] = (record, index)
        self.sinks.append({"index": index, "name": name, "volume": self.sinks[1]["volume"]})
        self.sources.append({"index": index, "name": name + ".monitor"})
        self.events.append(("launch", name))

    def ready(self, record):
        if self.fails_ready or not audio_effects.Graph(self.graph()).linked(record):
            raise RuntimeError("saldo físico sin enlace")
        self.events.append(("linked", audio_effects._sink_name(record)))

    def stop(self, record):
        name = audio_effects._sink_name(record)
        self.processes.pop(record["id"], None)
        self.sinks[:] = [row for row in self.sinks if row["name"] != name]
        self.sources[:] = [row for row in self.sources if row["name"] != name + ".monitor"]
        self.events.append(("stop", name))


class AudioTest(unittest.TestCase):
    def test_snapshot_parses_defaults_streams_sources_and_foreign_mono(self):
        runner = FakeRunner()
        data = audio.snapshot(runner)
        self.assertEqual(data["default_sink"], "alsa_output.speakers")
        self.assertEqual(data["default_source"], "alsa_input.mic")
        mono_sink = next(item for item in data["sinks"] if item["name"] == "mono_speaker")
        self.assertTrue(mono_sink["mute"])
        self.assertEqual(mono_sink["volume"], 70.0)
        self.assertIn("front-left", next(item for item in data["sinks"]
                                         if item["name"] == "alsa_output.speakers")["channels"])
        self.assertTrue(next(item for item in data["sources"]
                             if item["name"] == "mono_speaker.monitor")["monitor"])
        self.assertEqual(len(data["streams"]), 3)
        self.assertEqual(len(data["apps"]), 2)
        firefox = next(item for item in data["apps"] if item["app"] == "Firefox")
        self.assertEqual([stream["index"] for stream in firefox["streams"]], [100, 101])
        self.assertEqual(firefox["streams"][1]["target_name"], "mono_speaker")
        self.assertEqual(firefox["streams"][1]["volume"], 50.0)
        self.assertFalse(data["mono"]["active"])
        self.assertEqual(data["mono"]["foreign"], ["mono_speaker"])

    def test_snapshot_detects_own_mono(self):
        runner = FakeRunner()
        runner.sinks.append({"index": 90, "name": audio.MONO_INPUT, "description": "MNTG Mono",
                             "state": "RUNNING", "mute": False,
                             "volume": {"front-left": {"value": 65536}}})
        data = audio.snapshot(runner)
        self.assertTrue(data["mono"]["active"])
        self.assertEqual(data["mono"]["sink"], audio.MONO_INPUT)
        self.assertFalse(data["mono"]["default"])

    def test_commands_use_separate_argv_and_validate(self):
        calls = []
        runner = calls.append
        audio.set_default_sink("alsa_output.speakers", runner)
        audio.set_default_source("mic", runner)
        audio.set_sink_volume("alsa_output.speakers", 42.6, runner)
        audio.set_sink_mute("alsa_output.speakers", True, runner)
        audio.set_source_volume(70, 10, runner)
        audio.set_source_mute("mic", False, runner)
        audio.set_stream_volume(100, 0, runner)
        audio.set_stream_mute(100, False, runner)
        self.assertEqual(calls, [
            ["pactl", "set-default-sink", "alsa_output.speakers"],
            ["pactl", "set-default-source", "mic"],
            ["pactl", "set-sink-volume", "alsa_output.speakers", "43%"],
            ["pactl", "set-sink-mute", "alsa_output.speakers", "1"],
            ["pactl", "set-source-volume", "70", "10%"],
            ["pactl", "set-source-mute", "mic", "0"],
            ["pactl", "set-sink-input-volume", "100", "0%"],
            ["pactl", "set-sink-input-mute", "100", "0"],
        ])
        for invalid in (
            lambda: audio.set_sink_volume("--help", 50, runner),
            lambda: audio.set_sink_volume("speakers", 101, runner),
            lambda: audio.set_sink_volume("speakers", True, runner),
            lambda: audio.set_stream_volume(0, 50, runner),
            lambda: audio.set_default_sink("", runner),
        ):
            with self.assertRaises(ValueError):
                invalid()

    def test_move_stream_verifies_destination_and_rereads(self):
        runner = FakeRunner()
        result = audio.move_stream(100, "alsa_output.speakers", runner)
        # Ya estaba en ese sink; igualmente comprueba relectura.
        self.assertEqual(result["sink_index"], 67)
        result = audio.move_stream(101, "alsa_output.speakers", runner)
        self.assertEqual(result["sink_name"], "alsa_output.speakers")
        self.assertIn(["pactl", "move-sink-input", "101", "67"], runner.calls)
        with self.assertRaisesRegex(ValueError, "Destino"):
            audio.move_stream(100, "no-existe", runner)
        with self.assertRaisesRegex(ValueError, "Flujo"):
            audio.move_stream(999, "alsa_output.speakers", runner)
        # Simula que el servidor acepta el comando pero no mueve el flujo.
        class Stuck(FakeRunner):
            def __call__(self, argv):
                if argv[:2] == ["pactl", "move-sink-input"]:
                    self.calls.append(list(argv))
                    return SimpleNamespace(stdout="")
                return super().__call__(argv)
        stuck = Stuck()
        with self.assertRaisesRegex(RuntimeError, "no quedó"):
            audio.move_stream(101, "alsa_output.speakers", stuck)

    def test_mono_config_is_private_and_stereo_without_cae_names(self):
        config = audio.mono_config()
        self.assertIn('"Gain 1" = 0.5', config)
        self.assertIn('"Gain 2" = 0.5', config)
        self.assertIn('name = mixL', config)
        self.assertIn('name = mixR', config)
        self.assertIn('outputs = [ "mixL:Out" "mixR:Out" ]', config)
        self.assertIn('node.name         = "mntg_mono_input"', config)
        self.assertIn('node.name         = "mntg_mono_output"', config)
        self.assertIn('audio.position    = [ FL FR ]', config)
        self.assertNotIn("mono_speaker", config)
        with tempfile.TemporaryDirectory() as tmp:
            env = {"HOME": tmp, "XDG_CONFIG_HOME": str(Path(tmp) / "config")}
            path = audio.write_mono_config(env)
            self.assertTrue(path.is_relative_to(Path(tmp) / "config/mntg"))
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(path.read_text(), config)


class EffectsTest(unittest.TestCase):
    def setUp(self):
        self.runner = FilterRunner()
        runtime = self.enterContext(tempfile.TemporaryDirectory())
        self.env = {"XDG_RUNTIME_DIR": runtime, "PATH": "/usr/bin"}
        self.enterContext(patch.object(audio, "_run", side_effect=lambda argv, env: self.runner(argv)))
        self.enterContext(patch.object(audio_effects, "_module_available", return_value=True))
        self.enterContext(patch.object(audio_effects.shutil, "which", return_value="/usr/bin/pipewire"))
        cls = audio_effects.Effects
        self.enterContext(patch.object(cls, "_launch", side_effect=self.runner.launch))
        self.enterContext(patch.object(cls, "_ready", side_effect=self.runner.ready))
        self.enterContext(patch.object(cls, "_stop", side_effect=self.runner.stop))
        self.addCleanup(audio.cleanup, self.env)

    def handle(self, action, **data):
        return audio.handle(dict(action=action, **data), self.env)

    def test_stale_output_cancels_effects(self):
        result = self.handle("effects", target="gone", mono=True, bands=[0]*5)
        self.assertIn("La salida cambió", result["error"])
        self.assertEqual(self.runner.events, [])

    def test_stereo_balance_and_volume_follow_channel_order(self):
        self.runner.sinks[1]["channel_map"] = "front-right,front-left"
        result = self.handle("balance", target=67, value=0.75)
        self.assertNotIn("error", result)
        self.assertEqual(result["sinks"][1]["balance"], -0.5)
        self.assertIn(["pactl", "set-sink-volume", "alsa_output.speakers", "65536", "16384"],
                      self.runner.calls)
        self.handle("sinkVolume", target=67, value=50)
        self.assertIn(["pactl", "set-sink-volume", "alsa_output.speakers", "16384", "32768"],
                      self.runner.calls)
        self.assertIn("error", self.handle("balance", target=37, value=0))

    def test_stream_serial_prevents_action_on_reused_index(self):
        result = self.handle("streamMute", index=100, serial="9000", value=True)
        self.assertIn("error", result)
        self.assertEqual(result["streams"][0]["serial"], "1000")
        self.assertEqual(result["streams"][0]["nodeId"], "81")
        self.assertFalse(any(call[1] == "set-sink-input-mute" for call in self.runner.calls))
        result = self.handle("streamMute", index=100, serial="1000", value=True)
        self.assertNotIn("error", result)
        self.assertIn(["pactl", "set-sink-input-mute", "100", "1"], self.runner.calls)

    def test_filter_activates_replaces_and_restores_only_owned_routes(self):
        result = self.handle("effects", mono=True, bands=[0, 0, 0, 0, 0])
        self.assertNotIn("error", result)
        self.assertTrue(result["effects"]["mono"])
        self.assertTrue(result["effects"]["available"])
        self.assertEqual(result["effects"]["target"], "alsa_output.speakers")
        self.assertEqual([row["index"] for row in result["sinks"]], [37, 67])
        self.assertEqual([row["name"] for row in result["sources"]],
                         ["alsa_input.mic", "mono_speaker.monitor"])
        name = self.runner.default_sink
        self.assertEqual(self.runner.events[:3], [("launch", name), ("linked", name), ("default", name)])
        self.assertEqual([row["sink"] for row in self.runner.sink_inputs], [200, 37, 37])
        result = self.handle("effects", mono=False, bands=[1, 0, 0, -2, 3])
        self.assertNotIn("error", result)
        self.assertEqual(result["effects"]["bands"], [1, 0, 0, -2, 3])
        self.assertEqual(len(self.runner.processes), 1)
        self.assertEqual(self.runner.sink_inputs[0]["sink"], 201)
        self.runner.sink_inputs[0]["sink"] = 37
        self.runner.default_sink = self.runner.preferred = "mono_speaker"
        audio.cleanup(self.env)
        self.assertEqual(self.runner.default_sink, "mono_speaker")
        self.assertEqual([row["sink"] for row in self.runner.sink_inputs], [37, 37, 37])
        self.assertFalse(self.runner.processes)

    def test_cleanup_stops_its_client_if_server_disappears(self):
        self.assertNotIn("error", self.handle("effects", mono=True, bands=list(audio_effects.FLAT)))
        with patch.object(audio, "_run", side_effect=OSError("servidor desaparecido")):
            with self.assertRaisesRegex(OSError, "servidor desaparecido"):
                audio.cleanup(self.env)
        self.assertFalse(self.runner.processes)

    def test_unsupported_playback_remains_on_its_original_output(self):
        self.runner.sink_inputs[0]["format"] = "ac3-iec61937"
        result = self.handle("effects", mono=True, bands=list(audio_effects.FLAT))
        self.assertNotIn("error", result)
        self.assertEqual(self.runner.sink_inputs[0]["sink"], 67)
        self.assertEqual(result["effects"]["partial"], 1)

    def test_failure_after_stream_move_restores_original_default_and_stream(self):
        self.runner.fails_move = True
        result = self.handle("effects", mono=True, bands=list(audio_effects.FLAT))
        self.assertIn("fallo después de mover", result["error"])
        self.assertEqual(self.runner.events[-2][0], "default")
        self.assertEqual(self.runner.preferred, "")
        self.assertEqual(self.runner.default_sink, "alsa_output.speakers")
        self.assertEqual(self.runner.sink_inputs[0]["sink"], 67)
        self.assertFalse(self.runner.processes)

    def test_link_failure_and_hotplug_keep_physical_routes_safe(self):
        self.runner.fails_ready = True
        self.assertIn("error", self.handle("effects", mono=True, bands=list(audio_effects.FLAT)))
        self.assertNotIn("default", [operation for operation, _ in self.runner.events])
        self.assertFalse(self.runner.processes)
        self.runner.fails_ready = False
        self.assertNotIn("error", self.handle("effects", mono=True, bands=list(audio_effects.FLAT)))
        self.runner.has_physical_output = False
        result = self.handle("status")
        self.assertFalse(result["effects"]["available"])
        self.assertIn("suspendido", result["error"])
        self.assertEqual(self.runner.sink_inputs[0]["sink"], 200)
        self.assertNotIn("error", self.handle("defaultSink", target="mono_speaker"))
        self.assertEqual(self.runner.sink_inputs[0]["sink"], 37)
        self.assertFalse(self.runner.processes)

    def test_invalid_values_and_unsupported_sink_cannot_start_filter(self):
        for bands in [[], [0, 0, 0, 0, float("nan")], [0, 0, 0, 0, 13]]:
            self.assertIn("error", self.handle("effects", mono=True, bands=bands))
        self.runner.default_sink = "mono_speaker"
        self.assertIn("error", self.handle("effects", mono=True, bands=list(audio_effects.FLAT)))
        self.assertFalse(self.runner.processes)

    def test_volume_and_balance_set_on_the_filter_move_to_the_output(self):
        self.assertNotIn("error", self.handle("effects", mono=True, bands=[0] * 5))
        name = self.runner.default_sink
        self.assertIn(["pactl", "set-sink-volume", name, "100%"], self.runner.calls)
        private = next(row for row in self.runner.sinks if row["name"] == name)
        output = next(row for row in self.runner.sinks if row["name"] == "alsa_output.speakers")
        output["volume"] = {channel: {"value": 46530} for channel in ("front-left", "front-right")}
        private["volume"] = {"front-left": {"value": 65536}, "front-right": {"value": 36045}}
        private["mute"] = True
        self.runner.calls.clear()
        self.assertNotIn("error", self.handle("status"))
        self.assertIn(["pactl", "set-sink-volume", "alsa_output.speakers", "46530", "25592"], self.runner.calls)
        self.assertIn(["pactl", "set-sink-volume", name, "100%"], self.runner.calls)
        self.assertIn(["pactl", "set-sink-mute", "alsa_output.speakers", "1"], self.runner.calls)
        self.assertIn(["pactl", "set-sink-mute", name, "0"], self.runner.calls)
        # Neutro: no se toca nada más.
        private["volume"] = {channel: {"value": 65536} for channel in ("front-left", "front-right")}
        private["mute"] = False
        self.runner.calls.clear()
        self.handle("status")
        self.assertFalse([call for call in self.runner.calls if call[1:2] == ["set-sink-volume"]])

    def test_balance_survives_volume_zero(self):
        self.handle("balance", target=67, value=0.75)
        self.runner.calls.clear()
        self.handle("sinkVolume", target=67, value=0)
        levels = next(call[3:] for call in self.runner.calls if call[1] == "set-sink-volume")
        self.assertEqual(max(map(int, levels)), 300)
        self.assertLess(min(map(int, levels)), 200)

    def test_graph_has_two_identical_mono_sums_and_five_filters_per_channel(self):
        record = {"id": "0", "mono": True, "bands": [1, 2, 3, 4, 5], "targetSerial": "670", "target": "alsa"}
        args = audio_effects.filter_config(record)["context.modules"][-1]["args"]
        self.assertEqual(args["playback.props"]["target.object"], "670")
        self.assertTrue(args["playback.props"]["node.dont-fallback"])
        graph = args["filter.graph"]
        mix = [node for node in graph["nodes"] if node["label"] == "mixer"]
        self.assertEqual([node["control"] for node in mix], [{"Gain 1": 0.5, "Gain 2": 0.5}] * 2)
        self.assertEqual([node["control"]["Gain"] for node in graph["nodes"]
                          if node["label"] == "bq_peaking"], record["bands"] * 2)
        self.assertEqual(graph["outputs"], ["eqL4:Out", "eqR4:Out"])


CARD = "alsa_output.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__"
MIC = "alsa_input.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__"
SPEAKER = CARD + "Speaker__sink"
FAMILY = "Core Ultra 200V Series Processors HD Audio"
STEREO = {"front-left": {"value": 65536}, "front-right": {"value": 65536}}


def device(index, name, nick, description, kind, port, availability, group=""):
    return {"index": index, "name": name, "description": f"{FAMILY} {description}",
            "volume": dict(STEREO), "active_port": f"[Port] {nick}",
            "ports": [{"name": f"[Port] {nick}", "description": port, "type": kind,
                       "availability": availability, "availability_group": group}],
            "properties": {"node.nick": nick, "device.description": FAMILY,
                           "device.bus": "pci", "device.api": "alsa", "device.class": "sound"}}


class RealRunner(FilterRunner):
    """El portátil real: predeterminada remap de un canal, tres HDMI sin cable y el altavoz."""
    def __init__(self):
        super().__init__()
        group = {"node.link-group": "loopback-1548-12", "node.virtual": "true",
                 "pulse.module.id": "536870916"}
        self.sinks = [
            {"index": 40, "name": "mono_speaker", "description": "Mono", "ports": [],
             "volume": {"mono": {"value": 65536}},
             "properties": dict(group, **{"device.class": "filter"})},
            *(device(index, f"{CARD}HDMI{port}__sink", f"HDMI {port}",
                     f"HDMI / DisplayPort {port} Output (Stereo)", "HDMI",
                     f"HDMI / DisplayPort {port} Output", "not available")
              for index, port in ((62, 3), (63, 2), (64, 1))),
            device(65, SPEAKER, "Speaker", "Speaker", "Speaker", "Speaker", "availability unknown"),
        ]
        self.sources = [
            device(66, MIC + "Mic2__source", "sound", "Stereo Microphone", "Mic",
                   "Stereo Microphone", "not available", "Headset Mic"),
            device(67, MIC + "Mic1__source", "sound", "Digital Microphone", "Mic",
                   "Digital Microphone", "availability unknown"),
        ]
        self.sink_inputs = [{"index": 39, "sink": 65, "volume": {"mono": {"value": 65536}},
                             "channel_map": "mono", "format": "pcm",
                             "properties": dict(group, **{"media.name": "Mono output",
                                                          "node.name": "output.mono_speaker",
                                                          "object.serial": "39"})}]
        self.default_sink = self.preferred = "mono_speaker"

    def graph(self):
        objects = super().graph()
        for obj in objects:
            if obj.get("id") == 67 and obj["type"].endswith("Node"):
                obj["info"]["props"]["node.name"] = SPEAKER
        group = "loopback-1548-12"
        return objects + [
            pw_object("Node", 39, **{"node.name": "output.mono_speaker", "node.link-group": group}),
            pw_object("Node", 40, **{"node.name": "mono_speaker", "node.link-group": group,
                                     "media.class": "Audio/Sink"}),
            {"type": "PipeWire:Interface:Link",
             "info": {"state": "paused", "output-node-id": 39, "input-node-id": 67}},
        ]


class RealHardwareTest(unittest.TestCase):
    def setUp(self):
        self.runner = RealRunner()
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.saved = root / "config/mntg/audio.json"
        self.env = {"XDG_RUNTIME_DIR": str(root), "XDG_CONFIG_HOME": str(root / "config"),
                    "PATH": "/usr/bin"}
        self.enterContext(patch.object(audio, "_run", side_effect=lambda argv, env: self.runner(argv)))
        self.enterContext(patch.object(audio_effects, "_module_available", return_value=True))
        self.enterContext(patch.object(audio_effects.shutil, "which", return_value="/usr/bin/pipewire"))
        cls = audio_effects.Effects
        self.enterContext(patch.object(cls, "_launch", side_effect=lambda r: self.runner.launch(r)))
        self.enterContext(patch.object(cls, "_ready", side_effect=lambda r: self.runner.ready(r)))
        self.enterContext(patch.object(cls, "_stop", side_effect=lambda r: self.runner.stop(r)))
        self.addCleanup(lambda: audio.cleanup(self.env))

    def handle(self, action, **data):
        return audio.handle(dict(action=action, **data), self.env)

    def use_speaker(self):
        self.runner.default_sink = self.runner.preferred = SPEAKER

    def store(self, mono=True, bands=(0, 0, 0, 0, 0), name=SPEAKER):
        self.saved.parent.mkdir(parents=True, exist_ok=True)
        self.saved.write_text(json.dumps(
            {"version": 1, "sinks": {name: {"mono": mono, "bands": list(bands)}}}))

    def test_short_labels_order_and_unplugged_devices(self):
        data = self.handle("status")
        self.assertEqual([row["label"] for row in data["sinks"]], ["Altavoces", "Mono"])
        self.assertEqual(data["sinks"][0]["description"], FAMILY + " Speaker")
        self.assertEqual([row["label"] for row in data["sources"]], ["Micrófono interno"])
        self.assertEqual(data["streams"], [])
        for row in self.runner.sinks[1:4] + self.runner.sources[:1]:
            row["ports"][0]["availability"] = "available"
        data = self.handle("status")
        self.assertEqual([row["label"] for row in data["sinks"]],
                         ["Altavoces", "HDMI 3", "HDMI 2", "HDMI 1", "Mono"])
        self.assertEqual([row["label"] for row in data["sources"]],
                         ["Micrófono de auriculares", "Micrófono interno"])

    def test_default_or_busy_unplugged_output_stays_visible(self):
        hdmi = CARD + "HDMI1__sink"
        self.runner.default_sink = hdmi
        self.runner.sink_inputs.append({"index": 90, "sink": 62, "properties": {
            "application.name": "mpv"}})
        self.assertEqual([row["label"] for row in self.handle("status")["sinks"]],
                         ["Altavoces", "HDMI 3", "HDMI 1", "Mono"])

    def test_external_and_repeated_names(self):
        headset = {"index": 80, "name": "bluez_output.AA.1", "description": "WH-1000XM4",
                   "properties": {"device.api": "bluez5", "device.description": "WH-1000XM4"}}
        twins = [device(index, f"twin{index}", nick, "Speaker", "Speaker", "Speaker", "available")
                 for index, nick in ((81, "Frontal"), (82, "Trasero"))]
        self.runner.sinks = [headset, *twins]
        self.assertEqual([row["label"] for row in self.handle("status")["sinks"]],
                         ["Altavoces · Frontal", "Altavoces · Trasero", "WH-1000XM4"])

    def test_applications_with_link_group_are_not_hidden(self):
        self.runner.sink_inputs[0]["properties"]["application.name"] = "Loopback del usuario"
        self.assertEqual(len(self.handle("status")["streams"]), 1)

    def test_virtual_default_explains_and_points_to_the_speaker(self):
        effects = self.handle("status")["effects"]
        self.assertFalse(effects["available"])
        self.assertEqual(effects["reason"], "«Mono» es una salida virtual")
        self.assertEqual(effects["physical"], SPEAKER)
        self.assertIn("error", self.handle("effects", mono=True, bands=list(audio_effects.FLAT)))
        self.assertFalse(self.runner.processes)
        self.use_speaker()
        effects = self.handle("status")["effects"]
        self.assertEqual((effects["available"], effects["reason"], effects["physical"]), (True, "", ""))

    def test_applying_saves_privately_and_disabling_forgets(self):
        self.use_speaker()
        self.assertNotIn("error", self.handle("effects", mono=True, bands=[2, 0, 0, 0, -1]))
        self.assertEqual(json.loads(self.saved.read_text()), {"version": 1, "sinks": {
            SPEAKER: {"mono": True, "bands": [2.0, 0.0, 0.0, 0.0, -1.0]}}})
        self.assertEqual(self.saved.stat().st_mode & 0o777, 0o600)
        # El flujo del módulo mono_speaker no se arrastra al filtro.
        self.assertEqual(self.runner.sink_inputs[0]["sink"], 65)
        audio.cleanup(self.env)
        self.assertIn(SPEAKER, audio_effects.saved_effects(self.env))
        self.assertNotIn("error", self.handle("effects", mono=False, bands=list(audio_effects.FLAT)))
        self.assertEqual(audio_effects.saved_effects(self.env), {})

    def test_corrupt_or_altered_file_is_ignored_and_replaced(self):
        self.saved.parent.mkdir(parents=True)
        entry = {"mono": True, "bands": [0, 0, 0, 0, 0]}
        for text in ("{", "[]", "null", "\udcff",
                     json.dumps({"version": 2, "sinks": {SPEAKER: entry}}),
                     json.dumps({"version": 1, "sinks": {SPEAKER: dict(entry, mono=1)}}),
                     json.dumps({"version": 1, "sinks": {SPEAKER: dict(entry, bands=[0]*4)}}),
                     json.dumps({"version": 1, "sinks": {SPEAKER: dict(entry, bands=[0, 0, 0, 0, 99])}}),
                     json.dumps({"version": 1, "sinks": {SPEAKER: dict(entry, extra=1)}})):
            self.saved.write_text(text, errors="surrogatepass")
            with patch("sys.stderr"):
                self.assertEqual(audio_effects.saved_effects(self.env), {}, text)
                self.assertTrue(audio.restore(self.env, attempts=1))
        self.assertFalse(self.runner.processes)
        self.use_speaker()
        with patch("sys.stderr"):
            self.assertNotIn("error", self.handle("effects", mono=True, bands=list(audio_effects.FLAT)))
        self.assertIn(SPEAKER, audio_effects.saved_effects(self.env))

    def test_choosing_the_speaker_restores_its_effects(self):
        self.store(bands=[1, 0, 0, 0, 0])
        data = self.handle("defaultSink", target=SPEAKER)
        self.assertNotIn("error", data)
        self.assertTrue(data["effects"]["mono"])
        self.assertEqual(data["effects"]["bands"], [1, 0, 0, 0, 0])
        data = self.handle("defaultSink", target="mono_speaker")
        self.assertEqual(self.runner.default_sink, "mono_speaker")
        self.assertFalse(self.runner.processes)
        self.assertIn(SPEAKER, audio_effects.saved_effects(self.env))

    def test_failed_restore_on_switch_keeps_the_chosen_output_audible(self):
        self.store()
        self.runner.fails_ready = True
        data = self.handle("defaultSink", target=SPEAKER)
        self.assertIn("Efectos no restaurados", data["error"])
        self.assertEqual(self.runner.default_sink, SPEAKER)
        self.assertFalse(self.runner.processes)
        self.assertIn(SPEAKER, audio_effects.saved_effects(self.env))

    def test_session_restore_waits_for_the_sink(self):
        self.store()
        speaker = self.runner.sinks.pop()
        self.runner.default_sink, self.runner.preferred = "mono_speaker", SPEAKER
        waits = []

        def appear(delay):
            waits.append(delay)
            if len(waits) == 2:
                self.runner.sinks.append(speaker)
                self.runner.default_sink = SPEAKER

        self.assertTrue(audio.restore(self.env, attempts=5, sleep=appear))
        self.assertEqual(len(waits), 2)
        self.assertEqual(len(self.runner.processes), 1)

    def test_session_restore_is_bounded_and_leaves_audio_on_failure(self):
        self.store()
        self.use_speaker()
        self.runner.fails_ready = True
        waits = []
        with patch("sys.stderr") as stderr:
            self.assertFalse(audio.restore(self.env, attempts=3, sleep=waits.append))
        self.assertEqual(len(waits), 2)
        self.assertIn("no restaurados", "".join(call.args[0] for call in stderr.write.call_args_list))
        self.assertEqual(self.runner.default_sink, SPEAKER)
        self.assertFalse(self.runner.processes)

    def test_session_restore_leaves_a_virtual_default_alone(self):
        self.store()
        self.assertTrue(audio.restore(self.env, attempts=3, sleep=self.fail))
        self.assertEqual(self.runner.default_sink, "mono_speaker")
        self.assertFalse(self.runner.events)


if __name__ == "__main__":
    unittest.main()
