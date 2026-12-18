extends "res://tests/induction/field_phone.gd"
## No movement or firing. Sample genuine unoccluded sightlines from the
## gameplay camera and ensure the first pack leaves time to learn the pad.


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	var camera: Camera3D = player.camera
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var first: float = -1.0
	var seen: int = 0
	var waking: bool = false
	var count: int = 0
	var anchors: Node3D = level.get_node("Forecourt")
	for tick in 210:
		await physics_frame
		var visible: int = 0
		count = 0
		for actor: Node3D in get_nodes_in_group(&"xeno_feeding"):
			for anchor: Node3D in anchors.get_children():
				if actor.global_position.distance_to(anchor.global_position) > 1.3:
					continue
				count += 1
				waking = waking or actor.target != null
				var point: Vector3 = actor.aim_point()
				if not camera.is_position_in_frustum(point):
					break
				var ray := PhysicsRayQueryParameters3D.create(
						camera.global_position, point, 1, [player.get_rid()]
				)
				if space.intersect_ray(ray).is_empty():
					visible += 1
				break
		if visible > 0 and first < 0.0:
			first = mission._clock
		seen = maxi(seen, visible)
	u.data["first_s"] = first
	u.data["seen"] = seen
	u.data["at_rest"] = count
	u.check(first >= 0.0 and first < 1.75, "contact in the first two seconds")
	u.check(seen >= 2, "two or more clear sightlines")
	u.check(count == 3 and not waking, "three settled newcomers")
	u.check(mission.stats.damage_taken == 0.0 and player.alive, "no hit at rest")
	u.check(mission.stats.peak_alive <= mission.alive_cap, "bounded population")
	game.open_main_menu()
	await u.frames(4)
	u.finish("FORECOURT_WATCH_RESULT")
