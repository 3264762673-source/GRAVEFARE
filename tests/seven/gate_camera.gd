extends "res://tests/seven/keeper.gd"
## Repeat the East Tower Guard's first execution through the real touch
## path. Only the starting positions and clip selection are fixtures.
## gate=wall|lintel|cross|yard selects one take. shots=on saves key poses.
## orientation=on changes aspect mid-shot and turns upright during the lift.
## variant=all plays every clip once at one location (wall by default).

const RIG := "Actor/Marine/Model/Armature/Skeleton3D/"
const SPARK := "res://game/v2/combat/DefenceSpark.tscn"
const BURST := "res://effects/v2_defence/ParryBurst.tscn"
const CLIPS: Array[String] = [
	"cinematic",
	"stomp",
	"combo",
	"hammer",
	"sweep",
	"hook",
	"leap",
]
const EXTREMITIES: Array[StringName] = [&"LeftHand", &"RightHand", &"LeftFoot", &"RightFoot"]
const TAKES := {
	"wall": [Vector3(25.8, 0, -5.8), Vector3(27.1, 0, -6.0)],
	"lintel": [Vector3(22.1, 0, -6.2), Vector3(23.8, 0, -6.0)],
	"cross": [Vector3(25.8, 0, -7.4), Vector3(25.9, 0, -5.5)],
	"yard": [Vector3(18.4, 0, -6.4), Vector3(20.5, 0, -6.2)],
}

var _draw: bool
var _photos: bool
var _takes: Dictionary = {}
var _burst: Node3D
var _rotate_view: bool
var _variant: StringName = &"finisher_cinematic"
var _all_clips: bool
var _trim := TriangleMesh.new()
var _guard_segment: StringName = &"lever"


func _run() -> void:
	await _exercise(5, TAKES, "GATE_CAMERA_RESULT")


func _exercise(station: int, positions: Dictionary, marker: String) -> void:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	if await _arrive(station):
		u.data["chapter"] = game.field_chapter()
		_draw = DisplayServer.get_name() != "headless"
		_photos = _draw and _arg("shots", "off") == "on"
		_rotate_view = _arg("orientation", "off") == "on"
		var events: Node = root.get_node("CombatEvents")
		events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
		events.execution_started.connect(func(_foe: Node3D) -> void: _executions += 1)
		level.child_entered_tree.connect(_fix_clip)
		node_added.connect(_watch_burst)
		await _scan_room()
		await _replay(positions)
		u.check(_shots == 0 and _executions == _takes.size(), "execution without a stray shot")
		u.data["takes"] = _takes
		level.child_entered_tree.disconnect(_fix_clip)
		node_added.disconnect(_watch_burst)
		game.open_main_menu()
		await u.frames(4)
	u.finish(marker)


func _scan_room() -> void:
	mission._arm_east_wave()
	var shutter: Node3D = level.get_node("Gates/GateE/Shutter")
	for i in 300:
		if shutter.is_open():
			break
		await process_frame
	u.check(shutter.is_open(), "east shutter clear")
	# The roof has no collider. Include its actual underside and the
	# castings that extend beyond the simple wall shapes in every ray.
	var faces := PackedVector3Array()
	for part: String in ["Roof", "WallN", "WallS", "WallE"]:
		var mesh: MeshInstance3D = level.get_node("Gates/Alcove%s_-6" % part)
		faces.append_array(mesh.global_transform * mesh.mesh.get_faces())
	u.check(_trim.create_from_faces(faces), "east room visual surfaces")


func _replay(positions: Dictionary) -> void:
	var chosen: String = _arg("variant", "cinematic").trim_prefix("finisher_")
	_all_clips = chosen == "all"
	var gate: String = _arg("gate", String(positions.keys()[0]) if _all_clips else "all")
	var count: int = (
			(positions.size() if gate == "all" else 1)
			* (CLIPS.size() if _all_clips else 1)
	)
	for clip: String in CLIPS:
		if not _all_clips and clip != chosen:
			continue
		_variant = StringName("finisher_" + clip)
		for place: String in positions:
			if gate != "all" and gate != place:
				continue
			var tag: String = place + "_" + clip if _all_clips else place
			await _take(tag, positions[place][0], positions[place][1])
			if not await _recover(tag):
				return
	u.check(_takes.size() == count, "all requested takes")


func _fix_clip(node: Node) -> void:
	# FpsPlayer calls play() immediately after add_child(). Keep the same
	# animation for all angles without reseeding or clearing the shared bag.
	if node == player._execution_stage:
		var variants: Array[StringName] = [_variant]
		node.set(&"finisher_variants", variants)


