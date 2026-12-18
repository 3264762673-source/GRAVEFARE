extends "res://tests/induction/field_motion_sample.gd"
## Run at --fixed-fps 24, 30 or 60 with the same MOTION_FPS. The parent fixture
## samples poses between modification and rollback. This adds near-hand arcs,
## responsive fittings, and the actual deferred hand-off to three fallen rigs.

const MARK: String = "SPANWATCH_CREATURES_RESULT"
const VALVE: NodePath = ^"Model/PressureMask/Valve"
const CAST: Array[String] = ["Crook", "Siphon", "Bellows", "Lockjaw"]
var _lamp: MeshInstance3D
var _paint: ShaderMaterial
var _strongest: float
var _open: float
var _shot: Dictionary


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/bestiary/inspection")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	var stage: Node3D = (load("res://tests/seven/SiltFloor.tscn") as PackedScene).instantiate()
	root.add_child(stage)
	_lens = stage.get_node("Camera")
	_lens.make_current()
	_player = (load("res://game/player/Player.tscn") as PackedScene).instantiate()
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	_player.hide()
	root.add_child(_player)
	var fps: int = OS.get_environment("MOTION_FPS").to_int()
	_dt = 1.0 / float(fps if fps > 0 else 60)
	for i: int in TYPES.size():
		_kind = i
		_strongest = 0.0
		_open = 0.0
		_shot = {}
		await _place()
		_fit()
		await _locomotion()
		await _compare()
		await _reaction()
		await _attack()
		if _kind == 3:
			await _slam()
		_check(_strongest > 9.0 and _strongest <= 43.01, "claws curl within limits")
		_check(_open > 0.15, "working hinge")
		_check(_max_drift < 0.0001, "attack origin remains at authored pose")
		_shot["wrist_deg"] = _strongest
		_shot["opening_rad"] = _open
		_shot["origin_drift_m"] = _max_drift
		if _kind == 2:
			_check(_actor.ragdoll_scene == null, "rupture leaves no body")
		else:
			await _fall()
		_u.data[TYPES[_kind]] = _shot
		_actor.queue_free()
		await process_frame
	_player.queue_free()
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish(MARK)


func _fit() -> void:
	_lamp = _actor.get_node(VALVE)
	_paint = _lamp.material_override
	var joint: BoneAttachment3D = _lamp.get_parent()
	_check(joint.get_node(joint.external_skeleton) == _skin, "head socket on real skeleton")
	_check(joint.bone_name == "Head" and joint.bone_idx == _skin.find_bone("Head"), "head pin")
	_check(_lamp.mesh.resource_path.ends_with(CAST[_kind] + ".res"), "fitted mask resource")
	_check(_lamp.mesh.get_surface_count() == 1, "one surface")
	var faces: int = _lamp.mesh.surface_get_array_index_len(0) / 3
	_check(faces > 300 and faces <= 1000, "triangle budget")
	_shot["triangles"] = faces
	_check(_lamp.visibility_range_end <= 22.0 and _lamp.cast_shadow == 0, "bounded draw distance")
	_check(_paint.shader.get_shader_uniform_list().size() >= 3, "mask shader compiled")
	var peer: CharacterBody3D = (load(_actor.scene_file_path) as PackedScene).instantiate()
	var other: MeshInstance3D = peer.get_node(VALVE)
	_check(other.mesh == _lamp.mesh and other.material_override != _paint, "independent bellows")
	peer.free()


func _measure() -> void:
	super._measure()
	var grip: Vector3 = _motion._left_grip
	_strongest = maxf(_strongest, grip.length())
	var air: Vector4 = _motion._air
	_open = maxf(_open, air.y)
	_check(air.is_finite() and grip.is_finite(), "finite plate and claw transforms")
	_check(absf(air.y) <= 0.61, "limited excursion")
	_check(_motion._rim == _motion.shell._marked, "mask and shell finisher outlines agree")
	if _motion._weight > 0.001:
		_check(is_equal_approx(air.x, _hinge().w), "jaw pressure matches the warning clock")
	if _kind == 0:
		_check(_motion._right_grip.is_zero_approx(), "strike arm belongs to StrikePose")
	if _motion.motion_state() == &"execution":
		_check(air.x == 0.0 and air.w == 0.0 and not _motion._rim, "no stale pressure or light")


func _compare() -> void:
	if DisplayServer.get_name() == "headless":
		return
	await _pair("wide")
	var center: Vector3 = _lamp.to_global(_lamp.mesh.get_aabb().get_center())
	var factor: float = 0.82 if _kind < 2 else (1.21 if _kind == 2 else 1.39)
	var gaze: Vector3 = _lamp.global_basis.orthonormalized() * Vector3(0, 0.54, 0.84)
	_lens.position = center + gaze * factor
	_lens.look_at(center)
	await _pair("close")
	_lens.position = _mark
	_lens.look_at(Vector3.UP * HEIGHTS[_kind] * 0.54)


