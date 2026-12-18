extends SceneTree
## Check the real first-level prefabs and modifier at fixed animation times.
## The rendered field_threats test separately drives actual attack decisions.

const Util := preload("res://tests/doom/check_util.gd")
const MOTION := ^"Model/Model/Armature/Skeleton3D/FieldMotion"
const NAMES: Array[String] = ["Xeno", "Spitter", "Bloater", "Elite"]
const TELLS: Array[StringName] = [&"coil", &"draw_spit", &"inflate", &"load_sweep"]
const LIMITS: Array[int] = [832, 832, 2576, 1504]
const MARKER := "FIELD_CREATURE_DUSK_RESULT"

var _util: RefCounted
var _subject: CharacterBody3D
var _control: CharacterBody3D
var _motion: SkeletonModifier3D
var _shell: MeshInstance3D
var _other: MeshInstance3D
var _kind: int
var _record: Dictionary


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	_util = Util.new(self)
	if _util.out_dir.is_empty():
		_util.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/creatures/pose")
	DirAccess.make_dir_recursive_absolute(_util.out_dir)
	# Load the normal client script dependencies, then leave the paused
	# menu behind. Its staged renderer cannot advance in a headless run.
	await _util.enter_main(false)
	_util.check(_util.game_root() != null, "client entry")
	if DisplayServer.get_name() != "headless":
		var game: Node = _util.game_root()
		# The rendered menu schedules deferred presentation loads. Unloading
		# it on the first tick would destroy the owner of a live coroutine.
		for frame in 900:
			if not game.boot_loading() and not game.get("_v2_warm_running"):
				break
			await process_frame
		_util.check(not game.boot_loading() and not game.get("_v2_warm_running"), "boot settled before teardown")
	unload_current_scene()
	paused = false
	await _step(4)
	for index in NAMES.size():
		_kind = index
		_record = {}
		if await _place():
			await _inspect()
		_util.data[NAMES[index]] = _record
		for actor: CharacterBody3D in [_subject, _control]:
			if is_instance_valid(actor):
				actor.queue_free()
		await _step(4)
	_util.finish(MARKER)


func _step(count: int) -> void:
	for i in count:
		await process_frame


func _check(ok: bool, label: String) -> void:
	_util.check(ok, "%s %s" % [NAMES[_kind], label])


func _place() -> bool:
	var path: String = "res://game/induction/creatures/Field%s.tscn" % NAMES[_kind]
	var prefab: PackedScene = load(path) as PackedScene
	_subject = prefab.instantiate() as CharacterBody3D
	_control = prefab.instantiate() as CharacterBody3D
	_control.position.x = 3.5
	for body: CharacterBody3D in [_subject, _control]:
		root.add_child(body)
		body.set_physics_process(false)
	_motion = _subject.get_node(MOTION) as SkeletonModifier3D
	_shell = _motion.get("shell") as MeshInstance3D
	_other = _control.get_node(MOTION).get("shell") as MeshInstance3D
	_check(_motion.rig_valid() and _motion.active, "active modifier and all owned joints")
	var bound: bool = _shell != null and _other != null and _shell.has_method(&"articulate")
	_check(bound, "both shell links resolve")
	if not bound:
		return false
	_check(
			_shell.mesh == _other.mesh and _shell.mesh.get_surface_count() == 1,
			"one shared surface"
	)
	_check(_shell.material_override != _other.material_override, "independent material states")
	_check(_shell.is_in_group(&"no_hit_flash"), "no undeformed overlay")
	var arrays: Array = _shell.mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var triangles: int = indices.size() / 3
	_check(triangles > 0 and triangles <= LIMITS[_kind], "triangle budget")
	_record["triangles"] = triangles
	var least: float = 1.0
	var greatest: float = 0.0
	for uv in uvs:
		least = minf(least, uv.y)
		greatest = maxf(greatest, uv.y)
	_check(uvs.size() == vertices.size() and least < 0.01 and greatest > 0.99, "hinge weights")
	await _step(14)
	return true


func _bend(mesh: MeshInstance3D) -> Vector4:
	var shader: ShaderMaterial = mesh.material_override as ShaderMaterial
	var value: Variant = shader.get_shader_parameter(&"hinge")
	return value as Vector4 if value is Vector4 else Vector4.ZERO


func _marked(mesh: MeshInstance3D) -> bool:
	var shader: ShaderMaterial = mesh.material_override as ShaderMaterial
	return shader.get_shader_parameter(&"finishable") == true


func _inspect() -> void:
	var original: Transform3D = _subject.global_transform
	var health: float = _subject.health
	await _impact()
	await _windup()
	if _kind == 3:
		await _heavy()
	_subject._set_state(&"executed")
	await _step(2)
	_check(_bend(_shell).w == 0.0, "execution clears pressure")
	_check(not _marked(_shell), "execution clears the dynamic rim")
	_subject._set_state(&"dead")
	await _step(2)
	_check(_bend(_shell).length() < 0.001, "dead shell at rest")
	_check(original.is_equal_approx(_subject.global_transform), "no root motion")
	_check(_subject.health == health, "pose does not write health")
	_check(_control.state == &"idle" and _bend(_other).w == 0.0, "neighbour stays idle")