func _next_pose() -> void:
	if _draw:
		await RenderingServer.frame_post_draw
	else:
		await process_frame


func _watch_burst(node: Node) -> void:
	# The director replaces the basic stage child with a world-space burst
	# before drawing. Read its final transform after the deferred swap.
	if node.scene_file_path == BURST and is_instance_valid(player._execution_stage):
		_burst = node as Node3D


func _take(tag: String, start: Vector3, end: Vector3) -> void:
	player.global_position = start
	player.velocity = Vector3.ZERO
	await u.frames(5)
	var guard: Node3D = mission._spawn_enemy(end, &"elite", _guard_segment, false)
	_face(guard.aim_point())
	guard.on_perfect_dodged(player)
	await u.frames(5)
	u.check(player.global_position.distance_to(start) < 0.15, tag + " staged on walkable floor")
	u.check(pad._execute and player.find_execution_target() == guard, tag + " fire becomes execute")
	var fire: Vector2 = _point(&"fire")
	_tap(1, fire, true)
	for frame in 12:
		await _next_pose()
		if is_instance_valid(player._execution_stage):
			break
	_tap(1, fire, false)
	var stage: Node3D = player._execution_stage
	u.check(is_instance_valid(stage) and stage.active, tag + " camera started")
	if not is_instance_valid(stage) or not stage.active:
		return
	u.check(stage.selected_variant() == _variant, tag + " selected " + String(_variant))
	var t := Take.new()
	t.tag = tag
	t.hero = stage.get_node(RIG.trim_suffix("/"))
	t.helm = stage.get_node(RIG + "Helm/Head/Enamel")
	t.plate = stage.get_node(RIG + "Plate")
	t.mask = guard.get_node("Model/PressureMask/Valve")
	t.mantle = guard.get_node("Model/MantleAnchor")
	t.shell = t.mantle.get_node("Mantle")
	t.vertices = t.shell.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	t.rig = guard.get_node("Model/Model/Armature/Skeleton3D")
	t.blade = stage.get_node(RIG + "SwordAttach/Grip/Chainsword")
	var original: Vector2i = root.size
	for frame in 480:
		if not is_instance_valid(stage) or not stage.active:
			break
		_measure(stage, t)
		if _rotate_view:
			if t.changed == 0 and stage.elapsed >= 0.16:
				t.changed += 1
				root.size = Vector2i(844, 390) if original.x == 640 else Vector2i(640, 360)
			elif t.changed == 1 and t.hits == 1 and stage.elapsed >= 0.64:
				t.changed += 1
				await _upright(stage, t)
			elif t.changed == 2 and t.hits == 2:
				t.changed += 1
				root.size = original
		await _next_pose()
	if _rotate_view:
		u.check(t.changed == 3 and root.size == original, tag + " restore the original aspect")
		u.check(not intent.fire and pad._contacts.is_empty(), tag + " no retained fire")
		root.size = original
	_review(t)
	u.check(not player.locked and player.camera.current and pad.visible, tag + " helmet and input")


func _upright(stage: Node3D, t: Take) -> void:
	var at: Vector2 = _point(&"fire")
	_tap(7, at, true)
	u.check(pad._contacts.has(7), t.tag + " finger held before rotation")
	root.size = Vector2i(390, 844)
	for i in 6:
		await _next_pose()
		if paused:
			break
	var cover: Control = film.get_node("HudLayer/Turn")
	u.check(paused and cover.visible and not pad.visible, t.tag + " portrait covers the shot")
	u.check(pad._contacts.is_empty(), t.tag + " portrait releases the finger")
	_save_pose(t, "portrait")
	if is_instance_valid(stage) and paused:
		var clock: float = stage.elapsed
		var clip: float = stage.clip_time
		var pose: Transform3D = t.plate.global_transform
		var guard: Transform3D = t.mask.global_transform
		for i in 6:
			await _next_pose()
		u.check(stage.elapsed == clock and stage.clip_time == clip, t.tag + " stage clock held")
		u.check(
				pose.is_equal_approx(t.plate.global_transform)
				and guard.is_equal_approx(t.mask.global_transform),
				t.tag + " both performers held"
		)
		u.check(stage.contacts == 1 and stage.camera.current, t.tag + " no extra strike")
	root.size = Vector2i(1024, 768)
	for i in 8:
		await _next_pose()
		if not paused:
			break
	_tap(7, at, false)
	u.check(not paused and not cover.visible and pad.visible, t.tag + " tablet resumes")
	u.check(
			is_instance_valid(stage) and stage.camera.current and stage.contacts == 1,
			t.tag + " resume inside same beat"
	)
	_save_pose(t, "tablet")


