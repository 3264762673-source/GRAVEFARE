"""Verify that the scene encoding adjustment cannot leak into the next client."""
import sys
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import build_release as release


class PrivateExport(unittest.TestCase):
    def test_restoration(self):
        for original in (b'', b'[editor]\nexport/convert_text_resources_to_binary=true\n'):
            for fail_at in ("import", "pack", None):
                with self.subTest(original=original, failure=fail_at), tempfile.TemporaryDirectory(dir=ROOT / 'tmp') as folder:
                    root = Path(folder)
                    project = root / 'project.godot'
                    previous = b'[application]\nconfig/name="Test"\n' + original
                    project.write_bytes(previous)
                    target = root / 'server.pck'
                    calls = []

                    def inspect(godot, source, *args):
                        self.assertEqual((godot, source), ('godot', root))
                        self.assertIn('export/convert_text_resources_to_binary=false', project.read_text())
                        self.assertIn('config/name="Test"', project.read_text())
                        step = 'pack' if args else 'import'
                        if args:
                            self.assertEqual(args, ('--export-pack', 'Server Pack', str(target)))
                        calls.append(step)
                        if step == fail_at:
                            raise RuntimeError(step)

                    with patch.object(release, 'import_project', inspect), patch.object(release, 'run_godot', inspect):
                        if fail_at:
                            with self.assertRaisesRegex(RuntimeError, fail_at):
                                release.export_server_pack('godot', root, target)
                        else:
                            release.export_server_pack('godot', root, target)
                    self.assertEqual(calls, ['import'] if fail_at == 'import' else ['import', 'pack'])
                    self.assertEqual(project.read_bytes(), previous)


if __name__ == '__main__':
    unittest.main()
