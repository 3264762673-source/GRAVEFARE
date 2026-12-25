"""Run from the game root with python3 -m unittest tools.field.test_mobile_shaders."""
from pathlib import Path
import re
import shutil
import tempfile
import unittest

from . import mobile_bakes as bake
from . import mobile_shaders as mobile

ROOT = Path(__file__).resolve().parents[2]
EXAMPLES = (
    "game/induction/passage/SouthPassage.tscn",
    "game/greyline/hall/PressureHall.tscn",
    "game/greyline/nave/Paving.tres",
    "game/greyline/nave/ServiceLane.tres",
    "game/greyline/nave/Masonry.tres",
    "game/greyline/dawn/cg/RailReply.tscn",
    "effects/gore/materials/blood_decal.tres",
    "effects/grey_steam/SteamVeil.tscn",
    "game/induction/front_line.gd",
    "effects/field_warning/field_signal.gd",
)


class MobileExport(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        (ROOT / "tmp").mkdir(exist_ok=True)
        work = tempfile.TemporaryDirectory(dir=ROOT / "tmp")
        cls.addClassCleanup(work.cleanup)
        cls.project = Path(work.name)

        def include(name):
            path = cls.project / name
            if path.exists():
                return
            path.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(ROOT / name, path)
            if path.suffix in (".gdshader", ".gdshaderinc"):
                for dependency in re.findall(r'#include "res://([^"]+)"', path.read_text()):
                    include(dependency)

        for path in (*mobile.PROGRAMS, *EXAMPLES, *mobile.BAKED_TEXTURES, bake.ROOM):
            include(path)
        cls.changed = mobile.prepare_mobile_shaders(cls.project)

    def read(self, path):
        return (self.project / path).read_text()

    def test_disposable_only(self):
        with self.assertRaises(ValueError):
            mobile.prepare_mobile_shaders(ROOT)
        with self.assertRaises(FileExistsError):
            mobile.prepare_mobile_shaders(self.project)
        self.assertEqual(set(self.changed), set(EXAMPLES))
        self.assertTrue(all((ROOT / src).exists() for src in mobile.PROGRAMS))

    def test_all_layers_and_samplers(self):
        self.assertEqual(sum(map(len, mobile.FAMILIES.values())), len(mobile.PROGRAMS))
        for name, paths in mobile.FAMILIES.items():
            with self.subTest(group=name):
                code = self.read(mobile.path_for(name))
                self.assertEqual(code.count("shader_type "), 1)
                samplers = [m[2] for m in mobile.UNIFORM.finditer(code) if m[1].startswith("sampler")]
                self.assertLessEqual(len(samplers), 10)
                self.assertEqual(len(set(samplers)), len(samplers))
                if len(paths) > 1:
                    self.assertEqual(set(map(int, re.findall(r"field_layer == (\d+)", code))),
                                     set(range(len(paths))))
                for path in paths:
                    self.assertFalse((self.project / path).exists())
                    if sampler := bake.table(path, name):
                        self.assertIn(sampler, samplers)

    def test_instance_uniforms_are_confined_to_their_original_surfaces(self):
        for name, paths in mobile.FAMILIES.items():
            generated = self.read(mobile.path_for(name))
            actual = set(re.findall(r"\binstance\s+uniform\s+(\w+)\s+(\w+)", generated))
            for path in paths:
                original = mobile.preprocess(mobile.expand(ROOT, path))
                expected = set(re.findall(r"\binstance\s+uniform\s+(\w+)\s+(\w+)", original))
                self.assertEqual(actual, expected, path)
        self.assertNotIn("instance uniform", self.read(mobile.path_for("toon_static")))
        self.assertIn("instance uniform float hit_flash", self.read(mobile.path_for("toon")))

    def test_export_refuses_to_merge_dynamic_and_static_layouts(self):
        for a, b in (("toon", "toon_static"), ("wing_seal", "mix"), ("rune_pool", "lights")):
            paths = (mobile.FAMILIES[a][0], mobile.FAMILIES[b][0])
            with self.subTest(a=a, b=b), self.assertRaisesRegex(ValueError, "Mixed instance"):
                mobile.family(ROOT, a, paths)

    def test_table_data(self):
        for sampler, path in bake.TABLES.items():
            self.assertGreater((self.project / path).stat().st_size, 1024)
            settings = (ROOT / (path + ".import")).read_text()
            if sampler != "works":  # RGB only
                self.assertIn("process/fix_alpha_border=false", settings)
            self.assertIn("process/premult_alpha=false", settings)
            self.assertIn("mipmaps/generate=" + ("false" if sampler == "room_slices" else "true"), settings)

    def test_static_bindings(self):
        for path, sampler in zip(EXAMPLES[:5] + EXAMPLES[7:8],
                                 ("works", "kiln_deck", "nave_ink", "nave_ink", "nave_ink", "jet_cards")):
            text = self.read(path)
            self.assertEqual(text.count('path="res://' + bake.TABLES[sampler] + '"'), 1)
            self.assertIn(f'shader_parameter/{sampler} = ExtResource("field_{sampler}")', text)
            for material in text.split("[sub_resource")[1:]:
                self.assertLessEqual(material.count("shader_parameter/field_layer = "), 1)
        self.assertIn("shader_parameter/field_layer = 10", self.read(EXAMPLES[0]))
        self.assertNotIn("shader_parameter/vortices", self.read(EXAMPLES[7]))
        self.assertIn("shader_parameter/rail_grain", self.read(EXAMPLES[5]))
        self.assertIn("rail_grain : source_color", self.read(mobile.path_for("glass")))
        self.assertIn("shader_parameter/splat_sheet", self.read(EXAMPLES[6]))
        self.assertIn("splat_sheet : source_color, filter_nearest_mipmap", self.read(mobile.path_for("decal")))

    def test_generated_materials(self):
        film = self.read("game/induction/front_line.gd")
        self.assertIn('skin.set_shader_parameter(&"field_layer", 5)', film)
        self.assertIn('skin.set_shader_parameter(&"room_slices", preload(', film)
        warning = self.read("effects/field_warning/field_signal.gd")
        self.assertIn('_arc.set_shader_parameter(&"field_layer", 6)', warning)
        self.assertIn('mat.set_shader_parameter(&"field_layer", 5)', warning)

    def test_copy_boundaries(self):
        self.assertNotIn("hint_depth_texture", self.read(mobile.path_for("spray")))
        self.assertNotIn("hint_screen_texture", self.read(mobile.path_for("interface")))
        self.assertIn("hint_screen_texture", self.read(mobile.path_for("screen")))
        deep = "effects/grey_blast/cinder/deep.gdshader"
        self.assertNotIn(deep, mobile.PROGRAMS)
        self.assertIn("hint_depth_texture", mobile.expand(ROOT, deep))
