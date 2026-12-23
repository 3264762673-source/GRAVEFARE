extends SceneTree

const Test = preload("res://tests/induction/cg_march_check.gd")
const Util = preload("res://tests/doom/check_util.gd")
const MARKER := "CG_STRIKE_RESULT"
const Sweep = preload("res://effects/cg_shore/sweep_contact.gd")
const Volley = preload("res://effects/cg_shore/crossfire.gd")

var u: RefCounted
var film: Node
var battle: Node3D
var lens: Camera3D
var fx: Node3D
var live: bool
var skin: Test.SkinProbe


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	live = DisplayServer.get_name() != "headless"
	var stage: Node
	var game: Node
	if live:
		await u.enter_main(false)
		game = u.game_root()
		game.settings.can_save = false
		for i: int in 600:
			if not game.boot_loading():
				break
			await process_frame
		u.check(not game.boot_loading(), "main entry")
		game.start_induction()
		film = game.level.get_node("Orders")
		for i: int in 600:
			if film.active and not film.preparing and film._skip_age >= film.skip_guard:
				break
			await process_frame
		u.check(film.active and not film.preparing, "live prologue")
	else:
		stage = Test.Fixture.new()
		root.add_child(stage)
		var mission := Node.new()
		mission.name = "Mission"
		stage.add_child(mission)
		film = load("res://game/induction/Orders.tscn").instantiate()
		stage.add_child(film)
		film._game = stage
	film.set_process(false)
	battle = film.get_node("RailDrama/Defence")
	lens = film.get_node("Camera")
	fx = battle.get_node("ImpactFX")
	var brute: Skeleton3D = battle._brute
	skin = Test.SkinProbe.new(brute.get_child(0), brute)
	if live:
		_surface_layers()
		if "anchors" in OS.get_cmdline_user_args():
			for m: int in [198, 230, 280, 355, 356, 357, 358, 359]:
				_sample((m + 0.5) / 30.0)
				await process_frame
				await u.screenshot("M%04d" % m)
		else:
			await _photos(game)
		_sample(11.92)
		film.skip()
		u.check(not fx.is_visible_in_tree() and game.player.camera.current, "skip returns controls")
		game.open_main_menu()
		await u.frames(4)
	else:
		_surface_layers()
		_measure()
		_continuity()
		_anchors()
		_hitch()
		stage.queue_free()
		await u.frames(3)
	u.finish(MARKER)


func _sample(t: float) -> void:
	film.elapsed = t
	if live:
		film._sample_timeline(t, false)
	else:
		film._front_frame(t, false)


func _measure() -> void:
	var out := FileAccess.open(u.out_dir.path_join("tip.csv"), FileAccess.WRITE)
	out.store_line("ms,x,y,z,u,v,error_mm,glint,sparks")
	for ms: int in [
		10960,
		11170,
		11330,
		11650,
		11810,
		11850,
		11883,
		11900,
		11909,
		11910,
		11911,
		11917,
		11950,
		11983,
		12050,
	]:
		var t := float(ms) / 1000.0
		_sample(t)
		skin.evaluate(battle)
		var tip := skin.at(3683)
		var world := battle.to_global(tip)
		var point := lens.to_local(world)
		var uv := lens.unproject_position(world) / root.get_visible_rect().size
		var error := 1000.0 * tip.distance_to(battle._blade.plane() * Sweep.CONTACT)
		out.store_line(
				"%d,%.5f,%.5f,%.5f,%.4f,%.4f,%.4f,%d,%d"
				% [
					ms,
					point.x,
					point.y,
					point.z,
					uv.x,
					uv.y,
					error,
					int(fx.get_node("Glint").visible),
					fx.get_node("Slivers").multimesh.visible_instance_count,
				]
		)
		if ms == 11910:
			u.check(error < 1.0, "blade on lens")
			u.check(
					fx.get_node("Glint").visible and not battle.get_node("Fleck").visible,
					"single contact"
			)
	out.close()


