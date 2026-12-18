extends RefCounted
## SQ-MAT: converts scanned-PBR / solid StandardMaterial3D map materials into the shared stylised
## ShaderMaterial (stylized_surface.gdshader, toon lighting) and holds the per-map mood (dust colour,
## top-down gradient). Used by build_squad_maps.gd / build_arena.gd when they (re)write materials,
## and by tools/sq_mat_convert.gd for the one-off conversion of the saved .tres files, so a rebuild
## produces the same materials. Unshaded (neon) and transparent materials are returned unchanged.

const SURFACE_SHADER := "res://game/squad/maps/common/stylized_surface.gdshader"
const GROUND_SHADER := "res://game/squad/maps/common/island_ground.gdshader"
const PAINTED_BASE := "res://game/squad/maps/materials/stylized/painted_base/painted_base.png"

## Per-map mood, keyed by the map directory name. dust = D-35 §2.1 rule 6 overlay; grad_* = rule 4
## (warm-light top to cool-dark bottom, one direction for every large object of the map).
const MOODS := {
	"map01_neon": {"dust": Color(0.86, 0.7, 0.92), "dust_amount": 0.13,
		"grad_top": Color(1.0, 0.95, 0.92), "grad_bottom": Color(0.5, 0.52, 0.84),
		"patch_tint": Color(1.1, 1.0, 0.86), "prop_value": 0.95, "base_value": 0.74, "shadow_fill": 0.45,
		"shadow_tint": Color(0.46, 0.48, 0.72)},
	"map02_dataport": {"dust": Color(0.64, 0.86, 0.9), "dust_amount": 0.12,
		"grad_top": Color(1.02, 0.98, 0.9), "grad_bottom": Color(0.46, 0.58, 0.8),
		"patch_tint": Color(0.94, 1.02, 1.06), "prop_value": 0.95, "base_value": 0.74, "shadow_fill": 0.45,
		"shadow_tint": Color(0.42, 0.52, 0.72)},
	"map03_garden": {"dust": Color(1.0, 0.94, 0.8), "dust_amount": 0.12,
		"grad_top": Color(1.04, 1.0, 0.92), "grad_bottom": Color(0.64, 0.62, 0.88),
		"patch_tint": Color(1.12, 1.06, 0.84), "prop_value": 0.84, "base_value": 0.78, "shadow_fill": 0.45,
		"shadow_tint": Color(0.52, 0.5, 0.76)},
	# Backlit dusk map: lighter, lavender-warm bottom and brighter base lift the dark side (SQ-LOOK
	# hand-off: ambient is already at its 0.35 cap, so the lift comes from the materials).
	"map04_junkyard": {"dust": Color(1.0, 0.74, 0.5), "dust_amount": 0.14,
		"grad_top": Color(1.1, 0.98, 0.84), "grad_bottom": Color(0.74, 0.62, 0.84),
		"patch_tint": Color(1.1, 0.94, 0.78), "prop_value": 1.0, "base_value": 0.9, "shadow_fill": 0.62,
		"shadow_tint": Color(0.62, 0.52, 0.74)},
	"arena_core": {"dust": Color(0.8, 0.7, 0.96), "dust_amount": 0.12,
		"grad_top": Color(1.0, 0.94, 0.96), "grad_bottom": Color(0.52, 0.5, 0.84),
		"patch_tint": Color(1.06, 0.98, 1.08), "prop_value": 0.95, "base_value": 0.8, "shadow_fill": 0.45,
		"shadow_tint": Color(0.46, 0.46, 0.74)},
}

## World-Y range of the gradient. Terrain (island skirts, dock walls) spans the island underside;
## props span their own standing height so pillars/crates darken toward their feet.
const TERRAIN_RANGE := Vector2(-20.0, 5.0)
const PROP_RANGE := Vector2(-1.5, 9.0)
const TERRAIN_NAMES := ["cliff", "dock_wall", "tile_side"]


static func mood_for(path_or_dir: String) -> Dictionary:
	for key: String in MOODS:
		if path_or_dir.contains(key):
			return MOODS[key]
	return MOODS["map01_neon"]


static func is_terrain(mat_name: String) -> bool:
	for n: String in TERRAIN_NAMES:
		if mat_name.contains(n):
			return true
	return false


