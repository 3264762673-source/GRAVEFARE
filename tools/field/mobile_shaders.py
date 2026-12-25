"""Compile field shader families in a disposable Compatibility export tree.

Vertex and pixel entry points share one material selector. Each branch keeps
its original uniforms, including runtime writes. Reuse interpolators between
mutually exclusive branches. Do not call this on an authoring tree.
"""

from pathlib import Path
import re

if __package__:
    from . import mobile_bakes as bake
    from .mobile_programs import FAMILIES
else:
    import mobile_bakes as bake
    from mobile_programs import FAMILIES

BAKED_TEXTURES = tuple(bake.TABLES.values())
# Same sampler name, different color space or pixel filtering. These two
# textures are serialized on materials, with no runtime setters.
SAMPLER_ALIASES = {
    "game/greyline/dawn/cg/rail_finish.gdshader": ("grain", "rail_grain"),
    "effects/gore/shaders/blood_decal.gdshader": ("atlas", "splat_sheet"),
}
PROGRAMS = {p: (name, i) for name, paths in FAMILIES.items() for i, p in enumerate(paths)}
UNIFORM = re.compile(r"\b(?:instance\s+)?uniform\s+(\w+)\s+(\w+)([^;]*);")
VARYING = re.compile(r"\bvarying\s+((?:flat\s+)?\w+)\s+(\w+)\s*;")
ENTRY = re.compile(r"\bvoid\s+(vertex|fragment|sky|light)\s*\(\s*\)\s*\{")
MODES = {
    "kit": "cull_back",
    "paint": "cull_disabled",
    "armor": "cull_disabled",
    "enemy": "cull_disabled, diffuse_lambert",
    "yard": "cull_disabled",
    "water": "cull_disabled, depth_draw_never",
    "interface": "unshaded",
    "screen": "unshaded",
    "add": "unshaded, skip_vertex_transform, cull_disabled, blend_add, depth_draw_never, shadows_disabled, fog_disabled",
    "mix": "unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled",
    "film": "unshaded, cull_disabled, depth_draw_never, shadows_disabled",
    "rain": "unshaded, cull_disabled, depth_draw_never, fog_disabled",
    "lights": "unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled",
    "sign": "unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled",
    "glow": "unshaded, cull_disabled, fog_disabled",
    "rig": "unshaded, cull_disabled, shadows_disabled",
    "fx": "unshaded, cull_disabled, shadows_disabled",
    "terminal": "unshaded, cull_disabled, fog_disabled",
}


def expand(root, path):
    if path == bake.ROOM:
        return ""
    text = re.sub(r"(?<!:)//[^\n]*|/\*.*?\*/", "", (root / path).read_text(), flags=re.S)
    text = re.sub(r'#include "res://([^"]+)"', lambda m: expand(root, m[1]), text)
    return text


def preprocess(text):
    symbols = set()
    lines = []
    active = [True]
    for line in text.splitlines():
        directive = line.strip()
        if directive.startswith("#define "):
            symbols.add(directive.split()[1])
        elif directive.startswith("#ifndef "):
            active.append(directive.split()[1] not in symbols)
        elif directive.startswith("#ifdef "):
            active.append(directive.split()[1] in symbols)
        elif directive == "#if CURRENT_RENDERER == RENDERER_COMPATIBILITY":
            active.append(True)
        elif directive == "#else":
            active[-1] = not active[-1]
        elif directive == "#endif":
            active.pop()
        elif directive.startswith("#"):
            raise ValueError(directive)
        elif directive and all(active):
            lines.append(line)
    if len(active) != 1:
        raise ValueError("Unclosed shader condition")
    return "\n".join(lines)


def closing_brace(code, end):
    depth = 1
    while depth and end < len(code):
        depth += (code[end] == "{") - (code[end] == "}")
        end += 1
    if depth:
        raise ValueError("Unclosed shader block")
    return end


def split_entries(code):
    result = {}
    while match := ENTRY.search(code):
        end = closing_brace(code, match.end())
        result[match[1]] = code[match.end():end-1]
        code = code[:match.start()] + code[end:]
    return code, result


