extends SceneTree
## D54-HALL step 6: build_v2_hall.gd's static build_hall(level, options) is callable from another
## build script. Builds the hall twice in memory (nothing is saved): defaults, and with
## {"relay": false, "gates": false, "evac": false, "mission_script": "", "intro_shot": false,
##  "reserve_rects": [Rect2(22, 24, 16, 8)]} and checks the optional groups and reserved area.
##   engine-cli check run --project <game> --script res://tests/d54/hall_api.gd --headless --label D54-HALL-API

const HALL := "res://game/v2/level/build_v2_hall.gd"

var passes: int = 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


func _level() -> Node3D:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	level.name = "ApiHall"
	root.add_child(level)
	return level


func _run() -> void:
	var hall: GDScript = load(HALL)
	var a := _level()
	var ra: Dictionary = hall.call(&"build_hall", a, {})
	_check(bool(ra.get("ok")), "default build ok")
	_check(is_equal_approx(float(ra.get("hall_storey")), 5.4), "hall storey 5.4 m")
	_check(a.get_node_or_null("Generated/Navigation/Props/Relay") != null, "default places the relay")
	_check(a.get_node_or_null("Mission") != null and a.get_node_or_null("GateLeft") != null, "default places mission and gates")
	root.remove_child(a)
	a.free()
	var reserve := Rect2(22.0, 24.0, 16.0, 8.0)
	var b := _level()
	var rb: Dictionary = hall.call(&"build_hall", b, {"relay": false, "gates": false, "evac": false,
		"mission_script": "", "intro_shot": false, "reserve_rects": [reserve]})
	_check(bool(rb.get("ok")), "option build ok")
	_check(b.get_node_or_null("Generated/Navigation/Props/Relay") == null, "relay=false leaves no relay")
	_check(b.get_node_or_null("GateLeft") == null and b.get_node_or_null("Evac") == null, "gates/evac off")
	_check(b.get_node_or_null("Mission") == null and b.get_node_or_null("IntroShot") == null, "no mission / intro shot")
	var inside := 0
	for group_path in ["Arsenal", "Arena/Barrels", "Decor", "Generated/Navigation/Props"]:
		var holder := b.get_node_or_null(group_path)
		if holder == null:
			continue
		for child in holder.get_children():
			var n := child as Node3D
			if n == null or n.name in [&"Dais", &"Carpet"] or String(n.name).begins_with("Pew_"):
				continue
			if reserve.has_point(Vector2(n.global_position.x, n.global_position.z)):
				inside += 1
				print("D54_HALL_API reserved area holds %s" % b.get_path_to(n))
	_check(inside == 0, "reserve_rects keeps pads, barrels, candles and cover out (%d inside)" % inside)
	_check(int(rb.get("nav_polygons", 0)) > 0, "navigation baked (%d)" % int(rb.get("nav_polygons", 0)))
	root.remove_child(b)
	b.free()
	var ok := failures.is_empty()
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": ok, "data": {"passes": passes, "failures": failures,
			"default": ra, "options": rb}}))
		f.close()
	print("D54_HALL_API_RESULT checks=%d failures=%d" % [passes + failures.size(), failures.size()])
	quit(0 if ok else 1)
