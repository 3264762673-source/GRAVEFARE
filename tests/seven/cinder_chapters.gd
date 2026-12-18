extends "res://tests/induction/field_phone.gd"
## Real finger input, charge, transfer, flight, bounce and scan on each
## map. Return to the title mid-plume and verify the next chapter is clean.

const OUT := "res://tmp/seven/cinder/"

var _caster: Node
var _fx: Node
var _scanned: int
var _given: int
var _received: int
var _origin: Vector3
var _current: Node3D
var _first_draw: float
var _previous: WeakRef
var _samples: Array[Dictionary] = []
var _sheet_passes: Array[String] = []


func _run() -> void:
	u = Util.new(self)
	var base: String = ProjectSettings.globalize_path(OUT)
	if u.out_dir.is_empty():
		u.out_dir = base.path_join("transfer")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not (
					home.begins_with(base)
					and OS.get_user_data_dir().begins_with(home + "/")
			)
	):
		u.check(false, "Render with a separate HOME under " + base)
		u.finish("CINDER_CHAPTERS_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1400:
		if not game.boot_loading():
			break
		await process_frame
	var original: StringName = game.graphics.setting
	var flash: float = game.settings.flash_strength
	var detail: bool = game.settings.impact_detail
	game.settings.impact_detail = true
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	_caster = game.get_node("RelayCast")
	_fx = game.get_node("EffectsDirector/ExplosionFX")
	_caster.scanned.connect(_scan)
	_caster.released.connect(_release)
	var bus: Node = root.get_node("CombatEvents")
	bus.explosion.connect(_receipt)
	await _show(1, &"low", 1.0)
	await _show(2, &"medium", 0.38)
	u.check(_scanned == 2 and _received == 2 and _given == 2, "one event per finger release")
	bus.explosion.disconnect(_receipt)
	_caster.scanned.disconnect(_scan)
	_caster.released.disconnect(_release)
	game.settings.flash_strength = flash
	game.settings.impact_detail = detail
	game.graphics.apply(original)
	u.data["takes"] = _samples
	u.finish("CINDER_CHAPTERS_RESULT")


func _scan(at: Vector3, _targets: Array[Node3D]) -> void:
	_scanned += 1
	_origin = at


func _release(_at: Vector3) -> void:
	_given += 1


func _receipt(at: Vector3, size: float) -> void:
	_received += 1
	u.check(at.is_equal_approx(_origin), "scan and release align")
	u.check(is_equal_approx(size, _caster.lamp.reveal_radius), "gameplay radius")
	# Observe the same presentation as the player, before waiting for
	# another physics tick advances the short luminous centre.
	await RenderingServer.frame_post_draw
	var burst: Vector4 = _current.cloud.get_shader_parameter(&"burst")
	_first_draw = burst.x
	u.check(_first_draw >= 0.0 and _first_draw <= 0.035, "first presented frame contains core")
	var image: Image = root.get_texture().get_image()
	var path: String = u.out_dir.path_join("chapter%d_core.png" % _received)
	u.check(image.save_png(path) == OK, "capture on signal")


func _sheet_draw() -> void:
	var sample: MeshInstance3D = level.get_node("GreyBlast/ProofCinder")
	if not sample.is_visible_in_tree():
		return
	var owner: Node3D
	for jet: Node3D in level.get_node("GreyBlast").slots:
		if sample.material_override in [jet.thin, jet.deep]:
			owner = jet
			break
	u.check(owner != null, "offstage material belongs to the current bank")
	if owner == null:
		return
	var view: SubViewport = level.get_node("MonsterPrewarm/View")
	var mask: ColorRect = film.get_node("HudLayer/Film/Shutter")
	var soft: bool = sample.material_override == owner.deep
	_sheet_passes.append("deep" if soft else "thin")
	u.check(film.preparing and paused and mask.color.a >= 0.999, "covered cloud preparation")
	u.check(
			view.render_target_update_mode != SubViewport.UPDATE_DISABLED
			and view.get_camera_3d().is_position_in_frustum(sample.global_position)
			and sample.global_position.y < -30.0,
			"cloud in the hidden view below the level"
	)
	u.check(not owner.is_active() and not owner.visible, "sampled slot has no release during preparation")
	var thin: bool = sample.material_override == owner.thin
	var dry: bool = not level.get_node("GreyBlast").soft_intersections
	var thin_mesh: Mesh = owner.get_node("Sheet").mesh if dry else owner.low_mesh
	u.check(
			(soft and not dry and sample.mesh in [owner.medium_mesh, owner.high_mesh])
			or (thin and sample.mesh == thin_mesh),
			"matching cloud and mesh"
	)


func _show(chapter: int, quality: StringName, flash: float) -> void:
	var start: StringName = StringName(_arg("entry_tier", String(quality)))
	var dry: bool = OS.get_cmdline_user_args().has("dry")
	game.graphics.apply(start)
	game.settings.flash_strength = flash
	game.start_induction(chapter)
	level = game.level
	player = game.player
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	film = level.get_node("Orders")
	var bank: Node3D = level.get_node("GreyBlast")
	if dry:
		bank.soft_intersections = false
	if OS.get_cmdline_user_args().has("skip_raise"):
		bank.prepare_quality_raise = false
	_sheet_passes.clear()
	RenderingServer.frame_post_draw.connect(_sheet_draw)
	for tick: int in 450:
		await process_frame
		film.skip()
		if not film.active:
			break
	await u.frames(6)
	RenderingServer.frame_post_draw.disconnect(_sheet_draw)
	var expected: Array[String] = ["thin"]
	if not dry:
		if start == &"low" and bank.prepare_quality_raise:
			expected.append("deep")
		elif start != &"low":
			expected.push_front("deep")
	u.check(_sheet_passes == expected, "prepared variants on " + str(chapter) + ": " + str(_sheet_passes))
	u.check(game.graphics.tier == start, "retained entry tier")
	if start != quality:
		game.graphics.apply(quality)
		await u.frames(3)
	u.check(not paused and not film.active and _caster._available, "live controls " + str(chapter))
	u.check(not pad.button(&"throw").disabled, "playable charge")
	u.check(bank._primed and not bank.get_node("ProofCinder").visible, "title pass ended")
	u.check(
			bank.get_node("ProofCinder").material_override == bank.slots[0].cloud
			and bank.get_node("ProofCinder").mesh == bank.slots[0].get_node("Sheet").mesh,
			"hidden proof restored to live mesh and material"
	)
	if _previous != null:
		u.check(_previous.get_ref() == null, "chapter change freed the previous pool")
	u.check(_fx._pool() == bank.slots and _fx.stats().active <= 1, "local pool")
	# GameRoot warms one ordinary 740 ms release forty metres below
	# the origin. It must not be tagged or imprint the playable floor.
	for jet: Node3D in bank.slots:
		u.check(not jet.has_pulse() and not jet._contact.visible, "no inherited pulse")
		if jet.is_active():
			u.check(jet.global_position.y < -35.0, "ordinary below-floor rehearsal")
	await u.frames(51)
	u.check(_fx.stats().active == 0, "ordinary rehearsal ends")
	for jet: Node3D in bank.slots:
		u.check(not jet._pulse.visible and not jet._contact.visible, "no inherited light")
	var slot: Node3D = bank.slots[_fx._next]
	_current = slot
	_first_draw = -1.0
	var count: int = _fx.stats().played
	var hot: Vector2 = _point(&"throw")
	_face(player.global_position - player.global_basis.z * 4.2)
	_tap(11, hot, true)
	await u.frames(12)
	_tap(11, hot, false)
	u.check(_caster.lamp.airborne, "live capsule transfer")
	for frame: int in 170:
		await physics_frame
		if _received == chapter:
			break
	u.check(_received == chapter and _scanned == chapter, "one receipt for " + str(chapter))
	u.check(_caster.lamp.rebounds > 0 and not _caster.lamp.airborne, "real floor contact")
	u.check(_fx.stats().played == count + 1 and slot.has_pulse(), "single tagged draw")
	u.check(_fx.stats().active == 1 and _caster.cooldown > 0.0, "one active release")
	u.check(slot.global_position.is_equal_approx(_origin), "glint on the receiver")
	u.check(is_equal_approx(slot._flash, flash), "live brightness preference")
	u.check(slot._pulse.visible == (quality != &"low"), "warm lamp budget")
	u.check(slot.cloud == (slot.thin if dry or quality == &"low" else slot.deep), "live sheet")
	u.check(slot.get_node("Sheet").material_override == slot.cloud, "displayed live material")
	u.check(slot._drop >= 0.0 and slot._contact.visible, "deck lit")
	u.check(bank._targets.is_empty() and bank._scan_frame == -1, "shortlist consumed")
	await u.frames(2)
	await u.screenshot("chapter%d_roll" % chapter)
	u.check(_first_draw >= 0.0, "first draw observed")
	game.pause()
	var age: float = slot._age
	await u.frames(8)
	u.check(paused and is_equal_approx(slot._age, age), "menu pause")
	game.resume()
	await u.frames(19)
	u.check(slot.has_pulse() and slot._age > age and not slot._pulse.visible, "cooled and moving")
	await u.screenshot("chapter%d_clear" % chapter)
	_samples.append(
			{
				"chapter": chapter,
				"entry_tier": start,
				"sheet_passes": _sheet_passes.duplicate(),
				"quality": quality,
				"flash": flash,
				"origin": str(_origin),
				"floor": slot._drop,
				"first_draw_ms": _first_draw * 1000.0,
				"wall": slot._wall,
				"age_before_menu": slot._age,
			}
	)
	game.open_main_menu()
	await u.frames(6)
	# The paused title retains the level until the next selection.
	_previous = weakref(bank)
	for jet: Node3D in bank.slots:
		u.check(not jet.visible and not jet.is_processing(), "pool stopped under menu")
		u.check(jet._pulse.light_energy == 0.0, "no residual lamp")
		u.check(jet._contact.multimesh.visible_instance_count == 0, "no residual fitting")
	u.check(_fx.stats().active == 0, "no old smoke on return")
