extends "res://tests/induction/field_foundry_checkpoint.gd"
## Isolate door geometry from combat. Teleport to the failed approach or a
## nearby point, then move through both sides using only the marker heading.
## A pass does not rely on the navigation solver or steering round obstructions.

const ENTRIES: Array[Vector3] = [
	Vector3(12.1, 0, 8.94),
	Vector3(10.6, 0, 7.5),
	Vector3(8.8, 0, 5.7),
	Vector3(11, 0, 5.1),
	Vector3(10.2, 0, 4.4),
	Vector3(10.1, 0, 11.3),
	Vector3(11.4, 0, 16.8),
	Vector3(0.8, 0, 7.6),
	Vector3(1.75, 0, 9.15),
]


func _result_marker() -> String:
	return "FIELD_PUMP_PATH_RESULT"


func _journey() -> void:
	player.invulnerable = true
	await _skip_cut(20)
	await u.frames(90)
	# Nobody hits or deflects the operator during the straight-line tests.
	mission.set_physics_process(false)
	level.get_node("Encounters").process_mode = Node.PROCESS_MODE_DISABLED
	for foe: Node3D in _alive_enemies():
		foe.queue_free()
	await u.frames(4)
	var valve: Node3D = mission.valves[&"low"]
	var data: Array[Dictionary] = []
	for i: int in ENTRIES.size():
		var entry: Vector3 = ENTRIES[i]
		await _teleport(entry, valve.aim_point())
		var path: PackedVector3Array = _nav_path(player.position, valve.position)
		if i == 2:
			print("PUMP_NAV_FROM_CORNER ", path)
			_path = path
			_path_i = 1
			_path_goal = valve.global_position
			_path_age = 0.0
			intent.clear()
			_walk_to_goal(valve.global_position, 1.0 / 60.0, false)
			u.check(intent.move.length() > 0.5, "navigation advances across a 36 cm corner")
			intent.clear()
		for phase: int in 3:
			var dest: Vector3 = valve.global_position
			if phase > 0:
				(
						await _teleport(
								Vector3(4.5, 0, 2.2) + Vector3.RIGHT * (i - 4) * 0.493,
								Vector3(10, 1.3, 7)
						)
				)
			var reached: bool
			var trace: Array[StringName]
			var at: Vector3
			for tick: int in 210:
				await physics_frame
				at = player.global_position
				if (
						(phase == 0 and _flat(at).distance_to(_flat(dest)) < 1.97)
						or (phase > 0 and at.x > 10.1)
				):
					reached = true
					break
				var info: Dictionary
				if phase == 0:
					info = mission._pump(&"d54_m2_second", at)
				elif phase == 1:
					info = mission._to_core(&"d54_m2_exit", at)
				else:
					info = mission._take_deck(&"d54_m2_second", at)
				var target: Node3D = info.target as Node3D
				if trace.is_empty() or trace.back() != target.name:
					trace.append(target.name)
				var heading: Vector3 = target.global_position - at
				var local: Vector3 = Basis(Vector3.UP, player.rotation.y).inverse() * heading
				intent.move = Vector2(local.x, -local.z).normalized()
			intent.clear()
			u.check(
					reached,
					"walk to marked path %d/%d from %s stopped at %s"
					% [i, phase, str(entry), str(at)]
			)
			u.check(trace.size() <= 4, "no flip between two hints")
			data.append(
					{
						"start": str(entry),
						"leg": phase,
						"via": trace,
						"end": str(at),
						"ok": reached,
					}
			)
	u.data["routes"] = data
	game.open_main_menu()
	await u.frames(5)
