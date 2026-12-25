"""Exercise paid delivery failures before starting the renderer or an external service."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("delivery", ROOT / "tools/mercer/check_delivery.py")
delivery = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(delivery)


class DeliveryTest(unittest.TestCase):
    def setUp(self):
        scratch = ROOT / "tmp"
        scratch.mkdir(exist_ok=True)
        (scratch / ".gdignore").touch(exist_ok=True)
        private = tempfile.TemporaryDirectory(dir=scratch)
        self.addCleanup(private.cleanup)
        self.root = Path(private.name)
        self.project = self.root / "paid"
        self.project.mkdir()
        self.delivery = self.root / "mobile"
        self.delivery.mkdir()
        self.kind("client_only")
        sdk = self.project / "addons/gamewave_sdk"
        sdk.mkdir(parents=True)
        (sdk / "package.json").write_text(json.dumps({"version": "1.5.30"}))
        self.files = []
        self.mobile = {"profiles": [], "default_profile": "mobile-mid", "target": "mobile-arm64",
                       "schema": "gw.profile-build-delivery/1"}
        self.plan = {"schema": "gw.profile-build-plan/1", "target": "mobile-arm64",
                     "default_profile": "mobile-mid", "game_id": "fixture",
                     "sdk": {"sdk_version": "1.5.30"}, "profiles": list(delivery.MOBILE)}
        for tier in delivery.MOBILE:
            prefix = "" if tier == "mobile-mid" else f"profiles/{tier}/"
            profile = {"profile": tier}
            for role, name in delivery.PROFILE_FILES.items():
                row = self.add(f"client/native/mobile-arm64/{prefix}{name}", tier.encode())
                profile[role] = row.copy()
            self.mobile["profiles"].append(profile)
        self.add("boot.bin", b"packed")
        self.write()

    def kind(self, kind):
        (self.project / "manifest.json").write_text(json.dumps({"runtime_kind": kind, "game": {"id": "fixture"}}))

    def add(self, name, payload):
        member = self.delivery / name
        member.parent.mkdir(exist_ok=True, parents=True)
        member.write_bytes(payload)
        entry = {"path": name, "sha256": hashlib.sha256(payload).hexdigest(), "size_bytes": len(payload)}
        self.files.append(entry)
        return entry

    def write(self, mobile=True):
        if mobile:
            self.files = [v for v in self.files if v["path"] not in ("build-plan.json", "profile-delivery.json")]
            canonical = json.dumps(self.plan, sort_keys=True, separators=(",", ":"))
            self.mobile.setdefault("plan_sha256", hashlib.sha256(canonical.encode()).hexdigest())
            self.add("build-plan.json", json.dumps(self.plan, indent=2).encode())
            self.add("profile-delivery.json", json.dumps(self.mobile).encode())
        (self.delivery / "artifacts.json").write_text(json.dumps({"schema_version": 1, "files": self.files}))

    def check(self):
        return delivery.inspect_delivery(self.delivery, "mobile")

    def test_checks_actual_inventory_and_all_three_packs(self):
        count, rows = self.check()
        self.assertEqual(count, 18)
        self.assertEqual(set(rows), set(delivery.MOBILE))
        result = {"client_only": {"checks": 43, "server_scripts": ["authority"], "loaded_server_scripts": [],
                                  "chapters": ["one", "two", "three", "four", "five"]}}
        with patch.object(delivery, "check_client_dependencies", return_value=result) as gate, \
                patch.object(delivery, "check_test_isolation") as isolation, patch("builtins.print"):
            delivery.validate(self.project, self.delivery, "mobile", "godot")
        expected = {self.delivery / row["path"] for row in rows.values()}
        self.assertEqual({call.args[2] for call in gate.call_args_list}, expected)
        self.assertEqual({call.args[1] for call in isolation.call_args_list}, expected)

    def test_bad_size_and_same_size_tampering(self):
        for contents in (b"off", b"broken"):
            with self.subTest(data=contents):
                (self.delivery / "boot.bin").write_bytes(contents)
                with self.assertRaisesRegex(ValueError, "digest"):
                    self.check()

    def test_duplicate_and_unexpected_files(self):
        self.files.append(self.files[0].copy())
        self.write()
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            self.check()
        self.files.remove(self.files[0])
        self.add("extra/game.pck", b"another pack")
        self.write()
        with self.assertRaisesRegex(ValueError, "Unexpected"):
            self.check()

    def test_missing_and_duplicate_profile(self):
        record = self.mobile["profiles"].pop()
        self.write()
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            self.check()
        record["profile"] = "mobile-mid"
        self.mobile["profiles"].append(record)
        self.write()
        with self.assertRaisesRegex(ValueError, "duplicate"):
            self.check()

    def test_profile_integrity_and_default(self):
        self.mobile["default_profile"] = "mobile-low"
        self.write()
        with self.assertRaisesRegex(ValueError, "Inconsistent"):
            self.check()
        self.mobile["default_profile"] = "mobile-mid"
        self.mobile["profiles"][0]["entry"]["sha256"] = "00" * 32
        self.write()
        with self.assertRaisesRegex(ValueError, "inventory"):
            self.check()

    def test_mismatched_plan_or_sdk(self):
        self.plan["sdk"]["sdk_version"] = "1.5.24"
        self.write()
        with self.assertRaisesRegex(ValueError, "another build"):
            self.check()
        del self.mobile["plan_sha256"]
        self.write()
        with self.assertRaisesRegex(ValueError, "Wrong game or SDK"):
            delivery.validate(self.project, self.delivery, "mobile", "godot")

    def test_crossed_profile_metadata(self):
        profiles = self.mobile["profiles"]
        profiles[0]["report"] = profiles[1]["report"]
        self.write()
        with self.assertRaisesRegex(ValueError, "metadata"):
            self.check()

    def test_malformed_and_symlink_paths(self):
        path = self.delivery / "boot.bin"
        alias = self.delivery / "link"
        alias.symlink_to(path)
        item = next(file for file in self.files if file["path"] == "boot.bin")
        for name in ("../boot.bin", "./boot.bin", "a//boot.bin", str(path), "link", "x\\y"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                item["path"] = name
                self.write()
                self.check()

    def test_matching_desktop_target(self):
        for target, name in (("web", "web/index.pck"), ("macos-arm64", "native/macos-arm64/game.pck")):
            with self.subTest(target=target):
                self.files = []
                self.add(name, b"standalone")
                self.write(mobile=False)
                self.assertEqual(delivery.inspect_delivery(self.delivery, target)[0], 1)
                with self.assertRaises(ValueError):
                    delivery.inspect_delivery(self.delivery, "macos-arm64" if target == "web" else "web")

    def test_world_and_pack_mutation_rejected(self):
        self.kind("world")
        with self.assertRaisesRegex(ValueError, "paid"):
            delivery.validate(self.project, self.delivery, "mobile", "godot")
        self.kind("client_only")

        def mutate(_project, _godot, pack):
            pack.write_bytes(b"changed")
            return {"client_only": {}}

        with patch.object(delivery, "check_client_dependencies", side_effect=mutate), \
                patch.object(delivery, "check_test_isolation"), self.assertRaisesRegex(ValueError, "changed"):
            delivery.validate(self.project, self.delivery, "mobile", "godot")


if __name__ == "__main__":
    unittest.main()