func _recover(tag: String) -> bool:
	# A final kill can start a separate time effect on the deferred queue.
	# Require a stable clock before the next take. Never reset it in a test.
	var deadline := create_timer(1.2, true, false, true)
	var samples: Array = []
	var last: float = -1.0
	var stable: int = 0
	for frame in 480:
		await process_frame
		var rate: float = Engine.time_scale
		if not is_equal_approx(rate, last):
			samples.append([frame, rate])
			last = rate
		stable = stable + 1 if is_equal_approx(rate, 1.0) else 0
		if stable >= 5 or deadline.time_left <= 0.0:
			break
	if _takes.has(tag):
		_takes[tag]["recovery_frame_rate"] = samples
		var feel: Node = get_first_node_in_group(&"v2_feel")
		if feel != null:
			_takes[tag]["last_time_effect"] = feel.last_time_effect.duplicate()
	u.check(stable >= 5, tag + " autonomous real-time recovery")
	return stable >= 5


func _centre(mesh: MeshInstance3D) -> Vector3:
	return mesh.to_global(mesh.get_aabb().get_center())


func _margin(eye: Camera3D, at: Vector3, bars: float) -> float:
	if eye.is_position_behind(at):
		return -1.0
	var uv: Vector2 = eye.unproject_position(at) / eye.get_viewport().get_visible_rect().size
	return minf(minf(uv.x, 1.0 - uv.x), minf(uv.y, 1.0 - uv.y) - bars)


func _shoulder(t: Take, eye: Camera3D) -> Vector3:
	# Perspective can put a nearer rivet above the highest world-space tip.
	var to_eye: Transform3D = eye.global_transform.affine_inverse() * t.shell.global_transform
	var peak: Vector3 = t.vertices[0]
	var slope: float = -INF
	for point: Vector3 in t.vertices:
		var local: Vector3 = to_eye * point
		var ratio: float = local.y / maxf(0.01, -local.z)
		if ratio > slope:
			slope = ratio
			peak = point
	return t.shell.to_global(peak)


func _measure(stage: Node3D, t: Take) -> void:
	var eye: Camera3D = stage.camera
	var clock: float = stage.elapsed
	var bars: float = stage.top_bar.anchor_bottom
	var shown: bool = stage.actor.visible
	var helm: Vector3 = _centre(t.helm)
	var plate: Vector3 = t.plate.global_position
	var margin: float = _margin(eye, helm, bars)
	var near: float = eye.global_position.distance_to(plate)
	t.frames += 1
	if not is_equal_approx(t.rate, Engine.time_scale):
		t.rate = Engine.time_scale
		t.scales.append([t.frames, clock, t.rate])
	if shown:
		if not t.shown:
			t.reveals += 1
			t.entry = [clock, near, margin]
			_save_pose(t, "in")
		t.last = [clock, near, margin]
		t.closest = minf(t.closest, near)
		if margin < t.headroom:
			t.headroom = margin
			t.tight_helm = [clock, near, str(helm)]
		if clock >= stage.push_start + 0.09:
			_save_pose(t, "return")
	elif t.shown:
		t.exits += 1
		t.handoff = t.last
		_save_pose(t, "handoff")
	t.shown = shown
	# A clear ray from the helmet to the destination alone misses corners
	# swept by the retreat and return. Sample the actual travel as well.
	var pos: Vector3 = eye.global_position
	# Compare the last sampled camera with the live helmet, not the cached
	# start. Leave room for the fraction of the last tick still outstanding.
	if clock >= stage.push_start:
		var fp: Camera3D = player.camera
		var left: float = maxf(0.0, stage.duration - clock)
		var offset: float = pos.distance_to(fp.global_position)
		var turn: float = rad_to_deg(eye.global_basis.z.angle_to(fp.global_basis.z))
		t.returning = [left, offset, turn]
		t.settled = left < 0.095 and offset < 0.15 + 5.0 * left and turn < 2.5 + 80.0 * left
	if t.previous.is_finite() and t.previous.distance_to(pos) > 0.001:
		_trace(t, eye, "travel", t.previous, pos)
	t.previous = pos
	# Some clips land their second hit after the original dolly cue.
	if clock >= stage.pull_time and (clock < stage.push_start or t.hits < 2):
		t.hold += 1
		t.hidden += int(not shown or not eye.current)
		_trace(t, eye, "actor", pos, plate)
		_trace(t, eye, "helmet", pos, helm)
		_trace(t, eye, "enemy", pos, t.mantle.global_position)
		var visor: Vector3 = _centre(t.mask)
		var shoulder: Vector3 = _shoulder(t, eye)
		var anchor: Vector3 = stage.target.global_position
		var forward: Vector3 = player.global_position.direction_to(anchor)
		t.overhang = maxf(t.overhang, forward.dot(visor - anchor))
		t.height = maxf(t.height, shoulder.y - anchor.y)
		_trace(t, eye, "visor", pos, visor)
		_trace(t, eye, "tip", pos, shoulder)
		var face: float = _margin(eye, visor, bars)
		var chest: float = _margin(eye, t.mantle.global_position, bars)
		var peak: float = _margin(eye, shoulder, bars)
		if peak < t.edge:
			t.edge = peak
			t.apex = clock
		var room: float = minf(face, chest)
		if room < t.clearance:
			t.clearance = room
			t.tightest = [clock, face, chest]
		if t.hits == 1 and clock - t.first >= 0.13:
			_save_pose(t, "lift")
	if stage.contacts > t.hits:
		t.hits = stage.contacts
		if t.hits == 1:
			t.first = clock
		else:
			_save_pose(t, "strike")
		_contact(stage, t)


