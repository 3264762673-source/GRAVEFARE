extends SceneTree
## D40-WINGFIX check: the winged xeno's real split body (V2-WINGED Body / WingL / WingR) and the
## witch's backward-fall `executed` clip. Rendered (screenshots):
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_wingfix_check.gd --label D40-WINGFIX --resolution 1280x720
## Prints V2_WINGFIX_RESULT checks=N failures=M; screenshots and result.json go to $CHECK_OUT.

const WINGED_WRAPPER := "res://assets/models/V2-WINGED/V2-WINGED.tscn"
const WINGED_MODEL := "res://game/v2/enemies/XenoWingedModel.tscn"
const WINGED_ENEMY := "res://game/v2/enemies/XenoWinged.tscn"
const WINGED_CORPSE := "res://game/v2/enemies/XenoWingedCorpse.tscn"
const WITCH_WRAPPER := "res://assets/models/V2-WITCH/V2-WITCH.tscn"
const WITCH_ENEMY := "res://game/v2/enemies/XenoWitch.tscn"
const PARTS := "res://assets/models/V2-WINGED/parts/"

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}
var _out: String = OS.get_environment("CHECK_OUT")
var _cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	_stage()
	_check_structure()
	await _check_winged()
	await _check_witch()
	_check_export()
	_finish()


## Neutral fixture: floor, sun, sky-less ambient, one camera.
func _stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.16, 0.15, 0.17)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.5, 0.5)
	env.environment.ambient_light_energy = 0.8
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.light_energy = 1.4
	root.add_child(sun)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	floor.mesh = plane
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.3, 0.29, 0.28)
	floor.material_override = fm
	root.add_child(floor)
	_cam = Camera3D.new()
	_cam.fov = 50.0
	root.add_child(_cam)
	_cam.current = true