func _continuity() -> void:
	var rig: Skeleton3D = battle._brute
	var chain := Sweep.Limbs.Chain.new(rig, &"RightHand")
	var helm: MeshInstance3D = battle._rig.get_node("Helm/Head/Enamel")
	var patch: Array = helm.mesh.surface_get_arrays(0)
	var glass: PackedVector3Array = patch[Mesh.ARRAY_VERTEX]
	var map: PackedVector2Array = patch[Mesh.ARRAY_TEX_UV2]
	u.check(map[5024].x > 0.7 and glass[5024].distance_to(Sweep.EDGE) < 0.0001, "Ward lens sample")
	var frame: Transform3D = battle._blade.plane()
	var lip: Vector3 = frame * ((glass[5024] - Sweep.PUPIL) * Sweep.SCALE)
	var max_error := 0.0
	var max_step := 0.0
	var max_turn := 0.0
	var min_gap := INF
	var best_ms: int = 0
	var last := Vector3.ZERO
	var previous := Quaternion.IDENTITY
	var peaks: int = 0
	var lit := false
	var out := FileAccess.open(u.out_dir.path_join("sweep.csv"), FileAccess.WRITE)
	out.store_line("ms,tip_x,tip_y,tip_z,lip_mm,upper_mm,fore_mm,glint,metal")
	var stamps := range(10960, 11783, 20)
	stamps.append_array(range(11783, 12013))
	var surface := PackedVector3Array()
	for vertex: int in glass.size():
		if map[vertex].x > 0.7:
			surface.append(frame * ((glass[vertex] - Sweep.PUPIL) * Sweep.SCALE))
	var other := INF
	for ms: int in stamps:
		_sample(ms / 1000.0)
		skin.evaluate(battle)
		var tip := skin.at(3683)
		var gap := tip.distance_to(lip)
		if ms != 11910:
			for point: Vector3 in surface:
				other = minf(other, point.distance_to(tip))
		var arm := rig.get_bone_global_pose(chain.top)
		var elbow := rig.get_bone_global_pose(chain.hinge)
		var hand := rig.get_bone_global_pose(chain.end)
		var scale := rig.global_basis.get_scale().x
		var upper := arm.origin.distance_to(elbow.origin) * scale
		var fore := elbow.origin.distance_to(hand.origin) * scale
		var upper_rest := rig.get_bone_rest(chain.hinge).origin.length() * scale
		var fore_rest := rig.get_bone_rest(chain.end).origin.length() * scale
		max_error = maxf(max_error, maxf(absf(upper - upper_rest), absf(fore - fore_rest)))
		var wrist := hand.basis.get_rotation_quaternion()
		if ms > 11783:
			max_step = maxf(max_step, last.distance_to(tip))
			max_turn = maxf(max_turn, previous.angle_to(wrist))
		previous = wrist
		last = tip
		if gap < min_gap:
			min_gap = gap
			best_ms = ms
		var now: bool = fx.get_node("Glint").visible
		if now and not lit:
			peaks += 1
		lit = now
		if now:
			u.check(
					ms >= 11910 and fx.get_node("Glint").position.distance_to(lip) < 0.0001,
					"locked glint %d" % ms
			)
		out.store_line(
				"%d,%.6f,%.6f,%.6f,%.5f,%.4f,%.4f,%d,%d"
				% [
					ms,
					tip.x,
					tip.y,
					tip.z,
					1000 * gap,
					1000 * upper,
					1000 * fore,
					int(now),
					fx.get_node("Slivers").multimesh.visible_instance_count,
				]
		)
	out.close()
	var report := {
		"lens_samples": surface.size(),
		"other_lens_min_mm": 1000.0 * other,
		"link_error_mm": 1000 * max_error,
		"peak_tip_mm_per_ms": 1000 * max_step,
		"peak_hand_deg_per_ms": rad_to_deg(max_turn),
		"closest_ms": best_ms,
		"gap_mm": min_gap * 1000,
		"peaks": peaks,
	}
	u.data["sweep"] = report
	u.check(other > 0.001, "only touch at 11.910s")
	u.check(best_ms == 11910 and peaks == 1 and min_gap < 0.0001, "single strike")
	u.check(max_step < 0.025 and max_turn < deg_to_rad(4.0), "continuous step")
	u.check(max_error < 0.0001, "unchanged limb lengths")
	u.check(battle._poses[1].current_animation == &"attack_sweep", "original sweep clip")
	for stamp: float in [11.910, 11.917, 11.950, 8.260]:
		_sample(stamp)
		skin.evaluate(battle)
		var a := skin.at(3683)
		var camera := lens.global_transform
		var count: int = fx.get_node("Mist").multimesh.visible_instance_count
		var tail: int = fx.get_node("Slivers").multimesh.visible_instance_count
		_sample(53.683333)
		_sample(3.8)
		_sample(stamp)
		skin.evaluate(battle)
		u.check(
				a.distance_to(skin.at(3683)) < 0.0001
				and lens.global_transform.is_equal_approx(camera),
				"stable seek %.3f" % stamp
		)
		u.check(
				count == fx.get_node("Mist").multimesh.visible_instance_count
				and tail == fx.get_node("Slivers").multimesh.visible_instance_count,
				"stable particles"
		)