func _trace(t: Take, eye: Camera3D, path: String, start: Vector3, end: Vector3) -> void:
	var query := PhysicsRayQueryParameters3D.create(start, end, 1)
	query.hit_from_inside = true
	var hit: Dictionary = eye.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() and _trim.intersect_segment(start, end).is_empty():
		return
	if path == "tip":
		t.tip_hidden += 1
	else:
		t.blocked += 1
	if not t.obstructions.has(path):
		var surface: String = "trim" if hit.is_empty() else str(hit.collider.get_path())
		t.obstructions[path] = [t.frames, surface, str(start), str(end)]


func _save_pose(t: Take, phase: String) -> void:
	if not _photos or t.photos.has(phase):
		return
	t.photos.append(phase)
	var path: String = u.out_dir.path_join("%s_%s.png" % [t.tag, phase])
	u.check(root.get_texture().get_image().save_png(path) == OK, "save " + phase)


func _contact(stage: Node3D, t: Take) -> void:
	# Inspect the emitted scene as well as the optional contact telemetry.
	# On the older stage the scene is the only measurement available.
	var spark: Vector3 = Vector3.INF
	if is_instance_valid(_burst):
		spark = _burst.global_position
	_burst = null
	for child: Node in stage.get_children():
		if child.scene_file_path == SPARK and not child.is_queued_for_deletion():
			spark = (child as Node3D).global_position
	var recorded: Variant = stage.get(&"last_spark")
	var reported: float = -1.0
	if recorded is Vector3:
		reported = stage.get(&"spark_gap")
		if spark.is_finite():
			t.consistent = t.consistent and spark.distance_to(recorded) < 0.05
		else:
			t.consistent = t.consistent and not recorded.is_finite()
	var root_edge: Vector3 = t.blade.get_node("BladeEdge").global_position
	var tip: Vector3 = t.blade.get_node("Muzzle").global_position
	var closest: float = INF
	var victim: float = INF
	var limbs: Dictionary[StringName, Vector3] = {}
	for part: StringName in EXTREMITIES:
		var id: int = t.hero.find_bone(part)
		if id >= 0:
			limbs[part] = t.hero.to_global(t.hero.get_bone_global_pose(id).origin)
	var limb_gap: float = INF
	var limb_at: float = INF
	var struck_by := "blade"
	# Bone positions account for the airborne victim. The static aim point
	# can stay more than one body length below the shoulders on hit two.
	for i in t.rig.get_bone_count():
		var bone: Vector3 = t.rig.to_global(t.rig.get_bone_global_pose(i).origin)
		var edge := Geometry3D.get_closest_point_to_segment(bone, root_edge, tip)
		closest = minf(closest, edge.distance_to(bone))
		for joint: StringName in limbs:
			var gap: float = bone.distance_to(limbs[joint])
			if gap < limb_gap:
				limb_gap = gap
				struck_by = String(joint)
				if spark.is_finite():
					limb_at = spark.distance_to(limbs[joint])
		if spark.is_finite():
			victim = minf(victim, spark.distance_to(bone))
	if closest <= limb_gap:
		struck_by = "blade"
	var sword: float = -1.0
	if spark.is_finite():
		sword = spark.distance_to(Geometry3D.get_closest_point_to_segment(spark, root_edge, tip))
		# The opening slash must hit with the blade at each beat. The
		# others can land with a hand or foot. Keep the same striking
		# surface near both the victim and the emitted burst.
		var cut: float = maxf(closest, sword)
		var blow: float = maxf(limb_gap, limb_at)
		if _variant == &"finisher_cinematic":
			t.attached = t.attached and maxf(victim, cut) <= 0.40
		else:
			t.attached = t.attached and maxf(victim, minf(cut, blow)) <= 0.55
	else:
		victim = -1.0
		t.attached = false
	t.beats.append([stage.elapsed, reported, closest, victim, sword])
	var live: bool = stage.actor.is_visible_in_tree() and t.mask.is_visible_in_tree()
	if live:
		t.visible_hits += 1
	var phase: Array = [stage.clip_time, live, struck_by, minf(closest, limb_gap), limb_gap]
	t.phases.append(phase)
	if _all_clips:
		print("GATE_BEAT ", t.tag, " ", t.hits, " ", t.beats.back(), " ", phase)


