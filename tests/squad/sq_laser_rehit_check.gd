extends SceneTree
## D36-FULLRUN regression: the algorithm's ring laser hits a hero at most once per 0.5 s while the
## hero stays inside a beam (the guard used to break 1.5 s into the sweep -> a hit every frame).
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_laser_rehit_check.gd --headless
## Prints SQ_LASER_REHIT_RESULT checks=N failures=M.

const HERO_SRC := """extends Node3D
var hits: Array[float] = []
var clock: float = 0.0
func is_alive() -> bool:
	return true
func is_downed() -> bool:
	return false
func take_damage(_amount: float, _from: Vector3, _source: StringName) -> void:
	hits.append(clock)
"""

var _checks: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		push_error("CHECK FAILED: " + label)


func _run() -> void:
	var boss: Node3D = (load("res://game/squad/enemies/Algorithm.tscn") as PackedScene).instantiate() as Node3D
	boss.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(boss)
	var script := GDScript.new()
	script.source_code = HERO_SRC
	script.reload()
	var hero := Node3D.new()
	hero.set_script(script)
	root.add_child(hero)
	await process_frame
	boss.global_position = Vector3.ZERO
	boss.set(&"_arena_center", Vector3.ZERO)
	hero.global_position = Vector3(0.0, 0.0, -8.0)
	var heroes: Array[Node3D] = [hero]
	boss.set(&"_heroes", heroes)
	boss.set(&"_attack_dir", Vector3(0.0, 0.0, -1.0))
	boss.call(&"_attack_fire", &"algorithm_ring_laser")
	# Hold the beam on the hero (angle 0) for 3 s of attack time at 60 Hz.
	var t: float = 0.0
	while t < 3.0:
		boss.set(&"_state_time", t)
		hero.set(&"clock", t)
		boss.call(&"_laser_step")
		t += 1.0 / 60.0
	var hits: Array = (hero.get(&"hits") as Array).duplicate()
	var min_gap: float = INF
	for i in range(1, hits.size()):
		min_gap = minf(min_gap, float(hits[i]) - float(hits[i - 1]))
	print("SQ_LASER_REHIT hits=%d min_gap=%.3f" % [hits.size(), min_gap])
	_check(hits.size() >= 5 and hits.size() <= 7, "3 s inside a beam: one hit per 0.5 s (%d hits)" % hits.size())
	_check(min_gap >= 0.49, "no two laser hits closer than 0.5 s (min gap %.3f s)" % min_gap)
	# A new sweep starts with a clean guard.
	boss.call(&"_attack_fire", &"algorithm_ring_laser")
	boss.set(&"_state_time", 0.0)
	hero.set(&"clock", 10.0)
	boss.call(&"_laser_step")
	_check((hero.get(&"hits") as Array).size() == hits.size() + 1, "a new sweep can hit at once")
	print("SQ_LASER_REHIT_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var f: FileAccess = FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": {"hits": hits.size(), "min_gap": min_gap, "failures": _failures}}))
		f.close()
	boss.queue_free()
	hero.queue_free()
	await process_frame
	quit(0 if _failures.is_empty() else 1)