func _anchors() -> void:
	var out := FileAccess.open(u.out_dir.path_join("anchors.csv"), FileAccess.WRITE)
	out.store_line("ms,actor,tri,ax,ay,az,cx,cy,cz,x,y,z,distance")
	for shot: float in battle.BURSTS:
		if shot < battle.HELMET:
			continue
		_sample(shot)
		var start: Vector3 = battle.to_local(battle.get_node("SevenGun/Muzzle").global_position)
		_sample(shot + 0.046)
		var stamp := shot + 0.046
		var kick := 1.0 - smoothstep(0.036, 0.15, 0.046)
		var target: Vector3 = battle._swarm(
				stamp
		).lerp(battle._rush(stamp, kick), smoothstep(9.87, 10.35, stamp))
		var aim: Vector3 = start.direction_to(target)
		var key := roundi(shot * 1000)
		u.check(start.distance_to(Volley.FROM[key]) < 0.0001, "muzzle %d" % key)
		u.check(
				fx.get_node("Mouth").visible and battle.get_node("Firelight").light_energy > 0,
				"fire %d" % key
		)
		var best := INF
		var actor: int = -1
		var hit := Vector3.ZERO
		var triangle: int = -1
		for idx: int in battle._casts.size():
			var body: Node3D = battle._casts[idx]
			var chest := body.position + Vector3.UP
			if (
					Geometry3D.get_closest_point_to_segment(
							chest,
							start,
							start + aim * 40.0
					).distance_to(chest)
					> 1.45
			):
				continue
			var arm: Skeleton3D = body.get_node("Model/Armature/Skeleton3D")
			var index_mesh: MeshInstance3D = arm.get_child(0)
			if not index_mesh or not index_mesh.skin:
				continue
			var probe := Test.SkinProbe.new(index_mesh, arm)
			probe.evaluate(battle)
			var vertices := PackedVector3Array()
			vertices.resize(probe.points.size())
			for k: int in vertices.size():
				vertices[k] = probe.at(k)
			for i: int in range(0, probe.index.size(), 3):
				var pt: Variant = Geometry3D.ray_intersects_triangle(
						start,
						aim,
						vertices[probe.index[i]],
						vertices[probe.index[i + 1]],
						vertices[probe.index[i + 2]]
				)
				if pt != null and start.distance_to(pt) < best:
					best = start.distance_to(pt)
					hit = pt
					triangle = i
					actor = idx
		if actor == -1 and aim.y < 0.0:
			hit = _sea(start, aim, stamp)
			best = start.distance_to(hit)
		u.check((actor < 0 and aim.y > 0.0) == (key in Volley.MISS), "high miss %d" % key)
		u.check((actor < 0 and aim.y < 0.0) == (key in Volley.SURF), "water %d" % key)
		if best < INF:
			u.check(hit.distance_to(Volley.TO[key]) < 0.0002, "impact position %d" % key)
		u.check(fx.get_node("Spent").visible == (actor >= 0), "spent mark %d" % key)
		if actor >= 0:
			u.check(
					fx.get_node("Spent").position.distance_to(hit) < 0.0002,
					"skinned mark %d" % key
			)
		if key in Volley.SURF:
			u.check(fx.get_node("Mist").visible, "splash %d" % key)
		out.store_line(
				"%d,%d,%d,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f"
				% [
					roundi(shot * 1000),
					actor,
					triangle,
					start.x,
					start.y,
					start.z,
					target.x,
					target.y,
					target.z,
					hit.x,
					hit.y,
					hit.z,
					best,
				]
		)
	for burst: Vector3 in [Vector3(7.5, 6.44, -8.1), Vector3(-4.5, 9.13, -8.9)]:
		var pt := _sea(Vector3(burst.x, 3.0, burst.z), Vector3.DOWN, burst.y)
		_sample(burst.y)
		var spray: MultiMeshInstance3D = fx.get_node("Mist" if burst.x < 0.0 else "Ash")
		var origin: Vector3 = fx.battery_origin(battle.get_node("BlastLight").position)
		u.check(spray.visible and origin.distance_to(pt) < 0.0002, "battery surface")
		u.check(fx.get_node("Mist").visible == (burst.x < 0.0), "wet material")
		out.store_line("barrage,%s,%s" % [burst, pt])
	var id: int = 0
	for t: float in [6.82, 8.54, 9.56, 10.65]:
		_sample(t)
		var idx: int = [7, 7, 8, 8][id]
		id += 1
		var body: Node3D = battle._casts[idx]
		var desired := Vector3(body.position.x, 1.14, body.position.z + 0.21)
		var arm: Skeleton3D = body.get_node("Model/Armature/Skeleton3D")
		var probe := Test.SkinProbe.new(arm.get_child(0), arm)
		probe.evaluate(battle)
		var near := INF
		var hit := Vector3.ZERO
		var v: int = -1
		for k: int in probe.points.size():
			var p := probe.at(k)
			if p.distance_to(desired) < near:
				near = p.distance_to(desired)
				hit = p
				v = k
		u.check(hit.distance_to(Volley.CHIPS[roundi(t * 1000.0)]) < 0.0002, "body anchor")
		out.store_line("shard,%d,%d,%d,%s,%s" % [roundi(t * 1000.0), idx, v, desired, hit])
	out.close()