def private_locals(code, scope):
    """Keep helper arguments separate from uniforms introduced by a sibling."""
    # Process balanced functions. A one-line helper must never swallow an
    # adjacent entry point and rename its uniforms as locals.
    declaration = re.compile(r"(?m)^\w+\s+\w+\s*\([^;{}]*\)\s*\{")
    local_type = re.compile(r"\b(?:float|int|bool|[ib]?vec[234]|mat[234])\s+(\w+)")
    output = []
    start = 0
    while match := declaration.search(code, start):
        end = closing_brace(code, match.end())
        body = code[match.start():end]
        names = set(local_type.findall(body[body.index("("):])) & scope
        output.append(code[start:match.start()])
        output.append(re.sub(r"(?<!\.)\b\w+\b", lambda m:
                             "local_" + m[0] if m[0] in names else m[0], body))
        start = end
    output.append(code[start:])
    return "".join(output)


def family(root, name, paths):
    if name == "atlas":
        return Path(__file__).with_name("mobile_finish.gdshader.in").read_text(), {}
    layers = [bake.simplify(p, preprocess(expand(root, p))) for p in paths]
    for index, path in enumerate(paths):
        if path in SAMPLER_ALIASES:
            key, alias = SAMPLER_ALIASES[path]
            layers[index] = re.sub(rf"\b{key}\b", alias, layers[index])
    if len(layers) == 1:
        return layers[0] + "\n", {}
    # GLES allocates the full instance block per visible geometry, even when
    # the per-instance branch is inactive. Enforce this after include expansion.
    layouts = {
        frozenset((match[1], match[2]) for match in UNIFORM.finditer(layer)
                  if match[0].startswith("instance"))
        for layer in layers
    }
    if len(layouts) != 1:
        raise ValueError(f"Mixed instance uniform layouts in {name}. Split this shader family.")
    kinds = {re.search(r"shader_type\s+(\w+);", code)[1] for code in layers}
    if len(kinds) != 1:
        raise ValueError(paths)
    kind = kinds.pop()
    mode = re.search(r"render_mode\s+([^;]+);", layers[0])
    modes = MODES.get(name, mode[1] if mode else "")
    output = [f"shader_type {kind};"]
    if modes:
        output.append(f"render_mode {modes};")
    output.append("uniform int field_layer = 0;")
    common = bake.shared(root, name)
    output.append(common)
    uniforms = {}
    varyings = {}
    defaults = {}
    for index, code in enumerate(layers):
        for m in UNIFORM.finditer(code):
            ty, key, rest = m.groups()
            if key in uniforms:
                old_type, _, old_rest = uniforms[key].groups()
                if ty != old_type or m[0].startswith("instance") != uniforms[key][0].startswith("instance"):
                    raise ValueError((name, key, ty, old_type))
                if "=" in rest and rest.split("=")[-1].strip() != old_rest.split("=")[-1].strip():
                    defaults.setdefault(index, {})[key] = (ty, rest.split("=")[-1].strip(), "source_color" in rest)
            else:
                uniforms[key] = m
                output.append(m[0])
    if sum(m[1].startswith("sampler") for m in uniforms.values()) + common.count("sampler2D") > 10:
        raise ValueError(f"Sampler budget exceeded in {name}")
    entries = []
    for index, code in enumerate(layers):
        local = {m[2] for m in UNIFORM.finditer(code)}
        code = UNIFORM.sub("", code)
        code = re.sub(r"\b(?:render_mode|shader_type|group_uniforms)\b[^;]*;", "", code)
        names = {}
        counters = {}
        for ty, key in VARYING.findall(code):
            counters[ty] = counters.get(ty, 0) + 1
            slot = "field_" + ty.replace(" ", "_") + "_" + str(counters[ty])
            names[key] = slot
            if slot not in varyings:
                output.append(f"varying {ty} {slot};")
                varyings[slot] = ty
        code = VARYING.sub("", code)
        globals_code, _ = split_entries(code)
        symbols = re.findall(r"\b(?:const\s+\w+|struct)\s+(\w+)|(?:^|\n)\s*(?!return\b)\w+\s+(\w+)\s*\(", globals_code)
        for a, b in symbols:
            if (a or b) not in ("if", "return", "for", "while"):
                names[a or b] = f"f{index}_" + (a or b)
        # Several original includes precede a uniform of the same name as
        # a helper argument. Keep function-local identifiers private.
        scope = set(uniforms) | {m[2] for m in VARYING.finditer(layers[index])}
        code = private_locals(code, scope)
        code = re.sub(r"(?<!\.)\b\w+\b", lambda m: names.get(m[0], m[0]), code)
        helpers, stages = split_entries(code)
        output.append(helpers)
        entries.append(stages)
    for stage in ("vertex", "fragment", "sky", "light"):
        if not any(stage in entry for entry in entries):
            continue
        output.append(f"void {stage}() {{")
        custom_position = stage == "vertex" and any(re.search(r"\bPOSITION\s*=", e.get(stage, "")) for e in entries)
        branch = "if"
        for index, entry in enumerate(entries):
            body = entry.get(stage, "")
            if custom_position and not re.search(r"\bPOSITION\s*=", body):
                body += "\nPOSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX,1.);"
            if body:
                output.append(f"{branch} (field_layer == {index}) {{\n{body}\n}}")
                branch = "else if"
        output.append("}")
    return re.sub(r"\n{3,}", "\n\n", "\n".join(output)) + "\n", defaults


