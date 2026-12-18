extends SceneTree
## Compare the old bright card and the field filament at the same paused
## viewpoint. All captures use the active first-person anchor and pool.

const Util := preload("res://tests/doom/check_util.gd")
const RESULT := "SPANWATCH_GLINT_RESULT"
var _u: RefCounted
var _profile: Resource
var _game: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/glint/review")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	_profile = load("res://effects/weapons/profiles/rail.tres")
	_reuse()
	if DisplayServer.get_name() != "headless":
		await _u.enter_main(false)
		_game = _u.game_root()
		for frame: int in 1000:
			if not _game.boot_loading():
				break
			await process_frame
		_game.touch.force_visible = true
		var original: float = _game.settings.flash_strength
		for chapter: int in [2, 1]:
			await _chapter(chapter)
		_game.settings.flash_strength = original
	_u.finish(RESULT)


func _reuse() -> void:
	var source: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	var slot: Node3D = load("res://effects/weapons/MuzzleFlash.tscn").instantiate()
	root.add_child(source)
	root.add_child(slot)
	var origin: Transform3D = source.global_transform
	var old: Material = slot._core.material_override
	_u.check(slot.field_glint.shader.get_shader_uniform_list().size() == 4, "loaded shader")
	slot.fire(_profile, origin, source, 0.15, 1.0)
	_u.check(slot._core.material_override != old and not slot._tongue.visible, "new card only")
	var energy: float = slot._light.light_energy
	slot.fire(_profile, origin, source, 0.15, 0.25)
	_u.check(is_equal_approx(slot._light.light_energy, energy * 0.25), "independent strength")
	slot.fire(_profile, origin, source, 0.15, 0.0)
	_u.check(not slot.visible and slot._light.light_energy == 0.0, "zero strength")
	slot.fire(_profile, origin, null, 0.15, 1.0)
	_u.check(slot._core.material_override == old and slot._tongue.visible, "world retained")
	slot.fire(_profile, origin, source, 0.15)
	_u.check(slot._core.material_override == old, "previous profile restored")
	_u.check(slot._light.light_energy == _profile.light_energy, "legacy light unchanged")
	slot.free()
	source.free()
	var trace: Node3D = load("res://effects/arsenal/BeamTrace.tscn").instantiate()
	root.add_child(trace)
	var target := Vector3(0.41, 0.06, -6.0)
	trace.play(Vector3.ZERO, target, 0.22, Color.AQUA, Color.WHITE, 0.32, 0.4)
	_u.check(trace.visible and not trace._core.visible, "no second end cap")
	_u.check(trace._width < 0.03 and trace._duration < 0.12, "narrow local trace")
	trace.play(Vector3.ZERO, target, 0.22, Color.AQUA, Color.WHITE, 0.32, 0.0)
	_u.check(not trace.visible, "trace muted")
	trace.play(Vector3.ZERO, target, 0.22, Color.AQUA, Color.WHITE, 0.32)
	_u.check(trace._core.visible and trace._width == 0.22, "original trace restored")
	trace.free()


func _chapter(chapter: int) -> void:
	_game.start_induction(chapter)
	var actor: Node3D = _game.player
	var film: Node = _game.level.get_node("Orders")
	for tick: int in 360:
		await process_frame
		film.skip()
		if not film.active:
			break
	_u.check(not film.active, "opening complete")
	var pool: Node3D = _game.level.get_node("GreyBlast")
	_u.check(pool._glint_ready and pool._trace_ready, "both offscreen samples issued")
	_u.check(not pool.get_node("ProofGlint").visible and not pool.get_node("ProofTrace").visible,
			"offscreen samples retired")
	actor.set_input_owner(&"script")
	actor.intent.weapon_cycle = 1
	await _u.frames(38)
	actor.intent.aim = true
	await _u.frames(24)
	_u.check(actor.weapons.current.id == &"rail", "active first-person view")
	paused = true
	var fx: Node3D = _game.get_node("EffectsDirector/WeaponFX")
	var arsenal: Node3D = _game.get_node("EffectsDirector/ArsenalFX")
	var anchor: Transform3D = actor.view_model.muzzle_transform()
	var target: Vector3 = actor.camera.to_global(Vector3.FORWARD * 6.5)
	var tag: String = "ch%d_" % chapter
	var shots: Dictionary = {}
	await _time_first(fx, arsenal, anchor, target, tag)
	for key: String in ["off", "quarter", "full", "previous"]:
		var amount: float = { "off": 0.0, "quarter": 0.25, "full": 1.0, "previous": 1.0 }[key]
		_game.settings.flash_strength = amount
		var slot: Node3D = fx._flashes[fx._flash_next]
		var trace: Node3D = arsenal._beams[arsenal._beam_next]
		fx.play_fire(&"rail", anchor)
		slot.set_process(false)
		if key == "previous":
			arsenal.play_beam(&"rail", anchor.origin, target)
		else:
			arsenal._on_shot_traced(&"rail", anchor.origin, target)
		trace.set_process(false)
		_u.check(is_equal_approx(slot._field_amount, amount), "local profile " + key)
		if key == "off":
			_u.check(not slot.visible and not trace.visible, "no light when muted")
		else:
			if key == "previous":
				slot.fire(_profile, anchor, slot._follow, 0.246)
				slot.set_process(false)
			else:
				_u.check(not trace._core.visible, "local trace " + key)
				slot.field_glint.set_shader_parameter(&"variation", 0.246)
			slot._frame = 1
			slot._apply_frame()
		await _u.frames(2)
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		var status: Error = image.save_png(_u.out_dir.path_join(tag + key + ".png"))
		_u.check(status == OK, "captured " + key)
		shots[key] = image
		slot.stop()
		trace.stop()
	var metrics: Dictionary = {}
	for key: String in ["quarter", "full", "previous"]:
		metrics[key] = _brightness(shots.off, shots[key])
	_u.data[tag + "exposure"] = metrics
	_u.check(metrics.full > metrics.quarter, "lower strength dims the cue")
	_u.check(metrics.full < metrics.previous * 0.6, "reduced bright area")
	_game.open_main_menu()
	await _u.frames(6)


func _time_first(fx: Node3D, arsenal: Node3D, anchor: Transform3D, target: Vector3,
		tag: String) -> void:
	_game.settings.flash_strength = 1.0
	var intervals: Array[float] = []
	for tick: int in 12:
		await RenderingServer.frame_post_draw
		var start: int = Time.get_ticks_usec()
		var slot: Node3D = fx._flashes[fx._flash_next]
		var trace: Node3D = arsenal._beams[arsenal._beam_next]
		fx.play_fire(&"rail", anchor)
		arsenal._on_shot_traced(&"rail", anchor.origin, target)
		await RenderingServer.frame_post_draw
		intervals.append((Time.get_ticks_usec() - start) * 0.001)
		slot.stop()
		trace.stop()
	_u.data[tag + "draw_intervals_ms"] = intervals


func _brightness(empty: Image, active: Image) -> float:
	var gain: float = 0.0
	for y: int in active.get_height():
		for x: int in active.get_width():
			var d: Color = active.get_pixel(x, y) - empty.get_pixel(x, y)
			gain += maxf(0.0, d.r * 0.299 + d.g * 0.587 + d.b * 0.114 - 0.04)
	return gain