func _swell(at: Vector3, clock: float) -> float:
	var wave := sin(at.z * 1.54 - clock * 2.32 + 0.62 * sin(at.x * 0.67) + at.x * 0.23)
	var drift := sin(at.x * 0.84 - at.z * 0.88 + clock * 1.46)
	return (
			-0.028
			+ smoothstep(4.0, 18.0, -at.z)
			* (
					0.25 * wave
					+ 0.095 * drift
					+ 0.17 * pow(maxf(0.0, wave), 4.0)
					+ 0.15 * sin(at.z * 0.62 - clock * 1.08 + at.x * 0.21)
			)
	)


func _sea(start: Vector3, aim: Vector3, stamp: float) -> Vector3:
	var tide: MeshInstance3D = battle.get_node("Shore/Tideline")
	var mesh: Array = tide.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = mesh[0]
	var index: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var best := INF
	var hit := Vector3.ZERO
	for i: int in vertices.size():
		var point := vertices[i] + tide.position
		point.y = _swell(point, stamp)
		vertices[i] = point
	for i: int in range(0, index.size(), 3):
		var v0 := vertices[index[i]]
		if v0.z > 0.0 or v0.z < -43.0 or absf(v0.x) > 28.0:
			continue
		var pt: Variant = Geometry3D.ray_intersects_triangle(
				start,
				aim,
				v0,
				vertices[index[i + 1]],
				vertices[index[i + 2]]
		)
		if pt != null and start.distance_to(pt) < best:
			best = start.distance_to(pt)
			hit = pt
	return hit


func _hitch() -> void:
	# Stop the local player after its first play to detect any retrigger.
	# A short skip still lands inside the authored audio catch-up window.
	var crash: AudioStreamPlayer = battle.get_node("Crash")
	var results := PackedInt32Array()
	for times: Array in [[11.806, 11.948, 11.948, 12.04, 12.13, 11.91], [11.5, 12.5, 12.51]]:
		battle.stop()
		var heard: int = 0
		for t: float in times:
			film._front_frame(t, true)
			if crash.playing:
				heard += 1
				crash.stop()
		results.append(heard)
		u.check(battle._impact and battle._heard == battle.BURSTS.size(), "events consumed once")
	u.data["shock_plays"] = Array(results)
	u.check(results == PackedInt32Array([1, 0]), "no duplicate or late shock")
	battle.stop()
	u.check(not battle._impact and not battle.visible and not crash.playing, "stop clears hit")
	for layer: Node3D in fx.get_children():
		u.check(not layer.visible, "pooled layer off")


func _surface_layers() -> void:
	var receipts := []
	# _barrage stores the shell stamp in single-precision Vector3.y.
	for time: float in [Vector3(7.5, 6.44, -8.1).y, 7.586, Vector3(-4.5, 9.13, -8.9).y, 11.91]:
		_sample(time - 0.001)
		var name := "Ash" if time < 7.0 else ("Slivers" if time > 11.0 else "Mist")
		u.check(not fx.get_node(name).visible, "no early splash %.3f" % time)
		_sample(time)
		var node: MultiMeshInstance3D = fx.get_node(name)
		var expected: Vector3 = fx.battery_origin(battle.get_node("BlastLight").position)
		if time == 7.586:
			expected = Volley.TO[7540]
		if time == 11.91:
			expected = battle._blade.plane() * Sweep.CONTACT
		u.check(
				node.visible and node.multimesh.visible_instance_count > 0,
				"batch active %.3f" % time
		)
		# Godot's dummy rasterizer returns identity for every transform.
		# Read the real renderer's buffers in the paired live route.
		if live:
			var emitted := node.multimesh.get_instance_transform(0).origin
			receipts.append([time, str(emitted), expected.distance_to(emitted) * 1000.0])
			u.check(expected.distance_to(emitted) < 0.0002, "GPU anchor %.3f" % time)
	if live:
		u.data["emitters_mm"] = receipts