def path_for(name):
    return f"game/greyline/quality/programs/{name}.gdshader"


def resource_value(ty, value, colour):
    if ty == "float":
        return str(float(value))
    if ty in ("vec2", "vec3", "vec4"):
        parts = [float(x) for x in value[5:-1].split(",")]
        if len(parts) == 1:
            parts *= int(ty[-1])
        if colour and len(parts) == 3:
            parts.append(1.0)
        kind = "Color" if colour else "Vector" + ty[-1]
        return f"{kind}({', '.join(map(str, parts))})"
    raise ValueError((ty, value))


EXTERNAL = re.compile(r'^\[ext_resource type="Shader" [^\n]*?path="res://([^"]+)" id="([^"]+)"\]$', re.M)
ASSIGN = re.compile(r'^shader = ExtResource\(\s*"([^"]+)"\s*\)\s*$(?:\nshader_parameter/[^\n]*)*', re.M)


def scene(text, defaults, keys):
    ids = {}
    needed = set()

    def shader(match):
        if match[1] not in PROGRAMS:
            return match[0]
        group, layer = PROGRAMS[match[1]]
        ids[match[2]] = group, layer
        return f'[ext_resource type="Shader" path="res://{path_for(group)}" id="{match[2]}"]'

    def assign(match):
        if match[1] not in ids:
            return match[0]
        group, layer = ids[match[1]]
        lines = match[0].splitlines()
        params = {line.split(" = ")[0].split("/")[-1]: line for line in lines[1:] if line}
        result = [lines[0]]
        if len(FAMILIES[group]) > 1:
            result.append(f"shader_parameter/field_layer = {layer}")
        path = FAMILIES[group][layer]
        if path in SAMPLER_ALIASES:
            key, alias = SAMPLER_ALIASES[path]
            if key in params:
                params[alias] = params.pop(key).replace("shader_parameter/" + key, "shader_parameter/" + alias, 1)
        sampler = bake.table(path, group)
        if sampler:
            needed.add(sampler)
            result.append(f'shader_parameter/{sampler} = ExtResource("field_{sampler}")')
            params = {key: line for key, line in params.items() if key in keys[path] or key == "facing"}
        if group == "atlas":
            facing = params.get("facing", "")
            if facing and re.search(r'path="[^"]*/brick/color.jpg" id=' + re.escape(facing.split("(")[-1].split(")")[0]), text):
                result.append("shader_parameter/brick_face = true")
            params.pop("facing", None)
        for key, definition in defaults[group].get(layer, {}).items():
            if key not in params:
                result.append(f"shader_parameter/{key} = {resource_value(*definition)}")
        return "\n".join(result + list(params.values())) + match[0][len(match[0].rstrip()):]

    text = EXTERNAL.sub(shader, text)
    if not ids:
        return text
    text = ASSIGN.sub(assign, text)
    if needed:
        for sampler in sorted(needed):
            line = f'[ext_resource type="Texture2D" path="res://{bake.TABLES[sampler]}" id="field_{sampler}"]'
            text = text.replace("[ext_resource ", line + "\n[ext_resource ", 1)
        # Remove texture dependencies only when the last reference is gone.
        used = set(re.findall(r'ExtResource\(\s*"([^"]+)"', text))
        text = re.sub(r'^\[ext_resource type="Texture2D" [^\n]+ id="([^"]+)"\]\n',
                      lambda m: m[0] if m[1] in used else "", text, flags=re.M)
    return text