## Returns the stylised replacement for `src`, or `src` itself for unshaded / transparent materials.
static func stylize(src: StandardMaterial3D, path: String) -> Material:
	if src.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED \
			or src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return src
	var mood: Dictionary = mood_for(path)
	var mat_name: String = src.resource_name if not src.resource_name.is_empty() else path.get_file().get_basename()
	var terrain: bool = is_terrain(mat_name)
	var m := ShaderMaterial.new()
	m.resource_name = mat_name
	m.shader = load(SURFACE_SHADER) as Shader
	var solid: bool = src.albedo_texture == null
	m.set_shader_parameter("surface_texture", load(PAINTED_BASE) if solid else src.albedo_texture)
	m.set_shader_parameter("albedo_color", src.albedo_color)
	if solid:
		# Painted base mapped in world space (0.6 m per brush cell) so any primitive reads as a
		# painted surface instead of a flat colour; the albedo colour keeps the original palette.
		m.set_shader_parameter("world_triplanar", 1.0)
		m.set_shader_parameter("uv_scale", Vector2(0.6, 0.6))
		m.set_shader_parameter("use_normal", 0.0)
		m.set_shader_parameter("value_contrast", 0.9)
		m.set_shader_parameter("detail_bias", 0.3)
	else:
		m.set_shader_parameter("uv_scale", Vector2(src.uv1_scale.x, src.uv1_scale.y))
		m.set_shader_parameter("world_triplanar", 1.0 if src.uv1_triplanar else 0.0)
		if src.normal_enabled and src.normal_texture != null:
			m.set_shader_parameter("normal_texture", src.normal_texture)
			m.set_shader_parameter("use_normal", 1.0)
			m.set_shader_parameter("normal_strength", src.normal_scale * 0.6)
		else:
			m.set_shader_parameter("use_normal", 0.0)
	# Rule 5 (neighbour contrast): metals keep a tight glossy highlight; everything else stays matte.
	# Diffuse is kept (metallic capped) so metals do not go black under the toon light function.
	if src.metallic >= 0.4:
		m.set_shader_parameter("metallic", 0.15)
		m.set_shader_parameter("roughness", 0.4)
		m.set_shader_parameter("spec_amount", 0.45)
		m.set_shader_parameter("spec_glossiness", 60.0)
		m.set_shader_parameter("specular_amount", 0.5)
	else:
		m.set_shader_parameter("roughness", clampf(src.roughness, 0.7, 1.0))
		m.set_shader_parameter("spec_amount", 0.08)
		m.set_shader_parameter("specular_amount", 0.3)
	apply_mood(m, path, terrain)
	if src.emission_enabled:
		var e: Color = src.emission
		if src.emission_texture != null:
			m.set_shader_parameter("emission_texture", src.emission_texture)
			m.set_shader_parameter("emission_from_texture", 1.0)
			if e == Color(0, 0, 0, 1):
				e = Color(1, 1, 1, 1)
		m.set_shader_parameter("emission_color", e)
		m.set_shader_parameter("emission_energy", src.emission_energy_multiplier)
	return m


## Per-map mood on a stylized_surface material: gradient, top light, dust, toon shade and rim.
## Painted-base (formerly solid colour) materials use prop_value (about 1: palette kept).
static func apply_mood(m: ShaderMaterial, path: String, terrain: bool) -> void:
	var mood: Dictionary = mood_for(path)
	var tex: Texture2D = m.get_shader_parameter("surface_texture") as Texture2D
	var painted: bool = tex != null and tex.resource_path == PAINTED_BASE
	m.set_shader_parameter("base_value", float(mood["prop_value"]) if painted else float(mood["base_value"]))
	var rng: Vector2 = TERRAIN_RANGE if terrain else PROP_RANGE
	m.set_shader_parameter("grad_bottom_y", rng.x)
	m.set_shader_parameter("grad_top_y", rng.y)
	m.set_shader_parameter("grad_top", mood["grad_top"])
	m.set_shader_parameter("grad_bottom", mood["grad_bottom"])
	m.set_shader_parameter("grad_amount", 0.85 if terrain else 0.6)
	m.set_shader_parameter("top_light", 0.15 if terrain else 0.3)
	m.set_shader_parameter("dust_color", mood["dust"])
	m.set_shader_parameter("dust_amount", float(mood["dust_amount"]))
	# Shared toon light: cool tinted shade, lit-side rim (props carry the Overwatch edge highlight;
	# big terrain faces keep it subtle so grazing cliffs do not wash out).
	m.set_shader_parameter("shadow_fill", float(mood["shadow_fill"]) - 0.03)
	m.set_shader_parameter("shadow_tint", mood["shadow_tint"])
	m.set_shader_parameter("rim_amount", 0.15 if terrain else 0.45)


