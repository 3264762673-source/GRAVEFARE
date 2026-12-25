"""Build a single-threaded Godot 4.8 Web template for the field renderer.

Input is a local copy of the upstream godotengine/godot 4.8-stable source
archive. Source, the editor and installed templates are never modified.
Use the official Emscripten 6.0.12 environment, SCons 4 and zstandard.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
WEBGL = Path(__file__).with_name("webgl")
SOURCES = {
    "storage/material_storage.cpp": "612933ea6fcadb265f5b719f0cd8fc56051af6cce466d495996e69e171f3e99f",
    "../../scene/resources/material.cpp": "fc0f63a5c3bb8543dcb04020642d65d329e0abf8fc43aa469bf94ce94996bbf4",
    "shader_gles3.cpp": "574aa78c752941bdd0fe306fac795f012beac8d8f1644cf27701b092b47a8210",
    "rasterizer_scene_gles3.cpp": "ed8140344996e2a4ec30d171871a3fd7ce803b9d8e918b53d3ebc6a3685c600b",
}


def specialize(source: Path, trace=False):
    """Use Godot's existing first-bind path for the exact WebGL scene pass."""
    folder = source / "drivers/gles3"
    for name, expected in SOURCES.items():
        if hashlib.sha256((folder / name).read_bytes()).hexdigest() != expected:
            raise ValueError(f"Expected an unmodified 4.8-stable {name}")

    path = folder / "shader_gles3.cpp"
    text = path.read_text()
    start = text.index("\t\tVersion::Specialization spec;", text.index("void ShaderGLES3::_initialize_version"))
    text = text[:start] + '''#ifdef WEB_ENABLED
		// The scene's warm-up draws bind the actual specialization. Avoid
		// linking four unrelated defaults per material on WebGL.
		if (name == "SceneShaderGLES3") {
			continue;
		}
#endif
''' + text[start:]
    path.write_text(add_program_queue(text, trace))
    tag_materials(source, trace)

    path = folder / "rasterizer_scene_gles3.cpp"
    text = path.read_text()
    start = text.index("\t" * 6 + "if (inst->omni_light_gl_cache.is_empty()) {")
    end = text.index("\t" * 6 + "if (inst->area_light_gl_cache.is_empty()) {", start)
    # The upstream renderer sends the light counts on every base-pass
    # change. Do not change the additive/shadow passes or fog and decals.
    text = text[:start] + '''#ifdef WEB_ENABLED
						// Omni and spot loops already stop at the per-draw count.
						// Reuse the program when a moving light crosses a mesh.
						if (shader->unshaded) {
							spec_constants |= SceneShaderGLES3::DISABLE_LIGHT_OMNI | SceneShaderGLES3::DISABLE_LIGHT_SPOT | SceneShaderGLES3::DISABLE_LIGHT_AREA;
						}
#else
''' + text[start:end].rstrip() + "\n#endif\n\n" + text[end:]
    path.write_text(text)



def tag_materials(source: Path, trace: bool):
    """Associate each WebGL program with its resource or existing material key."""
    path = source / "drivers/gles3/storage/material_storage.cpp"
    text = path.read_text()
    at = text.index('#include "material_storage.h"') + len('#include "material_storage.h"')
    text = text[:at] + '''
#ifdef WEB_ENABLED
extern String field_source_name;
#endif
''' + text[at:]
    call, = (r for r in text.splitlines() if "shaders.scene_shader.version_set_code(version" in r)
    text = text.replace(call, '''#ifdef WEB_ENABLED
	field_source_name = path;
#endif
''' + call + '''
#ifdef WEB_ENABLED
	field_source_name = String();
#endif''')
    path.write_text(text)

    path = source / "scene/resources/material.cpp"
    text = path.read_text()
    call = "\tRID new_shader = RS::get_singleton()->shader_create_from_code(code);"
    body = '''#ifdef WEB_ENABLED
	// Tag generated materials by their existing key without modifying shader code.
	uint64_t field_key[2];
	static_assert(sizeof(field_key) == sizeof(mk));
	memcpy(field_key, &mk, sizeof(mk));
	const String label = "generated://field/" + String::num_uint64(field_key[0], 16) + "_" + String::num_uint64(field_key[1], 16);
'''
    if trace:
        fields = ("texture_filter detail_uv transparency alpha_antialiasing_mode shading_mode blend_mode "
                  "depth_draw_mode depth_test cull_mode diffuse_mode specular_mode billboard_mode detail_blend_mode "
                  "roughness_channel emission_op distance_fade stencil_mode stencil_flags stencil_compare "
                  "stencil_reference deep_parallax grow proximity_fade orm feature_mask flags")
        values = ", ".join(f"uint32_t(mk.{field})" for field in fields.split())
        body += '\tprint_line("FIELD_KEY ", label, ' + values + ');\n'
    body += '''	RID new_shader = RS::get_singleton()->shader_create_from_code(code, label);
#else
''' + call + "\n#endif"
    path.write_text(text.replace(call, body))