def script(text):
    # Procedural coast props, weather and combat warnings bypass scene files.
    aliases = dict(re.findall(r'const (\w+) := preload\("res://([^"]+\.gdshader)"\)', text))

    def assign(m):
        path = m[3] or aliases.get(m[4])
        if path not in PROGRAMS:
            return m[0]
        name, index = PROGRAMS[path]
        line = m[0] + f'\n{m[1]}{m[2]}.set_shader_parameter(&"field_layer", {index})'
        sampler = bake.table(path, name)
        if sampler:
            line += f'\n{m[1]}{m[2]}.set_shader_parameter(&"{sampler}", preload("res://{bake.TABLES[sampler]}"))'
        return line

    text = re.sub(r'^(\t+)(\w+)\.shader = (?:preload\("res://([^"]+\.gdshader)"\)|(\w+))$', assign, text, flags=re.M)
    return re.sub(r'res://([^"\n]+\.gdshader)"',
                  lambda m: 'res://' + path_for(PROGRAMS[m[1]][0]) + '"' if m[1] in PROGRAMS else m[0], text)


def prepare_mobile_shaders(project):
    root = Path(project).resolve()
    if (root / ".git").exists() or root == Path(__file__).resolve().parents[2]:
        raise ValueError("Mobile conversion requires a disposable copy")
    directory = (root / path_for("atlas")).parent
    defaults = {}
    keys = {}
    for path in BAKED_TEXTURES:
        if not (root / path).is_file():
            raise FileNotFoundError(f"Run the field texture bake before exporting {path}")
    directory.mkdir(parents=True, exist_ok=False)
    for name, paths in FAMILIES.items():
        code, defaults[name] = family(root, name, paths)
        (root / path_for(name)).write_text(code)
        for path in paths:
            if bake.table(path, name):
                layer = code if name == "atlas" else bake.simplify(path, preprocess(expand(root, path)))
                keys[path] = {u[2] for u in UNIFORM.finditer(layer + bake.shared(root, name))}
    changed = []
    for folder in ("game", "assets", "effects"):
        for path in (root / folder).rglob("*"):
            if path.suffix not in {".gd", ".tscn", ".tres"}:
                continue
            data = path.read_bytes()
            if b".gdshader" not in data:
                continue
            old = data.decode()
            new = script(old) if path.suffix == ".gd" else scene(old, defaults, keys)
            if new != old:
                path.write_text(new)
                changed.append(str(path.relative_to(root)))
            for ref in re.findall(r'res://([^"\n]+\.gdshader)"', new):
                if ref in PROGRAMS:
                    raise ValueError(f"Unmapped shader {ref} in {path}")
    for path in PROGRAMS:
        (root / path).unlink()
        (root / (path + ".uid")).unlink(missing_ok=True)
    # The program table contains no shaders or device binaries. It only
    # names the variants used by these resources in real chapter entries.
    if (root / "game/greyline/quality/web_programs.gd").is_file():
        catalog = Path(__file__).with_name("webgl") / "compile_catalog.gd.in"
        (root / "game/greyline/quality/compile_catalog.gd").write_bytes(catalog.read_bytes())
    print(f"Mobile materials: {len(changed)} files, {len(PROGRAMS)} shaders -> {len(FAMILIES)} programs")
    return changed