func _impact() -> void:
	_subject._set_state(&"stagger")
	# With the clip frozen, measure only the additive layer. The mouth
	# socket is also the source of the spitter's real projectile.
	var clip: AnimationPlayer = _subject.get_node("Model/AnimationPlayer")
	clip.pause()
	await _step(14)
	# The three lighter types are executable while staggered. They should
	# settle into their distinct spent postures instead of resetting upright.
	var held: Vector4 = _bend(_shell)
	_check(_marked(_shell) == _subject.is_executable(), "rim follows finisher state")
	_check(not _marked(_other), "no rim on neighbour")
	var mouth: Node3D = _subject.find_child("Mouth", true, false) as Node3D
	var launch: Vector3 = mouth.global_position if mouth != null else Vector3.ZERO
	var side_bends: Array[float] = []
	for side: float in [-1.0, 1.0]:
		var info: RefCounted = (load("res://game/core/hit_info.gd") as Script).new()
		info.target = _subject
		info.damage = 2.0
		info.is_weakpoint = true
		info.direction = _subject.global_basis.x * side
		_motion._on_hit(info)
		await _step(2)
		side_bends.append(_bend(_shell).y - held.y)
		_check(_motion.impact_weight() > 0.3, "contact reaches shell")
		if _kind == 1:
			_check(
					mouth != null and mouth.global_position.distance_to(launch) < 0.001,
					"launch unchanged"
			)
		await _step(24)
		_check(_bend(_shell).distance_to(held) < 0.01, "recoil settled")
	_check(side_bends[0] * side_bends[1] < -0.003, "left and right hits bend opposite sides")
	_record["hit_bias"] = side_bends


func _windup() -> void:
	if _kind == 2:
		_subject.start_swell()
	else:
		_subject._set_state(&"sweep" if _kind == 3 else &"windup")
	var span: float = _subject.windup_time
	if span <= 0.0:
		span = _subject.data.attack_windup
	_subject._state_time = span * 0.25
	await _step(6)
	var early: Vector4 = _bend(_shell)
	_subject.hit_freeze(0.18)
	# Simulate a new input during hit-stop. The modifier holds its last
	# sample until the owning enemy clock resumes.
	_subject._state_time = span * 0.86
	await _step(2)
	_check(_bend(_shell).is_equal_approx(early), "hit freeze holds the shell")
	_subject._update_presentation_timers(0.2)
	await _step(12)
	var ready: Vector4 = _bend(_shell)
	_record["windup"] = [ready.x, ready.y, ready.z, ready.w]
	_check(_motion.motion_state() == TELLS[_kind], "correct preparatory pose")
	_check(
			ready.is_finite() and ready.w > 0.80 and ready.w > early.w + 0.4,
			"pressure follows warning"
	)
	_check(_bend(_other).w == 0.0, "no pressure on neighbour")
	match _kind:
		0:
			_check(ready.y < -0.16 and ready.x > 0.1, "comb cocked to one side")
			_subject._set_state(&"attack")
			_subject.strike_phase = &"strike"
			_subject.strike_progress = 0.85
			await _step(4)
			_check(_bend(_shell).y > 0.19 and _bend(_shell).w == 0.0, "comb crosses with claw")
		1:
			_check(ready.x > 0.30 and absf(ready.y) < 0.01, "both fans open together")
			_subject._set_state(&"attack")
			await _step(4)
			_check(_bend(_shell).x < -0.09 and _bend(_shell).w == 0.0, "fans fold after release")
		2:
			_check(ready.x > 0.11 and ready.z > 0.12, "ribs lift over sacs")
		3:
			_check(ready.x > 0.27 and ready.y > 0.15, "sweep opens one shoulder first")
			_subject._state_time = span + 0.06
			_subject.end_telegraph()
			await _step(4)
			_check(_bend(_shell).y < -0.16 and _bend(_shell).w == 0.0, "sweep follows through")


func _heavy() -> void:
	_subject._set_state(&"charge_windup")
	_subject._state_time = _subject.red_windup * 0.90
	await _step(12)
	var brace: Vector4 = _bend(_shell)
	_check(brace.x < -0.20 and brace.z < -0.30, "charge narrows silhouette")
	_subject._set_state(&"charge")
	await _step(4)
	_check(_bend(_shell).z < brace.z - 0.06, "rush leans farther")
	_subject._set_state(&"combo")
	var swings: Array[float] = []
	for i in 3:
		_subject.combo_index = i
		_subject._state_time = _subject.combo_hit_time(i) - 0.10
		await _step(12)
		var bend: Vector4 = _bend(_shell)
		swings.append(bend.y if i < 2 else bend.z)
	_check(swings[0] > 0.12 and swings[1] < -0.12 and swings[2] > 0.12, "three directional beats")
	_record["combo"] = swings
