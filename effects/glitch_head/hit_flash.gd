class_name HitFlash
extends RefCounted
## Helper for the enemy hit flash overlay (FX-02). Presentation only.
##   HitFlash.material_for(chapter) -> ShaderMaterial (shared, do not edit at runtime)
##   HitFlash.apply(model_root, chapter) / HitFlash.clear(model_root)
## The integrator keeps its own timer (enemy.gd flash()) and calls clear() when it ends.
## Meshes in the group &"no_hit_flash" (GlitchHead board, ScreenGlitch face) are skipped: they
## flash themselves through their own shader and an overlay would break their billboard.

const C1 := preload("res://effects/glitch_head/hit_flash.tres")
const C2 := preload("res://effects/glitch_head/hit_flash_c2.tres")
const SKIP_GROUP := &"no_hit_flash"


static func material_for(chapter: int) -> ShaderMaterial:
	return C2 if chapter >= 2 else C1


static func apply(model_root: Node, chapter: int = 1) -> void:
	var mat: ShaderMaterial = material_for(chapter)
	for mi: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_in_group(SKIP_GROUP):
			(mi as MeshInstance3D).material_overlay = mat
	for head: Node in model_root.find_children("*", "Node3D", true, false):
		if head.has_method(&"flash"):
			head.call(&"flash")


static func clear(model_root: Node) -> void:
	for mi: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi as MeshInstance3D
		if m.material_overlay == C1 or m.material_overlay == C2:
			m.material_overlay = null
