extends "res://tests/seven/derelict.gd"
## Real level cutover, pause and quality changes for the stationary pipe leaks.
## Headless checks verify that no particle allocation or physics work starts.

const CONTACTS := {
	1: {
		"NorthFaceLeak": [Vector3(34.16, 0, 31.55), -1.76, -0.058],
		"WestArcadeLeak": [Vector3(11.2, 0, 38.63), 2.813, -0.114],
	},
	2: {
		"BranchLeak": [Vector3(25.21, 0, 39.18), -0.32, -0.112],
		"UpperMainLeak": [Vector3(35.16, 5, 21.33), -1.287, -0.064],
	},
	3: {
		"ShedLeak": [Vector3(-12.52, 0, 61.075), 0.213, -0.133],
		"EastMainLeak": [Vector3(-0.57, 0, 44.61), 1.215, -0.181],
		"ClippedFlangeLeak": [Vector3(-3.65, 0, -4.16), 1.034, -0.038],
	},
	4: {
		"SluiceLeak": [Vector3(-11.57, -5, 2.46), 1.078, -0.21],
	},
	5: {
		"WestRisersLeak": [Vector3(-9.2, 0, 6.6), 1.131, -0.25],
		"EastRisersLeak": [Vector3(17.31, 0, -13.79), -1.254, -0.058],
	},
}

var _prior: Array[WeakRef] = []


func _views_to_capture() -> Dictionary:
	return CONTACTS


func _result_marker() -> String:
	return "PIPE_LEAKS_RESULT"


func _check_scenery(ruin: Node3D, chapter: int) -> void:
	super._check_scenery(ruin, chapter)
	for ref: WeakRef in _prior:
		u.check(ref.get_ref() == null, "previous scene removed")
	_prior.clear()
	var resources: Array[Resource] = []
	var set_names: Dictionary = CONTACTS[chapter]
	for key: String in set_names:
		var wet: MultiMeshInstance3D = level.get_node(key)
		_prior.append(weakref(wet))
		var pipe := wet.get_node(wet.get("outlet")) as MeshInstance3D
		u.check(pipe != null and pipe.mesh.resource_path.ends_with("breakage/Burst.tres"), key + " elbow")
		u.check(not wet.is_physics_processing(), key + " probe released")
		for resource: Resource in [wet.material_override, wet.multimesh]:
			u.check(not resources.has(resource) and resource.resource_local_to_scene, key + " local resource")
			resources.append(resource)
		if DisplayServer.get_name() == "headless":
			u.check(not wet.visible and not wet.is_processing() and wet.multimesh.instance_count == 0,
					key + " no server work")
		elif game.graphics.tier == &"low":
			u.check(not wet.visible and not wet.is_processing() and wet.multimesh.instance_count == 0,
					key + " no low-tier allocation at entry")
		else:
			u.check(wet.visible and wet.is_processing(), key + " active")
			var surface: Vector3 = set_names[key][0]
			u.check(absf(wet.global_position.y - surface.y - .014) < .012, key + " correct floor")
			var m := wet.material_override as ShaderMaterial
			var source: Vector3 = m.get_shader_parameter(&"source")
			u.check(wet.custom_aabb.has_point(source) and wet.custom_aabb.has_point(Vector3.ZERO),
					key + " motion bounds")
			var local := pipe.to_local(wet.to_global(source))
			u.check(local.distance_to(Vector3(.57663, -.742774, .713647)) < .001, key + " lower lip")
			u.data[key] = {"height": source.y, "position": str(wet.global_position)}


func _record(tag: String) -> void:
	await super._record(tag)
	if not tag.ends_with("_entry") or DisplayServer.get_name() == "headless":
		return
	var wet: MultiMeshInstance3D = _prior.front().get_ref()
	var saved: StringName = game.graphics.setting
	game.graphics.apply(&"high")
	await u.frames(5)
	var stamp: float = wet.get("_elapsed")
	paused = true
	await u.frames(5)
	u.check(stamp == wet.get("_elapsed"), "hold drops in pause")
	paused = false
	await u.frames(4)
	u.check(wet.get("_elapsed") != stamp, "resume flow")
	for tier: StringName in [&"medium", &"low", &"high"]:
		game.graphics.apply(tier)
		await u.frames(3)
		for ref: WeakRef in _prior:
			var stream: MultiMeshInstance3D = ref.get_ref()
			u.check(stream.visible == (tier != &"low") and stream.visible == stream.is_processing(),
					"quality " + tier)
			if tier != &"low":
				u.check(stream.multimesh.visible_instance_count == (77 if tier == &"high" else 45),
						"instance count " + tier)
	game.graphics.apply(saved)
	await u.frames(4)
