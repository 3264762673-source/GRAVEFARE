class_name FxEnvMaterials
extends RefCounted
## FX-03 environment material slots (frozen contract, docs/execution/FX-03.md "环境材质槽约定").
## GLB material names map to shared emissive ShaderMaterials under res://effects/env/materials/.
## Usage A (preferred): the wrapper .tscn sets surface_material_override to these resources
## (tools/apply_env_overrides.gd writes them). Usage B: call apply_slots(root) at runtime.

const DIR := "res://effects/env/materials/"

## Contract slot name -> material file.
const SLOTS: Dictionary = {
	&"NEON_CYAN": "neon_cyan.tres",
	&"NEON_MAGENTA": "neon_magenta.tres",
	&"NEON_RED": "neon_red.tres",
	&"NEON_BLUE": "neon_blue.tres",
	&"NEON_GREEN": "neon_green.tres",
	&"NEON_GOLD": "neon_gold.tres",
	&"LAMP_COOL": "lamp_cool.tres",
	&"LAMP_AMBER": "lamp_amber.tres",
	&"LAMP_AMBER_FLICKER": "lamp_amber_flicker.tres",
	&"LAMP_WARM": "lamp_warm.tres",
	&"CRT_C1": "crt_c1.tres",
	&"CRT_C2": "crt_c2.tres",
	&"CRT_C3": "crt_c3.tres",
	&"CRT_MOON": "crt_moon.tres",
	&"CRT_GLITCH": "crt_glitch.tres",
	&"CRT_DENIED": "crt_denied.tres",
	&"LED_C1": "led_c1.tres",
	&"LED_C2": "led_c2.tres",
	&"VOID_WINDOW": "void_window.tres",
}

## VIS-07 delivered before the contract; its GLB names map onto the slots. c1_crt_screen packs
## four screens into a 2 x 2 UV atlas (tiled CRT_C1 variant); c1_led_rack keeps VIS-07's
## own LED layout texture and animates it (LED shader in mask mode).
const ALIASES: Dictionary = {
	&"c1_neon_cyan": "neon_cyan.tres",
	&"c1_neon_magenta": "neon_magenta.tres",
	&"c1_neon_red": "neon_red.tres",
	&"c1_led_rack": "led_c1_rack.tres",
	&"c1_crt_screen": "crt_c1_atlas2x2.tres",
	&"c1_window_void": "void_window.tres",
	&"c1_light_panel": "lamp_cool.tres",
}


## Material file for a GLB material name, or "" when the name is not an FX-03 slot.
static func file_for(material_name: String) -> String:
	var key := StringName(material_name)
	if SLOTS.has(key):
		return DIR + String(SLOTS[key])
	if ALIASES.has(key):
		return DIR + String(ALIASES[key])
	return ""


## Material for a GLB material name, or null.
static func material_for(material_name: String) -> Material:
	var path := file_for(material_name)
	if path.is_empty():
		return null
	return load(path) as Material


## Replaces slot materials on every MeshInstance3D under root. Surfaces that already have a
## manual override are left alone. Returns the number of surfaces changed.
static func apply_slots(root: Node) -> int:
	var changed := 0
	if root == null:
		return 0
	var nodes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		nodes.append(root)
	for node: Node in nodes:
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for surface in mi.mesh.get_surface_count():
			if mi.get_surface_override_material(surface) != null:
				continue
			var source: Material = mi.mesh.surface_get_material(surface)
			if source == null:
				continue
			var mat := material_for(source.resource_name)
			if mat != null:
				mi.set_surface_override_material(surface, mat)
				changed += 1
	return changed