func _shot(file: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(_out.path_join(file))


func _look(from: Vector3, at: Vector3) -> void:
	_cam.global_position = from
	_cam.look_at(at, Vector3.UP)


# ------------------------------------------------------------------ winged


func _check_structure() -> void:
	var enemy: Node = (load(WINGED_ENEMY) as PackedScene).instantiate()
	var model: Node = enemy.get_node_or_null(^"Model")
	_expect(
			model != null and model.has_method(&"set_flight") and model.has_method(&"wing_angle"),
			"XenoWinged Model keeps set_flight() / wing_angle()"
	)
	for part: String in ["Body", "WingL/Flap/Mesh", "WingR/Flap/Mesh"]:
		var mi := (
				enemy.get_node_or_null(
						NodePath("Model/Pose/V2Winged/Model/" + part)
				) as MeshInstance3D
		)
		_expect(
				mi != null and mi.mesh != null and mi.mesh.resource_path.begins_with(PARTS),
				"XenoWinged uses the real %s mesh" % part
		)
	_expect(
			enemy.get_node_or_null(^"Model/Xeno") == null
			and enemy.get_node_or_null(^"Model/WingL/Pivot") == null,
			"stand-in V2-XENO body and prism wings are gone"
	)
	_expect(
			enemy.get_node_or_null(^"Body") is CollisionShape3D
			and enemy.get_node_or_null(^"HeadHitbox") != null,
			"enemy collision and hitboxes unchanged"
	)
	enemy.free()
	var corpse: Node = (load(WINGED_CORPSE) as PackedScene).instantiate()
	_expect(
			corpse.get_node_or_null(^"Model/Pose/V2Winged/Model/Body") != null,
			"corpse shows the real body"
	)
	corpse.free()


func _aabb_of(node: Node3D, rel: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for n: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var b: AABB = (rel.global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## Hinge-ring vertices of a wing (mesh-local x <= 0: inside the body's straddling skin).
func _ring(mi: MeshInstance3D) -> PackedVector3Array:
	var v: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var out := PackedVector3Array()
	for p: Vector3 in v:
		if p.x <= 0.0005:
			out.append(p)
	return out


func _ring_world(mi: MeshInstance3D, ring: PackedVector3Array, rel: Node3D) -> PackedVector3Array:
	var xf: Transform3D = rel.global_transform.affine_inverse() * mi.global_transform
	var out := PackedVector3Array()
	for p: Vector3 in ring:
		out.append(xf * p)
	return out


func _check_winged() -> void:
	var wrapper: Node3D = (load(WINGED_WRAPPER) as PackedScene).instantiate()
	root.add_child(wrapper)
	await _frames(1)
	var rest := _aabb_of(wrapper, wrapper)
	_data["winged_rest_aabb"] = [rest.position, rest.size]
	_expect(rest.size.x >= 2.2 and rest.size.x <= 2.6, "wingspan 2.2-2.6 m (%.2f)" % rest.size.x)
	_expect(
			rest.size.z > 1.4 and rest.size.z < 2.2,
			"body length about 1.6-1.8 m (%.2f)" % rest.size.z
	)
	wrapper.queue_free()
	var model: Node3D = (load(WINGED_MODEL) as PackedScene).instantiate()
	model.position = Vector3(0, 2.2, 0)
	root.add_child(model)
	await _frames(1)
	var wl := model.get_node(^"Pose/V2Winged/Model/WingL/Flap/Mesh") as MeshInstance3D
	var wr := model.get_node(^"Pose/V2Winged/Model/WingR/Flap/Mesh") as MeshInstance3D
	var ring_l := _ring(wl)
	var ring_r := _ring(wr)
	_expect(
			ring_l.size() >= 6 and ring_r.size() >= 6,
			"both wings have a hinge ring (%d/%d)" % [ring_l.size(), ring_r.size()]
	)
	# Rest reference: flaps zeroed, body level.
	model.set_process(false)
	for flap: Node3D in [wl.get_parent(), wr.get_parent()]:
		flap.rotation = Vector3.ZERO
	(model.get_node(^"Pose") as Node3D).rotation = Vector3.ZERO
	await _frames(1)
	var ring_l0 := _ring_world(wl, ring_l, model.get_node(^"Pose") as Node3D)
	var ring_r0 := _ring_world(wr, ring_r, model.get_node(^"Pose") as Node3D)
	model.set_process(true)
	var stats := {}
	var worst_drift := 0.0
	var worst_size := Vector3.ZERO
	for mode: StringName in [&"glide", &"hover", &"dive", &"ground"]:
		model.call(&"set_flight", mode)
		await _frames(30)
		var lo := INF
		var hi := -INF
		for i in 45:
			await process_frame
			var a := float(model.call(&"wing_angle"))
			lo = minf(lo, a)
			hi = maxf(hi, a)
			var box := _aabb_of(model, model)
			(
					worst_size
			) = Vector3(
					maxf(worst_size.x, box.size.x),
					maxf(worst_size.y, box.size.y),
					maxf(worst_size.z, box.size.z)
			)
			var pose := model.get_node(^"Pose") as Node3D
			var now_l := _ring_world(wl, ring_l, pose)
			var now_r := _ring_world(wr, ring_r, pose)
			for j in ring_l.size():
				worst_drift = maxf(worst_drift, now_l[j].distance_to(ring_l0[j]))
			for j in ring_r.size():
				worst_drift = maxf(worst_drift, now_r[j].distance_to(ring_r0[j]))
		(
				stats[mode]
		) = [
			snappedf(lo, 0.001),
			snappedf(hi, 0.001),
			snappedf(float(model.call(&"wing_sweep")), 0.001),
		]
		var at: Vector3 = model.global_position
		match mode:
			&"glide":
				_look(at + Vector3(2.6, 1.2, -3.0), at)
				await _shot("winged_circle.png")
			&"dive":
				_look(at + Vector3(3.2, 0.6, -1.2), at)
				await _shot("winged_dive.png")
	_data["winged_pose_stats"] = stats
	_data["winged_max_aabb"] = worst_size
	_data["winged_max_hinge_drift_m"] = snappedf(worst_drift, 0.0001)
	var g: Array = stats[&"glide"]
	var h: Array = stats[&"hover"]
	var d: Array = stats[&"dive"]
	var gr: Array = stats[&"ground"]
	_expect(
			float(g[1]) - float(g[0]) > 0.3,
			"glide flaps (range %.2f)" % (float(g[1]) - float(g[0]))
	)
	_expect(
			float(h[1]) - float(h[0]) > float(g[1]) - float(g[0]) + 0.1,
			"hover flaps wider than glide"
	)
	_expect(
			absf(float(d[1]) - float(d[0])) < 0.02 and float(d[2]) > 0.4,
			"dive holds the wings swept back (%s)" % str(d)
	)
	_expect(
			absf(float(gr[1]) - float(gr[0])) < 0.02 and float(gr[0]) > 0.3,
			"ground folds the wings down (%s)" % str(gr)
	)
	_expect(absf(float(d[0]) - float(gr[0])) > 0.5, "dive and ground wing angles differ")
	_expect(
			worst_size.x < 2.7 and worst_size.y < 2.0 and worst_size.z < 2.4,
			"flapping bounding box stays bounded (%s)" % str(worst_size)
	)
	_expect(
			worst_drift < 0.07,
			"wing roots stay attached while flapping (max drift %.3f m)" % worst_drift
	)
	model.queue_free()
	# Grounded: the corpse on the floor (folded wings).
	var corpse: Node3D = (load(WINGED_CORPSE) as PackedScene).instantiate()
	corpse.set(&"freeze", true)
	corpse.position = Vector3(0, 0.05, 0)
	root.add_child(corpse)
	await _frames(4)
	var cbox := _aabb_of(corpse, corpse)
	_data["corpse_aabb"] = [cbox.position, cbox.size]
	# The corpse rests on its box (bottom y = 0.125): the mesh may sink a little, not float or bury.
	_expect(
			cbox.position.y > 0.0 and cbox.position.y < 0.3,
			"corpse lies on the floor (bottom %.2f, box 0.125)" % cbox.position.y
	)
	_look(Vector3(2.4, 1.5, -2.4), Vector3(0, 0.3, 0))
	await _shot("winged_ground.png")
	corpse.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ witch


func _check_witch() -> void:
	var lib: AnimationLibrary = (
			load("res://assets/models/V2-WITCH/v2_witch_anims.tres") as AnimationLibrary
	)
	var ex: Animation = lib.get_animation(&"executed") if lib.has_animation(&"executed") else null
	_expect(ex != null, "witch executed clip exists")
	if ex == null:
		return
	_expect(
			absf(ex.length - 1.2) < 0.06 and ex.loop_mode == Animation.LOOP_NONE,
			"executed about 1.2 s, one-shot (%.2f)" % ex.length
	)
	_expect(lib.has_animation(&"death_down"), "death_down tail exists")
	var witch: Node3D = (load(WITCH_WRAPPER) as PackedScene).instantiate()
	root.add_child(witch)
	(witch.get_node(^"Hover") as Node3D).position.y = 0.0
	var ap := witch.get_node(^"AnimationPlayer") as AnimationPlayer
	var sk := witch.find_child("Skeleton3D", true, false) as Skeleton3D
	var hips := sk.find_bone("Hips")
	var head := sk.find_bone("Head")
	ap.play(&"kneel")
	ap.seek(ap.current_animation_length, true)
	var kneel_hips: Vector3 = (sk.global_transform * sk.get_bone_global_pose(hips)).origin
	ap.play(&"executed", 0.0)
	var samples := []
	var hips0 := Vector3.ZERO
	var head0 := Vector3.ZERO
	for t: float in [0.0, 0.28, 0.6, 0.9, 1.2]:
		ap.seek(t, true)
		var hp: Vector3 = (sk.global_transform * sk.get_bone_global_pose(hips)).origin
		var hd: Vector3 = (sk.global_transform * sk.get_bone_global_pose(head)).origin
		if t == 0.0:
			hips0 = hp
			head0 = hd
		samples.append([t, snappedf(hp.y, 0.001), snappedf(hd.y, 0.001), snappedf(hd.z, 0.001)])
		if is_equal_approx(t, 0.28) or is_equal_approx(t, 1.2):
			_look(
					witch.global_position + Vector3(-2.8, 1.6, -2.8),
					witch.global_position + Vector3(0, 0.6, 0)
			)
			await _shot("witch_executed_contact.png" if t < 1.0 else "witch_executed_down.png")
	_data["witch_executed_samples"] = samples
	var hips_end: float = float(samples[samples.size() - 1][1])
	var head_end_y: float = float(samples[samples.size() - 1][2])
	var head_end_z: float = float(samples[samples.size() - 1][3])
	_expect(
			kneel_hips.distance_to(hips0) < 0.05,
			"executed starts from the kneel pose (%.3f m)" % kneel_hips.distance_to(hips0)
	)
	_expect(
			hips0.y - hips_end > 0.25,
			"root (hips) drops: she falls (%.2f -> %.2f)" % [hips0.y, hips_end]
	)
	_expect(
			head0.y - head_end_y > 0.6,
			"head goes down to the floor (%.2f -> %.2f)" % [head0.y, head_end_y]
	)
	_expect(
			head_end_z - head0.z > 0.4,
			"the fall is backwards (+Z, wrapper faces -Z): head z %.2f -> %.2f"
			% [head0.z, head_end_z]
	)
	witch.queue_free()
	# The game's witch plays it at the FinisherStage contact.
	var enemy: Node3D = (load(WITCH_ENEMY) as PackedScene).instantiate()
	enemy.position = Vector3(6, 0, 6)
	root.add_child(enemy)
	await _frames(2)
	enemy.call(&"play_finisher_reaction")
	var eap := enemy.get_node(^"Model/AnimationPlayer") as AnimationPlayer
	_expect(
			eap != null and eap.current_animation == &"executed",
			"xeno_witch plays executed at the contact (%s)"
			% (eap.current_animation if eap != null else "none")
	)
	enemy.set_physics_process(false)
	enemy.queue_free()
	await _frames(2)


func _check_export() -> void:
	var cfg := FileAccess.get_file_as_string("res://export_presets.cfg")
	_expect(not cfg.contains("V2-WINGED"), "export presets no longer exclude V2-WINGED")
	_expect(
			cfg.count("assets/models/*/candidates/*") == 3,
			"candidates/ still excluded in all three presets"
	)
	var res := FileAccess.get_file_as_string("res://tools/server_resources.json")
	_expect(not res.contains("V2-WINGED"), "server_resources.json no longer lists V2-WINGED")


func _finish() -> void:
	var ok := _failures.is_empty()
	_data["failures"] = _failures
	print("V2_WINGFIX ", JSON.stringify(_data))
	print("V2_WINGFIX_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f: String in _failures:
		print("  FAIL: ", f)
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({ "ok": ok, "data": _data }))
			file.close()
	quit(0 if ok else 1)
