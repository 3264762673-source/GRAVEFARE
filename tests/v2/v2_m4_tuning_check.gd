extends SceneTree
## D40-M4HOLD tuning check: the M4 hold reads v2.m4.* from GameTuning, a changed value takes
## effect and restoring the default restores the behaviour. Isolated: edits only the in-memory
## GameTuning fields of this run, never tuning/gameplay.json.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_m4_tuning_check.gd --headless

const MISSION := "res://game/v2/foundry/foundry_mission.gd"

var checks := 0
var failures := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", what)


func _initialize() -> void:
	await process_frame
	var tuning: Node = root.get_node_or_null(^"/root/GameTuning")
	_check(tuning != null, "GameTuning autoload present")
	if tuning == null:
		_finish()
		return
	var level := (load("res://game/v2/foundry/V2Foundry.tscn") as PackedScene).instantiate()
	root.add_child(level)
	await process_frame
	var mission: Node = root.get_tree().get_first_node_in_group(&"v2f_mission")
	_check(mission != null, "M4 mission node found")
	if mission == null:
		_finish()
		return
	var fields: Dictionary = tuning.get("_fields")
	var cap_default: int = int(mission.call(&"_hold_cap"))
	var sec_default: float = float(mission.call(&"_hold_seconds"))
	_check(cap_default == 14, "default hold cap 14 (got %d)" % cap_default)
	_check(is_equal_approx(sec_default, 30.0), "default hold seconds 30 (got %.1f)" % sec_default)
	# Adjust.
	var cap_field: Dictionary = fields[&"v2.m4.hold_alive_cap"]
	var sec_field: Dictionary = fields[&"v2.m4.hold_seconds"]
	var cap_orig: Variant = cap_field["value"]
	var sec_orig: Variant = sec_field["value"]
	cap_field["value"] = 4
	sec_field["value"] = 45.0
	_check(int(mission.call(&"_hold_cap")) == 4, "adjusted cap 4 applies")
	_check(is_equal_approx(float(mission.call(&"_hold_seconds")), 45.0), "adjusted seconds 45 apply")
	# Restore.
	cap_field["value"] = cap_orig
	sec_field["value"] = sec_orig
	_check(int(mission.call(&"_hold_cap")) == 14, "restored cap 14")
	_check(is_equal_approx(float(mission.call(&"_hold_seconds")), 30.0), "restored seconds 30")
	level.queue_free()
	_finish()


func _finish() -> void:
	print("V2_M4_TUNING_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
