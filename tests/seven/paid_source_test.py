"""Offline tests for the paid source generator. No editor, account or billing calls."""

from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "tools/mercer/prepare_paid.py"
SPEC = importlib.util.spec_from_file_location("prepare_paid", SOURCE)
paid = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(paid)


class PaidSourceTest(unittest.TestCase):
    def setUp(self):
        scratch = ROOT / "tmp"
        scratch.mkdir(exist_ok=True)
        self.folder = tempfile.TemporaryDirectory(prefix="paid-source-", dir=scratch)
        self.addCleanup(self.folder.cleanup)
        self.path = Path(self.folder.name)
        (self.path / ".gdignore").touch()
        self.listing = paid.json_file(SOURCE.with_name("client.json"))
        self.languages = self.listing["game"]["supported_languages"]
        self.catalog = self.path / "localization/messages.json"
        self.catalog.parent.mkdir()
        self.authoring = ROOT / "localization/messages.json"

    def fixture(self):
        src = paid.json_file(self.authoring)
        first = next(iter(src["messages"].values()))
        return {"schema_version": 1, "source_language": "en", "messages": {"fixture": first}}

    def normalize(self, catalog):
        paid.write(self.catalog, catalog)
        paid.host_languages(self.path, self.listing)
        return paid.json_file(self.catalog)["messages"]["fixture"]["translations"]

    def test_web_texture_import_is_private_and_target_specific(self):
        original = (ROOT / "project.godot").read_bytes()
        for target in ("web", "native"):
            candidate = self.path / target
            candidate.mkdir()
            paid.write(candidate / "manifest.json", self.listing)
            (candidate / "project.godot").write_text('config_version=5\n[rendering]\n')
            shutil.copy2(ROOT / "export_presets.cfg", candidate)
            # Exercise the actual texture policy without requiring the complete
            # shader library in this two-file fixture. The PCK test draws it.
            with patch.object(sys, "path", [str(ROOT / "tools"), *sys.path]):
                with patch("export_web.prepare_mobile_shaders") as shaders:
                    paid.prepare_export(candidate, target)
                    if target == "web":
                        shaders.assert_called_once_with(candidate.resolve())
                    else:
                        shaders.assert_not_called()
            data = (candidate / "project.godot").read_text()
            self.assertEqual("textures/vram_compression/import_etc2_astc=true" in data, target == "web")
            self.assertIn("export/convert_text_resources_to_binary=false", data)
        self.assertEqual((ROOT / "project.godot").read_bytes(), original)

    def test_export_refuses_world_and_working_project(self):
        with self.assertRaisesRegex(ValueError, "private generated project"):
            paid.prepare_export(ROOT, "web")
        paid.write(self.path / "manifest.json", {"runtime_kind": "world"})
        with self.assertRaisesRegex(ValueError, "client_only"):
            paid.prepare_export(self.path, "web")

    def test_actual_catalog_and_edition(self):
        world = paid.json_file(ROOT / "manifest.json")
        self.assertEqual(paid.SDK, "1.5.30")
        self.assertEqual(len(self.languages), 15)
        self.assertNotIn("ru", self.languages)
        self.assertEqual(set(world["game"]["supported_languages"]), set(self.languages))
        self.assertEqual(set(self.listing["game"]["translations"]), set(self.languages))
        original = self.authoring.read_bytes()
        shutil.copy2(self.authoring, self.catalog)
        paid.host_languages(self.path, self.listing)
        original_items = json.loads(original)["messages"]
        normalized = paid.json_file(self.catalog)["messages"]
        self.assertEqual(set(original_items), set(normalized))
        for key, info in normalized.items():
            translations = info["translations"]
            self.assertEqual(list(translations), self.languages, key)
            for code in self.languages:
                self.assertEqual(translations[code], original_items[key]["translations"][code], key)
        self.assertEqual(self.authoring.read_bytes(), original)
        self.assertFalse(self.catalog.with_name("selection.gd").exists())
        self.assertFalse((ROOT / "localization/selection.gd").exists())

    def test_public_title(self):
        game = paid.json_file(ROOT / "manifest.json")["game"]
        catalog = paid.json_file(self.authoring)["messages"]
        shell = (ROOT / "web/loading.html").read_text()
        loading = json.loads(shell.split("const loadingMessages = ", 1)[1].split(";\n", 1)[0])
        self.assertEqual(set(loading), set(self.languages))
        self.assertIn('config/name="Last Train Out"', (ROOT / "project.godot").read_text().splitlines())
        for listing in (game, self.listing["game"]):
            self.assertEqual(listing["name"], "Last Train Out")
        for code in self.languages:
            title = {"zh": "七号，归队", "zh-hant": "七號，歸隊"}.get(code, "Last Train Out")
            with self.subTest(code=code):
                for listing in (game, self.listing["game"]):
                    self.assertEqual(listing["translations"][code]["name"], title)
                self.assertEqual(loading[code]["title"], title)
                for key in ("rail.window_title", "v2.menu.title"):
                    self.assertEqual(catalog[key]["translations"][code], title)
                for key in ("rail.edition", "menu.title", "v2.menu.subtitle"):
                    self.assertEqual(catalog[key]["translations"][code], title.upper())

    def test_old_and_canonical_keys(self):
        for current, old, expected in [("new", None, "new"), (None, "old", "old"),
                                       ("same", "same", "same"), ("", "old", "old")]:
            with self.subTest(current=current, old=old):
                src = self.fixture()
                tr = src["messages"]["fixture"]["translations"]
                del tr["zh-hant"]
                if current is not None:
                    tr["zh-hant"] = current
                if old is not None:
                    tr["zh-TW"] = old
                normalized = self.normalize(src)
                self.assertEqual(normalized["zh-hant"], expected)
                self.assertNotIn("zh-TW", normalized)

    def test_conflicts_and_missing_text_fail_without_overwriting(self):
        for key, value in [("zh-TW", "conflict"), ("zh-hant", ""), ("id", "  "), ("fr", None)]:
            with self.subTest(key=key):
                src = self.fixture()
                src["messages"]["fixture"]["translations"][key] = value
                with self.assertRaisesRegex(ValueError, "fixture"):
                    self.normalize(src)
                self.assertEqual(paid.json_file(self.catalog), src)

    def test_checkpoint_requires_host(self):
        ticket = self.path / "game/greyline/ticket"
        shutil.copytree(ROOT / "game/greyline/ticket", ticket)
        for asset in ("effects/foundry_surge/FoundrySurge.tscn",
                      "game/greyline/foundry/pressure_cue/Release.tscn",
                      "game/greyline/foundry/pressure_cue/release.gd"):
            dest = self.path / asset
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / asset, dest)
        code = (ticket / "through_ticket.gd").read_bytes()
        paid.hosted_gate(self.path)
        self.assertEqual((ticket / "through_ticket.gd").read_bytes(), code)
        self.assertNotIn("GW_DEBUG_CHECKPOINT", (ticket / "editor_preview.gd").read_text())
        self.assertIn("return false", (ticket / "editor_preview.gd").read_text())
        self.assertIn("GW_DEBUG_CHECKPOINT", (ROOT / "game/greyline/ticket/editor_preview.gd").read_text())
        (ticket / "access_policy.gd").write_text("extends RefCounted\n")
        with self.assertRaisesRegex(ValueError, "recheck host policy"):
            paid.hosted_gate(self.path)


if __name__ == "__main__":
    unittest.main()