## Stylised parameters for an island_ground.gdshader material (main/path seam, dust, patches).
static func stylize_ground(m: ShaderMaterial, path: String) -> ShaderMaterial:
	var mood: Dictionary = mood_for(path)
	m.set_shader_parameter("dust_color", mood["dust"])
	m.set_shader_parameter("dust_amount", float(mood["dust_amount"]))
	m.set_shader_parameter("patch_tint", mood["patch_tint"])
	m.set_shader_parameter("stroke_texture", load(PAINTED_BASE))
	# Values saved in the shipped ground materials (the shader defaults were tuned further later).
	m.set_shader_parameter("detail_bias", 2.4)
	m.set_shader_parameter("path_detail_bias", 1.4)
	m.set_shader_parameter("value_contrast", 0.75)
	m.set_shader_parameter("posterize", 0.45)
	m.set_shader_parameter("stroke_tile", 2.6)
	m.set_shader_parameter("stroke_amount", 0.9)
	m.set_shader_parameter("rim_amount", 0.0)
	m.set_shader_parameter("spec_amount", 0.0)
	m.set_shader_parameter("shadow_fill", float(mood["shadow_fill"]))
	m.set_shader_parameter("shadow_tint", mood["shadow_tint"])
	return m


## Deterministic painted base (512 px, tileable): 2-3 broad value blotches plus short diagonal brush
## dabs, mid grey around 0.6 so albedo_color carries the hue. Reference-generated (D-35 §1 Sam
## Galloway / Overwatch study rows: big colour blocks, one or two stroke layers, no photo grain).
static func make_painted_base(path: String = PAINTED_BASE) -> Image:
	var size: int = 512
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3517
	var grid: int = 8
	var cells: PackedFloat32Array = PackedFloat32Array()
	cells.resize(grid * grid)
	for i in cells.size():
		cells[i] = rng.randf()
	for y in size:
		for x in size:
			var fx: float = float(x) / float(size) * float(grid)
			var fy: float = float(y) / float(size) * float(grid)
			var ix: int = int(fx)
			var iy: int = int(fy)
			var tx: float = smoothstep(0.0, 1.0, fx - float(ix))
			var ty: float = smoothstep(0.0, 1.0, fy - float(iy))
			var a: float = cells[(iy % grid) * grid + ix % grid]
			var b: float = cells[(iy % grid) * grid + (ix + 1) % grid]
			var c: float = cells[((iy + 1) % grid) * grid + ix % grid]
			var d: float = cells[((iy + 1) % grid) * grid + (ix + 1) % grid]
			var n: float = lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)
			# Three broad value steps.
			var v: float = 0.56 + (floorf(n * 3.0) / 3.0 - 0.33) * 0.14
			img.set_pixel(x, y, Color(v, v * 0.995, v * 0.985))
	# Short diagonal brush dabs (one stroke layer), wrapped so the tile stays seamless.
	for k in 900:
		var cx: int = rng.randi_range(0, size - 1)
		var cy: int = rng.randi_range(0, size - 1)
		var length: int = rng.randi_range(10, 26)
		var width: int = rng.randi_range(2, 4)
		var dv: float = rng.randf_range(-0.05, 0.06)
		for t in length:
			for w in width:
				var px: int = posmod(cx + t, size)
				var py: int = posmod(cy + t / 2 + w, size)
				var base: Color = img.get_pixel(px, py)
				img.set_pixel(px, py, Color(clampf(base.r + dv, 0, 1), clampf(base.g + dv, 0, 1),
						clampf(base.b + dv, 0, 1)))
	if not path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
		img.save_png(ProjectSettings.globalize_path(path))
	return img
