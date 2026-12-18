extends "res://tests/induction/field_actions.gd"
## Reproduce the delayed burst after a real touch action. Hold one actor in
## place, then let the normal death timer act. No synthetic gameplay events.

var _director: Node
var _fx: Node
var _arsenal: Node
var _events: Array[Dictionary] = []
var _cues: Array[Dictionary] = []
var _frames: Array[Dictionary] = []
var _chapter: int
var _tier: StringName


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	_director = get_first_node_in_group(&"effects_director")
	_fx = _director.get_node("ExplosionFX")
	_arsenal = _director.get_node("ArsenalFX")
	var old_tier: StringName = game.graphics.setting
	var original: Array = _fx._pool()
	u.check(not _director.has_provider(&"greyline_blast_pool"), "campaign boot pool")
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	var bus: Node = root.get_node("CombatEvents")
	var sound: Node = game.get_node("AudioDirector")
	sound.cue_played.connect(_cue)
	bus.explosion.connect(_observe)
	for chapter: int in [1, 2]:
		_chapter = chapter
		_tier = StringName(_arg("tier", "high"))
		game.graphics.apply(_tier)
		game.start_induction(_chapter)
		level = game.level
		mission = level.get_node("Mission")
		mission.set_physics_process(false)
		film = level.get_node("Orders")
		player = game.player
		intent = player.intent
		for attempt in 200:
			await process_frame
			film.skip()
			if not film.active:
				break
		u.check(not film.active and not paused, "chapter ready")
		if not _director.has_provider(&"greyline_blast_pool"):
			u.check(false, "missing chapter-owned eruption pool")
			break
		var bank: Node = level.get_node("GreyBlast")
		if DisplayServer.get_name() != "headless":
			u.check(
					bank._primed
					and not bank.get_node("Proof").visible
					and not bank.get_node("ProofSalt").visible,
					"single offscreen sample complete"
			)
		u.check(_fx._pool() == bank.slots, "current pool only")
		u.check(_fx._pool().size() == 3, "three fixed slots")
		u.check(_fx._pool() != original, "no use of shared burst for a chapter")
		u.check(bank.slots[0]._material != bank.slots[1]._material, "independent clocks")
		await u.frames(8)
		_fx.clear()
		_arsenal.clear()
		# This part inspects actual contact and the existing delayed release.
		await _collision()
		u.check(_fx._scorch.material_override == bank.residue, "salt haze replaces pixel embers")
		# Isolate reuse, quality changes and holds after the encounter.
		await _stress()
		game.open_main_menu()
		await u.frames(4)
		u.check(int(_fx.stats().active) == 0, "burst cleared on return")
	bus.explosion.disconnect(_observe)
	sound.cue_played.disconnect(_cue)
	await _enter(false)
	u.check(not _director.has_provider(&"greyline_blast_pool"), "chapter pool unregistered")
	u.check(_fx._pool() == original, "original pool restored")
	u.check(_fx._scorch.material_override == _fx.scorch_material, "original scorch restored")
	_fx.play(player.global_position + Vector3.FORWARD * 4.0, 4.0)
	var legacy: int = 0
	for slot: Node3D in original:
		if slot.is_active() and slot.visible:
			legacy += 1
	u.check(legacy > 0, "campaign still displays its original burst")
	_fx.clear()
	game.graphics.apply(old_tier)
	u.data["explosions"] = _events
	u.data["cues"] = _cues
	u.data["frames"] = _frames
	u.finish("FIELD_BLAST_RESULT")


