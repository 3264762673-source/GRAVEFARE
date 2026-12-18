extends "res://tests/induction/field_actions.gd"
## Capture the actual frame presented after each hit event. The encounter is
## isolated for repeatable contacts. Damage, input and execution use game code.

var _marks: Node2D
var _current: String
var _capture: int
var _records: Array[Dictionary] = []
var _screen_records: Array[Dictionary] = []
var _tier: StringName
var _audio: Array[Dictionary] = []
var _victim: Node3D
var _recovery: float
var _sample_done: bool


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty() or DisplayServer.get_name() == "headless":
		u.check(false, "needs CHECK_OUT and real rendering")
		u.finish("FIELD_IMPACT_RESPONSE_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	while game.boot_loading():
		await process_frame
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	_tier = StringName(_arg("tier", "high"))
	var original: StringName = game.graphics.setting
	game.graphics.apply(_tier)
	var bus: Node = root.get_node("CombatEvents")
	bus.hit_landed.connect(_mark)
	RenderingServer.frame_post_draw.connect(_sample)
	var seeds: Array[int] = []
	for chapter: int in [1, 2]:
		game.start_induction(chapter)
		if chapter == 2:
			u.check(
					not is_instance_valid(_marks) or not _marks.is_inside_tree(),
					"old layer retired"
			)
		level = game.level
		mission = level.get_node("Mission")
		film = level.get_node("Orders")
		player = game.player
		intent = player.intent
		mission.set_physics_process(false)
		_marks = level.get_node("FieldHit")
		level.get_node("FieldSound").accent.connect(_on_accent)
		seeds.append(int(mission.stats.get("seed", -1)))
		while film.active:
			await process_frame
			film.skip()
		mission.set_physics_process(false)
		await u.frames(5)
		player.invulnerable = true
		pad.easy_fire = false
		u.check(
				_marks.is_inside_tree() and player.camera.current and not paused,
				"active local camera"
		)
		u.check(_marks._fx.quality_level == _tier and _marks._feel.camera_strength > 0, "settings")
		u.data["canvas"] = str(root.get_visible_rect().size)
		for what: String in ["body", "precision", "melee", "finish"]:
			await _contact(chapter, what)
		if OS.get_cmdline_user_args().has("all_kinds"):
			for kind: StringName in [&"spitter", &"bloater", &"elite"]:
				await _contact(chapter, "melee", kind)
		_current = ""
		game.open_main_menu()
		await u.frames(5)
		u.check(paused and not _marks.visible, "no feedback in menus")
	await _enter(false)
	u.check(
			level.get_node_or_null("FieldHit") == null and not is_instance_valid(_marks),
			"original level intact"
	)
	RenderingServer.frame_post_draw.disconnect(_sample)
	bus.hit_landed.disconnect(_mark)
	game.graphics.apply(original)
	u.data["hits"] = _records
	u.data["frames"] = _screen_records
	u.data["accents"] = _audio
	u.data["seeds"] = seeds
	u.finish("FIELD_IMPACT_RESPONSE_RESULT")


func _contact(chapter: int, what: String, kind: StringName = &"xeno") -> void:
	_current = "%d_%s" % [chapter, what]
	if kind != &"xeno":
		_current += "_" + String(kind)
	_sample_done = false
	_recovery = -1.0
	var distance: float = 1.87 if what in ["melee", "finish"] else 3.6
	var forward: Vector3 = Vector3.FORWARD
	var mark: Vector3 = player.global_position + forward * distance
	var foe: Node3D = mission._spawn_enemy(mark, kind, &"inspection", false)
	_victim = foe
	foe.set_physics_process(false)
	foe.look_at(player.global_position)
	var point: Vector3 = foe.aim_point()
	if what == "precision":
		point = foe.get_node("HeadHitbox").global_position
	if what == "finish":
		foe.stagger_for(8.0)
	_face(point)
	await u.frames(6)
	if what == "precision":
		# Settle the idle pose, then aim at the visible insert independently
		# of the damage area. The bind pose is no longer on screen.
		var visor: MeshInstance3D = foe.get_node("Model/PressureMask/Valve")
		_face(visor.to_global(visor.get_aabb().get_center()))
	if what == "finish":
		u.check(player.find_execution_target() == foe, "ready for finisher")
	var before: int = _records.size()
	_press(&"melee" if what == "melee" else &"fire")
	for j in 180:
		await process_frame
		if _records.size() > before and _sample_done:
			break
	u.check(_records.size() == before + 1, "%s single contact" % _current)
	u.check(_sample_done and _recovery >= 0.25, "%s recovery" % _current)
	if _records.size() > before:
		var hit: Dictionary = _records[before]
		u.check(hit.first_delay == 0, "%s in the hit frame" % _current)
		u.check(hit.kind == kind and not hit.state.is_empty(), "%s reaction" % _current)
		u.check(
				hit.visible == (_tier != &"low" and hit.tier >= 2),
				"%s correct presentation" % _current
		)
		if what == "finish":
			u.check(hit.killed and hit.tier == 4, "execution resolved")
		if what == "precision":
			u.check(hit.weak, "actual weak point")
		if hit.visible:
			var expected: int = 3 if what == "finish" else (2 if what == "melee" else 1)
			u.check(hit.pattern == expected and hit.vertices > 0, "%s profile drawn" % _current)
		if (hit.tier >= 2 and hit.tier < 4) or what == "finish":
			var cue: StringName = &"release" if what == "finish" else &"contact"
			var synced: bool = false
			for accent: Dictionary in _audio:
				if accent.id == _current and accent.cue == cue and accent.frame == hit.emitted:
					synced = true
			u.check(synced, "%s sound cue in same frame" % _current)
	if is_instance_valid(foe):
		foe.queue_free()
	_current = ""
	await u.frames(22)
	u.check(not _marks.visible and not _marks.is_processing(), "retired burst")


func _on_accent(cue: StringName, _pitch: float, _at: Vector3) -> void:
	if not _current.is_empty() and cue in [&"release", &"contact"]:
		_audio.append({ "id": _current, "cue": cue, "frame": Engine.get_frames_drawn() })


func _mark(info: RefCounted) -> void:
	if _current.is_empty() or info.attacker != player:
		return
	_records.append(
			{
				"id": _current,
				"tier": info.tier,
				"aim": str(_marks._project_contact(info.position)),
				"weak": info.is_weakpoint,
				"melee": info.is_melee,
				"killed": info.killed,
				"kind": info.target.get_meta(&"kind", &""),
				"state": String(info.target.state),
				"emitted": Engine.get_frames_drawn(),
				"visible": false,
				"first_delay": 999,
			}
	)
	_capture = 0


func _sample() -> void:
	if (
			_current.is_empty()
			or _records.is_empty()
			or _records.back().id != _current
			or _sample_done
	):
		return
	var row: Dictionary = _records.back()
	if _capture == 0:
		row.visible = _marks.visible
		row.first_delay = Engine.get_frames_drawn() - row.emitted
		row.pattern = _marks._pattern if _marks.visible else -1
		row.vertices = _marks._points.size() if _marks.visible else 0
		# Hold the target only to place the hit. Let its real response play.
		if is_instance_valid(_victim) and _victim.is_alive():
			_victim.set_physics_process(true)
	if not _marks.visible and not player.locked and Engine.time_scale >= 0.99:
		if _recovery < 0.0:
			_recovery = 0.0
		else:
			_recovery += level.get_process_delta_time()
	_sample_done = _recovery >= 0.25
	_screen_records.append(
			{
				"id": _current,
				"index": _capture,
				"age": _marks._age,
				"visible": _marks.visible,
				"strength": _marks._strength,
				"state": String(_victim.state) if is_instance_valid(_victim) else "gone",
				"recovery": _recovery,
				"frame": Engine.get_frames_drawn(),
				"scale": Engine.time_scale,
			}
	)
	if (_capture in [0, 1, 2] or _sample_done) and not OS.get_cmdline_user_args().has("no_images"):
		var suffix: String = "recovered" if _sample_done else str(_capture)
		var path: String = u.out_dir.path_join("%s_%s.png" % [_current, suffix])
		root.get_texture().get_image().save_png(path)
	_capture += 1