func _pair(tag: String) -> void:
	var draws: Array[int]
	var frames: Array[Image]
	for show: bool in [false, true]:
		_lamp.visible = show
		for i: int in 3:
			await RenderingServer.frame_post_draw
		draws.append(
				root.get_render_info(
						Viewport.RENDER_INFO_TYPE_VISIBLE,
						Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
				)
		)
		frames.append(root.get_texture().get_image())
		_capture(tag + ("_face" if show else "_bare"))
	var changed: int = 0
	for y: int in frames[0].get_height():
		for x: int in frames[0].get_width():
			var delta: Color = frames[1].get_pixel(x, y) - frames[0].get_pixel(x, y)
			if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) > 0.075:
				changed += 1
	_shot[tag + "_extra_draws"] = draws[1] - draws[0]
	_shot[tag + "_changed_pixels"] = changed
	_check(draws[1] - draws[0] == 1, tag + " one added mask draw")
	_check(changed > (400 if tag == "close" else 40), tag + " visible change")


func _slam() -> void:
	_actor._set_state(&"slam")
	var span: float = _actor.windup_time
	await _tick(span * 0.63, 7)
	_check(_motion.gesture_state() == &"overhead", "raises both arms")
	var high: float = _motion._torso.x
	_capture("hoist")
	_actor.end_telegraph()
	await _tick(span + 0.085, 6)
	var low: float = _motion._torso.x
	_check(_motion.gesture_state() == &"land" and high - low > 12.0, "weight follows the slam")
	_capture("land")
	await _tick(span + 0.25, 5)
	_check(_motion._torso.x > low + 5.0, "torso recovers after contact")
	_shot["slam_deg"] = high - low
	_capture("return")


func _fall() -> void:
	_actor._set_state(&"idle")
	var hit: RefCounted = (load("res://game/core/hit_info.gd") as Script).new()
	hit.target = _actor
	hit.damage = _actor.health
	hit.killed = true
	hit.tier = 3
	hit.position = Vector3(0.0, 1.1, 0.0)
	hit.direction = Vector3(0.45, 0.0, -1.0).normalized()
	_actor._die(hit)
	await process_frame
	await process_frame
	var fallen: RigidBody3D = root.get_node_or_null("Fallen" + TYPES[_kind])
	_check(fallen != null and not _actor.visible, "original death dispatch")
	if fallen == null:
		return
	var air: Node = fallen.get_node("LostAir")
	var mask: MeshInstance3D = fallen.get_node(VALVE)
	var paint: ShaderMaterial = mask.material_override
	_check(mask.mesh == _lamp.mesh and paint != _paint, "fittings persist and decouple")
	_check(air.shell.mesh == _motion.shell.mesh, "same carapace after handoff")
	_check(fallen.collision_layer == 32 and fallen.collision_mask == 1, "debris only")
	var clip: AnimationPlayer = fallen.get_node("Model/AnimationPlayer")
	var action: StringName = &"hit_front" if _kind == 0 else &"death"
	_check(clip.current_animation == action, "no idle animation after death")
	if clip.current_animation == action:
		_check(clip.get_animation(action).loop_mode == Animation.LOOP_NONE, "death pose held")
	paused = true
	var age: float = air._time
	await process_frame
	await process_frame
	_check(air._time == age, "paused pressure holds")
	paused = false
	var low: float = 0.0
	var high: float = 0.0
	var first: bool = false
	var second: bool = false
	for frame: int in ceili(3.0 / _dt):
		var anchor: Vector3 = fallen.global_position + Vector3.UP * 0.58
		_lens.position = anchor + Vector3(1.85, 1.3, 3.56)
		_lens.look_at(anchor)
		await process_frame
		var state: Vector4 = paint.get_shader_parameter(&"bellows")
		if air._landing >= 0.0:
			low = minf(low, state.y + 0.079)
			high = maxf(high, state.y + 0.079)
			if not second and air._time > air._landing + 0.10:
				_capture("impact")
				second = true
		if not first and air._time > 0.33:
			_capture("fall")
			first = true
	_check(not air.is_processing() and air._landing >= 0.0, "settled hardware stops")
	_check(not clip.is_playing(), "no active loop")
	var last: Vector4 = paint.get_shader_parameter(&"bellows")
	_check(last.x == 0.0 and last.w == 0.0, "pilot extinguished")
	_check(low < -0.012 and high > 0.038, "visible rebound at contact")
	_shot["land_s"] = air._landing
	_shot["rebound"] = [low, high]
	_capture("rest")
	fallen.queue_free()
	await process_frame