func _collision() -> void:
	var before: int = _events.size()
	var sound_before: int = _cues.size()
	var played: int = int(_fx.stats().played)
	var waves: int = int(_arsenal.stats().rings)
	var mark: Vector3 = player.global_position + Vector3.FORWARD * 1.87
	var foe: Node3D = mission._spawn_enemy(mark, &"bloater", &"inspection", false)
	foe.set_physics_process(false)
	foe.look_at(player.global_position)
	_face(foe.aim_point())
	await u.frames(6)
	var radius: float = foe.blast_radius
	var armour: float = player.armor
	_press(&"melee")
	for frame: int in 190:
		await process_frame
		if _events.size() != before:
			break
	u.check(_events.size() == before + 1, "one delayed blast")
	if _events.size() == before:
		return
	var row: Dictionary = _events.back()
	u.check(is_equal_approx(row.radius, radius), "actual damage radius reaches listener")
	u.check(_cues.size() == sound_before + 2, "two standard explosion cues")
	for i: int in range(sound_before, _cues.size()):
		var cue: Dictionary = _cues[i]
		u.check(
				cue.at.is_equal_approx(row.at) and cue.frame == row.frame,
				"same audio position and frame"
		)
		u.check(
				cue.id == (&"explosion" if i == sound_before else &"blast_big"),
				"existing cue order"
		)
	u.check(int(_fx.stats().played) == played + 1, "same event drives the pool")
	u.check(int(_arsenal.stats().rings) == waves, "no duplicate spherical shell")
	u.check(player.armor < armour, "existing area damage remains live")
	var slot: Node3D
	for item: Node3D in _fx._pool():
		if item.visible:
			slot = item
	u.check(slot != null, "live blast visible")
	if slot == null:
		return
	u.check(slot.global_position.is_equal_approx(row.at), "same event origin")
	u.check(slot._radius == radius, "same event radius")
	u.check(
			slot._sheet.mesh.resource_path.ends_with("/" + String(_tier).capitalize() + ".res"),
			"quality mesh"
	)
	if DisplayServer.get_name() != "headless":
		for elapsed: float in [0.0, 0.06, 0.14, 0.25, 0.43, 0.61]:
			for frame: int in 90:
				await RenderingServer.frame_post_draw
				if not slot.visible or slot._age >= elapsed:
					break
			if slot.visible:
				_frames.append(
						{ "age": slot._age, "chapter": _chapter, "draw": Engine.get_frames_drawn() }
				)
				if not OS.get_cmdline_user_args().has("no_images"):
					var file: String = "%d_%03d.png" % [_chapter, int(round(elapsed * 1000))]
					root.get_texture().get_image().save_png(u.out_dir.path_join(file))
	await u.frames(66)
	u.check(not slot.visible and not slot.is_processing(), "clears before the next approach")


func _observe(at: Vector3, radius: float) -> void:
	_events.append(
			{ "at": at, "radius": radius, "chapter": _chapter, "frame": Engine.get_frames_drawn() }
	)


func _cue(id: StringName, at: Vector3, _positional: bool) -> void:
	if id == &"explosion" or id == &"blast_big":
		_cues.append(
				{ "at": at, "id": id, "chapter": _chapter, "frame": Engine.get_frames_drawn() }
		)


func _stress() -> void:
	var anchor: Vector3 = player.global_position + Vector3.FORWARD * 3.0
	var before: int = _events.size()
	var bank: Node = level.get_node("GreyBlast")
	var children: int = bank.get_child_count()
	_fx.clear()
	for i in 12:
		_fx.play(anchor + Vector3.RIGHT * float(i % 3), 3.5)
		u.check(int(_fx.stats().active) == mini(3, i + 1), "bounded concurrent pool")
		u.check(bank.get_child_count() == children, "stable hierarchy")
	u.check(_events.size() == before, "presentation sent no gameplay explosion")
	_director.set_quality(&"low")
	for slot: Node3D in _fx._pool():
		u.check(slot._sheet.mesh == slot.low_mesh and not slot._pulse.visible, "live downgrade")
	_director.set_quality(&"medium")
	for slot: Node3D in _fx._pool():
		u.check(slot._sheet.mesh == slot.medium_mesh, "live mid tier")
	_director.set_quality(_tier)
	_fx.hold(0.1)
	for slot: Node3D in _fx._pool():
		u.check(slot._speed == 0.0, "hold reaches the pool")
	_fx.clear()
	u.check(int(_fx.stats().active) == 0 and int(_fx.stats().scorches) == 0, "clear is immediate")
