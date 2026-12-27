"""Negative controls for the client gate, run with python3 tools/test_client_dependencies.py."""

import contextlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import check_client_dependencies as gate


class Project(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.project = Path(folder.name)
        self.write("manifest.json", '{"runtime_kind": "world"}')
        self.write("project.godot", '[application]\nrun/main_scene="res://scenes/Main.tscn"\n')
        self.write("scenes/Main.tscn", '[gd_scene format=3]\n')
        self.write("systems/doors/server/key.gd", "class_name DoorKeyAuthority\nextends Node\n")
        self.write("systems/doors/server/key.gd.uid", "uid://authority\n")

    def write(self, name, text):
        path = self.project / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def scan(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return gate.check_static_dependencies(self.project)

    def assert_rejected(self, name, source, message):
        self.write(name, source)
        with self.assertRaisesRegex(RuntimeError, message):
            self.scan()

    def test_guarded_mount_and_lightweight_rpc_are_allowed(self):
        self.write("client/session_root.gd", '''
func _ready():
    var progress = load("res://server/session_storage.gd").new() if server_mode else WorldPersistence.new()
    if server_mode:
        if run:
            load("res://addons/gamewave_sdk/session/session_server.gd")
''')
        self.write("systems/doors/common/door_rpc.gd", '''
## GamePlayer is named in a comment.
const HELP = """SessionServer
preload('res://server/ignored.gd')
"""
@rpc("authority")
func moved(open: bool):
    print("SessionPlayerProgress and BizLog.biz are plain text")
''')
        self.write("tmp/legacy/client/ignore.gd", "var player: GamePlayer")
        self.assertEqual(self.scan()["failures"], 0)

    def test_server_only_types_and_logs_are_rejected(self):
        for symbol in ("GamePlayer", "SessionServer", "GameConfigReader", "DoorKeyAuthority"):
            with self.subTest(symbol=symbol):
                self.assert_rejected("game/signal_bus.gd", "signal test(value: Array[" + symbol + "])", symbol)
        self.assert_rejected("game/signal_bus.gd", "func test(): BizLog.biz('test')", "BizLog")

    def test_sdk_config_reader_leak_is_rejected(self):
        self.assert_rejected(gate.SDK + "platform/core/runtime/game_config_sync.gd",
                             "var _reader: GameConfigReader", "GameConfigReader")

    def test_eager_and_unguarded_dynamic_loads_are_rejected(self):
        for source in (
            'extends "res://server/rule.gd"',
            'const Item = preload(\n "res://server/rule.gd")',
            'const PATH: String = "res://server/rule.gd"\nconst Item = preload(PATH)',
            'func test(): var bad = null if server_mode else load("res://server/rule.gd")',
            'func test(): load("../server/rule.gd")',
            'func test(): ResourceLoader.load("res://game/progress_adapter.gd")',
            'func test(): load("res://ships/runtime/seal_server.gd")',
            'func test(): load("uid://authority")',
            'func test():\n    if server_mode:\n        preload("res://server/rule.gd")',
            'func test():\n    if server_mode:\n        pass\n    else:\n        load("res://server/rule.gd")',
        ):
            with self.subTest(source=source):
                self.assert_rejected("client/session_root.gd", source, "server-only")

    def test_static_scene_links_and_uid_only_resources(self):
        for ref in ('path="res://game/rules_server.gd"', 'uid="uid://authority"',
                    'path="res://server/merchant.tscn"', 'path="res://systems/doors/server/key.gd"'):
            with self.subTest(ref=ref):
                self.assert_rejected("systems/doors/door_system.tscn",
                                     '[ext_resource type="Script" ' + ref + ' id="1"]', "attached server")

    def test_direct_autoload_is_rejected(self):
        self.assert_rejected("project.godot", '[autoload]\nStore="*res://server/store.gd"', "startup reference")

    def test_rpc_in_authority_file_requires_extraction(self):
        self.assert_rejected("systems/inventory/stock_server.gd", "@rpc\nfunc count(): pass", "shared script")

    def test_world_routes_and_isolated_pack(self):
        pack = self.write("game.pck", "fixture")
        self.write("addons/webrtc_native/plugin.gdextension", "fixture")
        self.write(".godot/imported/unused.ctex", "fixture")
        self.write("game/Player.tscn", "fixture")
        seen = []

        def observe(command, cwd, route):
            seen.append(route)
            self.assertNotEqual(cwd, self.project)
            self.assertEqual(command[command.index("--main-pack") + 1], str(pack.resolve()))
            self.assertEqual(command[command.index("--path") + 1], str(cwd))
            self.assertEqual("--session" in command, route == "session")
            self.assertTrue((cwd / "addons/webrtc_native/plugin.gdextension").is_file())
            for name in (".godot", "project.godot", "game", "client"):
                self.assertFalse((cwd / name).exists())

        with patch.object(gate, "run_checked", side_effect=observe):
            gate.check_client_dependencies(self.project, "godot", pack)
        self.assertEqual(seen, ["campaign", "session"])

    def test_paid_has_no_world_attempt(self):
        self.write("manifest.json", '{"runtime_kind":"client_only"}')
        with patch.object(gate, "run_checked") as observe, contextlib.redirect_stdout(io.StringIO()):
            gate.check_client_dependencies(self.project, "godot")
        observe.assert_called_once()
        command, _, route = observe.call_args.args
        self.assertEqual(route, "client_only")
        self.assertIn("--dependency-client-only", command)
        self.assertNotIn("--session", command)


class Receipts(unittest.TestCase):
    def receipt(self, route):
        paths = ["res://" + p for p in sorted(gate.AUTHORITY)]
        if route != "client_only":
            paths.append("res://server/session_storage.gd")
        chapters = [] if route == "session" else [f"res://game/Chapter{i}.tscn" for i in range(5)]
        return {
            "chapters": chapters,
            "checks": len(paths) + 10 + len(chapters), "entry": "res://scenes/Main.tscn", "route": route,
            "failures": 0, "frames": 8, "game_root": route != "session",
            "session_player": route == "session", "world_entry": route == "session",
            "session_hud": route == "session", "progress_bound": route != "client_only",
            "rpc_loaded": route != "client_only", "server_scripts": paths,
            "loaded_server_scripts": [], "first_seen": {},
        }

    def test_branch_and_rpc_positive_controls(self):
        for route in ("campaign", "session", "client_only"):
            receipt = self.receipt(route)
            self.assertTrue(gate._valid_receipt(receipt, route))
            for key in ("game_root", "session_hud", "progress_bound", "rpc_loaded", "world_entry", "session_player"):
                with self.subTest(route=route, key=key):
                    self.assertFalse(gate._valid_receipt({**receipt, key: not receipt[key]}, route))

    def test_missing_or_repeated_chapters_fail(self):
        for route in ("campaign", "client_only"):
            receipt = self.receipt(route)
            paths = receipt["chapters"]
            for wrong in ([], paths[1:], paths[:-1] + paths[:1], paths[:-1] + ["res://menu.tscn"]):
                with self.subTest(route=route, chapters=wrong):
                    self.assertFalse(gate._valid_receipt({**receipt, "chapters": wrong}, route))

    def test_omissions_and_early_leaks_are_rejected(self):
        receipt = self.receipt("campaign")
        path = "res://addons/gamewave_sdk/platform/server/game_config_reader.gd"
        fewer = [p for p in receipt["server_scripts"] if p != path]
        for changes in (
            {"checks": len(fewer) + 15, "server_scripts": fewer}, {"frames": 0}, {"failures": 1},
            {"loaded_server_scripts": [path]}, {"first_seen": {path: "autoload"}}, {"checks": 1},
        ):
            with self.subTest(changes=changes):
                self.assertFalse(gate._valid_receipt({**receipt, **changes}, "campaign"))

    def test_invalid_or_ambiguous_process_evidence_fails_even_on_exit_zero(self):
        marker = gate.MARKER + json.dumps(self.receipt("session")) + "\n"
        for stdout, stderr in (("", ""), (marker * 2, ""), (marker, "SCRIPT ERROR: parse error"),
                               (marker, "ERROR: bad resource"), (gate.MARKER + "{}", "")):
            with self.subTest(message=stderr), patch.object(subprocess, "run") as runner:
                runner.return_value = subprocess.CompletedProcess([], 0, stdout, stderr)
                with self.assertRaises(RuntimeError):
                    gate.run_checked(["godot"], self.id(), "session")


if __name__ == "__main__":
    unittest.main()