func _review(t: Take) -> void:
	# Margins are fractions of the viewport after the actual bars. Allow
	# peripheral armour to cross the edge, but retain both central anchors.
	var name_tag: String = t.tag + " "
	u.check(t.hold > 0 and t.hidden == 0, name_tag + "both performers on stage")
	u.check(t.blocked == 0, name_tag + "unobstructed travel and sight lines")
	u.check(t.reveals == 1 and t.exits == 1, name_tag + "one reveal and handoff")
	u.check(t.settled, name_tag + "helmet resumes without a camera jump")
	u.check(t.closest >= 0.85 and t.headroom >= -0.18, name_tag + "no back or belt close-up")
	u.check(t.clearance >= -0.025, name_tag + "visor and mantle in frame")
	var rising: bool = _variant == &"finisher_cinematic"
	u.check(t.edge >= (-0.01 if rising else -0.05), name_tag + "shoulder plate inside frame")
	u.check(t.hits == 2 and t.beats.size() == 2, name_tag + "two distinct beats")
	u.check(t.visible_hits == 2, name_tag + "both performers present at both impacts")
	var contact: String = "blade within 0.40 m" if rising else "blade or limb within 0.55 m"
	u.check(t.attached and t.consistent, name_tag + "both bursts and " + contact)
	_takes[t.tag] = {
		"clip": _variant,
		"frames": t.frames,
		"clock_frame_t_scale": t.scales,
		"blocked": t.blocked,
		"tip_hidden": t.tip_hidden,
		"obstructions": t.obstructions,
		"entry_t_depth_margin": t.entry,
		"handoff_t_depth_margin": t.handoff,
		"remaining_offset_degrees": t.returning,
		"closest": t.closest,
		"headroom": t.headroom,
		"tight_helm": t.tight_helm,
		"shoulder": t.edge,
		"apex": t.apex,
		"visor_reach": t.overhang,
		"tip_height": t.height,
		"tightest_t_mask_mantle": t.tightest,
		"beats_t_report_gap_foe_blade": t.beats,
		"phase_clip_visible_nearest_gap_limb": t.phases,
	}


class Take:
	var tag: String
	var helm: MeshInstance3D
	var plate: Node3D
	var mask: MeshInstance3D
	var mantle: Node3D
	var shell: MeshInstance3D
	var vertices: PackedVector3Array
	var rig: Skeleton3D
	var hero: Skeleton3D
	var blade: Node3D
	var frames: int
	var changed: int
	var rate: float = -1.0
	var scales: Array
	var hold: int
	var hidden: int
	var blocked: int
	var tip_hidden: int
	var obstructions: Dictionary
	var visible_hits: int
	var tight_helm: Array
	var apex: float
	var overhang: float
	var height: float
	var reveals: int
	var exits: int
	var hits: int
	var first: float
	var closest: float = INF
	var headroom: float = 1.0
	var edge: float = 1.0
	var clearance: float = 1.0
	var previous: Vector3 = Vector3.INF
	var shown: bool
	var settled: bool
	var consistent: bool = true
	var attached: bool = true
	var entry: Array
	var last: Array
	var handoff: Array
	var returning: Array
	var tightest: Array
	var beats: Array
	var phases: Array
	var photos: Array[String]