def add_program_queue(text: str, trace: bool) -> str:
    """Add a small GLES3 bridge only in the private single-thread build."""
    common = (WEBGL / "programs.cpp.in").read_text()
    register = (WEBGL / "register.cpp.in").read_text()
    acquire = (WEBGL / "acquire.cpp.in").read_text()
    if trace:
        common = '''String field_source_name;
static HashMap<void *, String> field_sources;
'''
        register = '''#ifdef WEB_ENABLED
	if (name == "SceneShaderGLES3") {
		field_sources[version] = field_source_name;
	}
#endif
'''
        acquire = '''#ifdef WEB_ENABLED
	if (name == "SceneShaderGLES3") {
		String path = field_sources.has(p_version) ? field_sources[p_version] : String("unregistered");
		print_line("FIELD_SHADER ", path, " ", p_variant, " ", p_specialization, " ", _version_get_sha1(p_version).substr(0, 12));
	} else {
		print_line("FIELD_SHADER ", name, " ", p_variant, " ", p_specialization);
	}
#endif
'''
    clear = "field_sources.erase" if trace else "field_remove"
    text = text.replace("static String _mkid(", "#ifdef WEB_ENABLED\n" + common + "#endif\n\nstatic String _mkid(")
    text = text.replace("\tif (p_initialize) {", register + "\n\tif (p_initialize) {")
    text = text.replace("\tspec.id = glCreateProgram();", acquire + "\tspec.id = glCreateProgram();")
    marker = "\t// Variants not compiled yet, just return"
    return text.replace(marker, "#ifdef WEB_ENABLED\n\t" + clear + "(p_version);\n#endif\n" + marker)


def configure_phone(project: Path, template: Path | None):
    """Set the Web variant in a private staging tree, before editor import."""
    if project.resolve() == ROOT or (project / ".git").exists():
        raise ValueError("Phone preset changes require a disposable project")
    path = project / "export_presets.cfg"
    presets = path.read_text()
    header = re.search(r'(?m)^\[(preset\.\d+)\]\s+name="Web"\s+platform="Web"', presets)
    if not header:
        raise ValueError("No Web export preset")
    section = re.search(r'(?ms)^\[' + re.escape(header[1]) + r'\.options\]\s*\n(.*?)(?=^\[|\Z)', presets)
    if not section:
        raise ValueError("No Web export options")
    body = section[1]
    options = {"variant/thread_support": False}
    if template:
        with zipfile.ZipFile(template) as archive:
            for name in ("godot.js", "godot.wasm", "godot.html"):
                if not archive.getinfo(name).file_size:
                    raise ValueError(f"Empty template component: {name}")
        options["custom_template/release"] = str(template.resolve())
    for key, value in options.items():
        line = key + "=" + json.dumps(value, ensure_ascii=False)
        pattern = re.compile(r"(?m)^" + re.escape(key) + r"\s*=.*$")
        body = pattern.sub(lambda _: line, body) if pattern.search(body) else line + "\n" + body
    path.write_text(presets[:section.start(1)] + body + presets[section.end(1):])


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("archive", type=Path, help="Godot 4.8-stable source .tar.gz")
    cli.add_argument("--trace", action="store_true", help="Build a local program inventory template, without prelinking")
    cli.add_argument("--jobs", type=int, default=5)
    args = cli.parse_args()
    if args.jobs < 1:
        cli.error("Choose at least one build job")
    tmp = ROOT / "tmp"
    tmp.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=tmp, prefix="field-engine-") as work:
        with tarfile.open(args.archive, "r:gz") as archive:
            archive.extractall(work, filter="data")
        source = Path(work) / "godot-4.8-stable"
        specialize(source, args.trace)
        subprocess.run([sys.executable, "-m", "SCons", "platform=web", "target=template_release",
                        "threads=no", "lto=none", "use_static_cpp=no", f"-j{args.jobs}"],
                       cwd=source, check=True, env={**os.environ, "BUILD_NAME": "greyline"})
        result = source / "bin/godot.web.template_release.wasm32.nothreads.zip"
        with zipfile.ZipFile(result) as archive:
            if archive.testzip():
                raise RuntimeError("Corrupt export template")
        output = ROOT / ("tmp/greyline-trace-4.8.zip" if args.trace else "export/greyline-web-4.8.zip")
        output.parent.mkdir(exist_ok=True)
        (output.parent / ".gdignore").touch()
        shutil.copy2(result, output.with_suffix(".part"))
        output.with_suffix(".part").replace(output)
        print(output)


if __name__ == "__main__":
    main()