func _photos(game: Node) -> void:
	var rid := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var metrics := FileAccess.open(u.out_dir.path_join("film.csv"), FileAccess.WRITE)
	metrics.store_line("m,gpu_ms,calls,drops,metal,ash,black,u,v")
	var settings: Node = game.settings
	var flash: float = settings.flash_strength
	var move: float = settings.camera_strength
	var hud: Control = film.get_node("HudLayer/Film")
	settings.flash_strength = 1.0
	settings.camera_strength = 1.0
	for m: int in [
		93,
		165,
		166,
		193,
		198,
		226,
		227,
		230,
		234,
		246,
		248,
		252,
		257,
		269,
		276,
		280,
		283,
		289,
		319,
		327,
		328,
		329,
		330,
		331,
		335,
		339,
		350,
		354,
		355,
		356,
		357,
		358,
		359,
		360,
		363,
		370,
		383,
		400,
		414,
		454,
		462,
		1610,
	]:
		_sample((m + 0.5) / 30.0)
		await process_frame
		await u.screenshot("M%04d" % m)
		skin.evaluate(battle)
		var uv := (
				lens.unproject_position(battle.to_global(skin.at(3683)))
				/ root.get_visible_rect().size
		)
		var shutter: float = hud.get_node("Shutter").color.a
		metrics.store_line(
				"%d,%.4f,%d,%d,%d,%d,%.5f,%.5f,%.5f"
				% [
					m,
					RenderingServer.viewport_get_measured_render_time_gpu(rid),
					RenderingServer.get_rendering_info(
							RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
					),
					fx.get_node("Mist").multimesh.visible_instance_count,
					fx.get_node("Slivers").multimesh.visible_instance_count,
					fx.get_node("Ash").multimesh.visible_instance_count,
					shutter,
					uv.x,
					uv.y,
				]
		)
		u.check(lens.current, "orders camera M%d" % m)
		u.check(fx.get_node("Glint").visible == (m == 357), "contact timing M%d" % m)
		if m >= 357:
			u.check(
					not fx.get_node("Mouth").visible
					and not fx.get_node("Spent").visible
					and not battle.get_node("Fleck").visible
					and battle.get_node("Firelight").light_energy == 0.0,
					"no residual M%d" % m
			)
		if m in [383, 400, 414]:
			u.check(shutter == 1.0, "black M%d" % m)
		if m in [198, 230, 248, 257, 276, 280, 335, 356, 357, 358]:
			var before := lens.global_transform
			fx.hide()
			await u.screenshot("noFX%04d" % m)
			fx.show()
			u.check(before.is_equal_approx(lens.global_transform), "paired lens")
		if m in [355, 356, 357, 358, 359, 462]:
			hud.get_node("Visor").hide()
			await u.screenshot("clean%04d" % m)
			hud.get_node("Visor").show()
	metrics.close()
	_sample(11.916666667)
	await process_frame
	await u.screenshot("seek0357")
	u.check(fx.get_node("Glint").visible, "return seek")
	u.check(game.settings == fx._settings, "game settings source")
	for mode: String in ["normal", "dim", "half", "still"]:
		settings.flash_strength = 0.0 if mode == "dim" else (0.5 if mode == "half" else 1.0)
		settings.camera_strength = 0.0 if mode == "still" else 1.0
		for stamp: int in [11817, 11910, 11917, 12050]:
			_sample(stamp / 1000.0)
			await process_frame
			await u.screenshot("%s%d" % [mode, stamp])
			u.check(is_equal_approx(settings.flash_strength, fx.gain), "applied gain")
			if mode == "still":
				u.check(not fx.get_node("Slivers").visible, "less motion")
			if mode == "dim":
				u.check(
						not fx.get_node("Glint").visible and not fx.get_node("Mouth").visible,
						"no flash"
				)
	for index: int in [0, 1]:
		settings.flash_strength = float(index)
		settings.camera_strength = float(index)
		_sample(9.29)
		await process_frame
		await u.screenshot("battery%d" % index)
		u.check(fx.get_node("Mist").visible == (index == 1), "battery detail")
		u.check((battle.get_node("BlastLight").light_energy > 0.0) == (index == 1), "battery light")
	settings.flash_strength = flash
	settings.camera_strength = move
	for stamp: int in [10960, 11700, 11850, 11910, 11950]:
		_sample(stamp / 1000.0)
		hud.hide()
		lens.fov = 43.0
		lens.look_at_from_position(
				battle.to_global(Vector3(-3.4, 1.8, 0.2)),
				battle.to_global(Vector3(0, 1.55, -0.9))
		)
		await u.screenshot("side%d" % stamp)
	hud.show()
