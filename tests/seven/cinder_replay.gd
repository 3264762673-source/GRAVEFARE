extends "res://tests/seven/spanwatch_pulse.gd"
## Rehearse a single real relay scan at the first east pier. The player
## camera, post stack and UI are deliberately absent from this survey.
## Three cameras inspect exactly the same pose and release at each instant.

const CUE := Vector3(34.34, 0.19, 33.90)
const VANTAGE: Dictionary[String, Vector3] = {
	"front": Vector3(29.02, 1.56, 33.73),
	"pier": Vector3(41.66, 1.27, 34.30),
	"aisle": Vector3(36.34, 1.55, 38.84),
}
const FRAMES: Array[int] = [0, 29, 53, 86, 140, 232, 450, 600, 930, 1280, 1491]
const WALK := Vector3(0.68, -0.19, 1.49)
const SPEED := Vector3(0.0, 0.0, -1.49 / 0.6)
const BASE := "res://tmp/seven/cinder/"
var _actor: CharacterBody3D
var _slot: Node3D
var _anim: AnimationPlayer
var _skin: Skeleton3D
var _scans: int
var _releases: int
var _marked: bool
var _prior: bool
var _timing: bool
var _dry: bool
var _sparse: bool
var _tier: StringName = &"low"
var _flash: float = 1.0
var _data: Dictionary[String, Dictionary] = {}


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path(BASE + "review")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_prior = args.has("prior")
	_timing = args.has("timed")
	_sparse = args.has("sparse")
	_dry = args.has("dry")
	_flash = 0.0 if args.has("dim") else 1.0
	for tier: StringName in [&"medium", &"high"]:
		if args.has(tier):
			_tier = tier
	var rendered: bool = DisplayServer.get_name() != "headless"
	# First-use runs must enter directly through the game's title. Loading
	# the fixture first would populate caches before the real warmup.
	if not _timing:
		var stage: Node3D = load("res://tests/seven/pulse_receivers.tscn").instantiate()
		root.add_child(stage)
		_bank = stage.get_node("GreyBlast")
		await u.frames(4)
		u.check(_bank.has_method(&"_take_scan") != _prior, "intended version")
		await _exercise()
		if not _prior:
			await _transitions()
		stage.free()
	else:
		u.check(rendered, "timed mode requires a rendered window")
	if rendered:
		await _replay()
	u.data["samples"] = _data
	u.finish("CINDER_REPLAY_RESULT")


func _transitions() -> void:
	var a: Node3D = _bank.slots[0]
	var b: Node3D = _bank.slots[1]
	var at := Vector3(0.0, 0.19, 0.0)
	var rate: float = Engine.time_scale
	_bank._quality(&"high", 1.0)
	u.check(a.cloud == a.deep and b.cloud != a.cloud, "independent materials")
	u.check(
			_bank.get_node("ProofCinder").material_override.shader == a.deep.shader,
			"warm the chosen variant"
	)
	for hz: int in [30, 60, 120]:
		var dt: float = 1.0 / hz
		_bank.prime_pulse(at)
		a.play(at, 5.5, 1.1, 0.34, 318)
		u.check(
				a._sheet.material_override == a.deep and a._patches == 2,
				"two stationary receivers"
		)
		Engine.time_scale = 0.05
		a._process(dt)
		u.check(is_equal_approx(a._age, dt), "slow entry " + str(hz))
		var burst: Vector4 = a.cloud.get_shader_parameter(&"burst")
		u.check(burst.x <= 0.0181, "first frame preserves the core")
		Engine.time_scale = 1.0
		a._process(dt * 0.05)
		u.check(is_equal_approx(a._age, dt * 2.0), "slow exit " + str(hz))
		Engine.time_scale = 0.05
		a._process(dt)
		paused = true
		Engine.time_scale = 1.0
		var before: float = a._age
		await u.frames(3)
		u.check(before == a._age, "pause halts cloud and lamp")
		paused = false
		a._process(dt)
		u.check(is_equal_approx(a._age, before + dt), "no pause debt after slow exit")
		_bank.prime_pulse(at)
		b.play(at, 5.5, 1.1, 0.34, 150)
		u.check(not a._pulse.visible and b._pulse.visible, "one lamp remains")
		var pulse: Vector3 = a.cloud.get_shader_parameter(&"pulse")
		u.check(pulse.x == 0.0 and pulse.z < 0.61, "retiring smoke yields immediately")
		a._draw_at(a._age + 0.082)
		pulse = a.cloud.get_shader_parameter(&"pulse")
		u.check(pulse.z == 0.0, "prior cloud retired within 82 ms")
		_bank.soft_intersections = false
		u.check(b.cloud == b.thin and b._sheet.mesh == b.high_mesh, "no-depth override")
		_bank.soft_intersections = true
		u.check(b.cloud == b.deep and b._sheet.material_override == b.deep, "restore soft edges")
		_bank._quality(&"low", 0.5)
		u.check(b._sheet.material_override == b.thin and not b._pulse.visible, "low during release")
		var cuts: PackedVector4Array = b.thin.get_shader_parameter(&"cuts")
		u.check(cuts.size() == 6 and cuts[4].z < 0.75, "pier still blocks the low sheet")
		_bank._quality(&"high", 1.0)
		_bank.pulse_enabled = false
		u.check(a._contact.multimesh.visible_instance_count == 0 and not b.is_processing(), "stop")
		_bank.pulse_enabled = true
		a.play(at, 5.5, 1.1, 0.34, 310)
		u.check(a._sheet.material_override == a._material, "ordinary release restored")
		a.stop()
	Engine.time_scale = rate
	_bank.prime_pulse(at)
	a.play(at, 5.5, 1.1, 0.34, 22)
	b.play(at + Vector3.RIGHT * 4.0, 2.0, 1.1, 0.34, 23)
	u.check(a._pulse.visible and not b.has_pulse(), "remote event leaves this bank alone")
	b.play(at + Vector3.RIGHT * 0.7, 2.0, 1.1, 0.34, 24)
	u.check(not a._pulse.visible and not b.has_pulse(), "nearby ordinary event gets priority")
	a.stop()
	b.stop()
	var targets: Array[Node3D] = [a]
	_bank._scan(at, targets)
	u.check(_bank._take_scan(at + Vector3.RIGHT).is_empty(), "wrong point cannot borrow a mask")
	u.check(_bank._take_scan(at).size() == 1, "same frame scan")
	u.check(_bank._take_scan(at).is_empty(), "single-use scan")
	_bank._scan(at, targets)
	await u.frames(3)
	u.check(_bank._targets.is_empty() and _bank._take_scan(at).is_empty(), "stale scan cleared")
	_bank._scan(at, targets)
	_bank.pulse_enabled = false
	u.check(_bank._take_scan(at).is_empty(), "disabling drops pending actors")
	_bank.pulse_enabled = true


func _replay() -> void:
	var scratch: String = ProjectSettings.globalize_path(BASE)
	var home: String = OS.get_environment("HOME")
	if not (home.begins_with(scratch) and OS.get_user_data_dir().begins_with(home + "/")):
		u.check(false, "Use an isolated HOME under " + scratch)
		return
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1400:
		if not game.boot_loading():
			break
		await process_frame
	var old: StringName = game.graphics.setting
	game.graphics.apply(_tier)
	u.check(game.graphics.tier == _tier, "requested quality")
	game.settings.impact_detail = true
	game.settings.flash_strength = _flash
	game.start_induction(1)
	var level: Node3D = game.level
	var film: Node = level.get_node("Orders")
	for tick: int in 540:
		await process_frame
		film.skip()
		if not film.active:
			break
	await u.frames(3)
	u.check(not film.active and game.player.camera.current, "opening returned control")
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	paused = true
	var layers: int = root.canvas_cull_mask
	root.canvas_cull_mask = 0
	var post: Node = game._v2_post_fx
	post.grade_enabled = false
	post._apply_grade()
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.fov = 59.0
	_lens.make_current()
	_aim("front")
	_actor = load("res://game/induction/creatures/FieldXeno.tscn").instantiate()
	level.add_child(_actor)
	_actor.set_physics_process(false)
	_actor.global_position = CUE + WALK
	_actor.target = game.player
	_actor.velocity = SPEED
	_actor._set_state(&"chase")
	_anim = _actor.get_node("Model/AnimationPlayer")
	_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_skin = _actor.get_node("Model/Model/Armature/Skeleton3D")
	_skin.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_animate(0.0, 0.14)
	await u.frames(3)
	_bank = level.get_node("GreyBlast")
	u.check(_bank.has_method(&"_take_scan") != _prior, "intended field version")
	if _dry:
		_bank.soft_intersections = false
	var cast: Node = game.get_node("RelayCast")
	cast.scanned.connect(_scan_event)
	var bus: Node = root.get_node("CombatEvents")
	bus.explosion.connect(_release_event)
	var fx: Node3D = game.get_node("EffectsDirector/ExplosionFX")
	fx.clear()
	_slot = _bank.slots[fx._next]
	u.check(_bank._primed and not _bank.get_node("Proof").visible, "original proof hidden")
	if not _prior:
		u.check(not _bank.get_node("ProofCinder").visible, "cloud proof hidden")
	fx._rng.seed = 240101
	# First use belongs to the active room's output format. Switching
	# glow forces different Compatibility shaders on desktop GL. The
	# grade-free survey uses the alternate target only after this sample.
	u.data["entry_glow"] = _lens.get_world_3d().environment.glow_enabled
	await _dispatch(cast)
	_lens.environment = level.get_node("WorldEnvironment").environment.duplicate()
	_lens.environment.glow_enabled = false
	_lens.environment.adjustment_enabled = false
	u.data["study_glow"] = _lens.environment.glow_enabled
	u.check(_scans == 1 and _marked and _releases == 1, "one scan and its single release")
	u.check(_slot.has_pulse() and fx.stats().active == 1, "current field pool")
	u.check(_slot._wall and _slot._drop > 0.0, "pier and deck")
	u.check(_slot._pulse.visible == (_tier != &"low" and _flash > 0.0), "lamp policy")
	if not _prior:
		u.check(_slot._room.normal.x < -0.98, "stone pier selected instead of the low cover")
		u.check((_slot.cloud == _slot.thin) == (_tier == &"low" or _dry), "rendered path")
		u.data["depth"] = _slot.cloud == _slot.deep
		u.data["foot"] = str(_slot._room.foot)
		u.data["cuts"] = str(_slot._room.cuts)
	if not _prior and _flash > 0.0:
		u.check(_slot._room.actor == _actor, "confirmed glint follows the running mask")
		u.check(_slot._contact.multimesh.visible_instance_count == 3, "three receivers in one draw")
	u.data["angle"] = _slot._turn
	u.data["tier"] = _tier
	u.data["weight"] = _flash
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["system"] = OS.get_name() + " " + OS.get_version()
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["size"] = str(root.size)
	u.data["internal"] = str((Vector2(root.size) * root.scaling_3d_scale).floor())
	u.data["msaa_3d"] = root.msaa_3d
	u.data["scale"] = root.scaling_3d_scale
	var last: float = 0.0
	var ankle: int = _skin.find_bone("LeftFoot")
	var planted: Quaternion = _skin.get_bone_pose_rotation(ankle)
	var swing: float = 0.0
	for ms: int in FRAMES:
		var age: float = ms * 0.001
		_animate(age, age - last)
		last = age
		swing = maxf(swing, planted.angle_to(_skin.get_bone_pose_rotation(ankle)))
		if ms == 600:
			u.check(absf(_actor.global_position.z - CUE.z) < 0.01, "actor crosses at 600 ms")
		for angle: String in VANTAGE:
			await _measure(angle, ms)
		if ms == 600:
			# Keep the same world-space gait and smoke. Turn the front
			# camera so the clear reticle cannot hide a dense lower fold.
			await _measure("front", ms, true)
	u.check(swing > 0.04, "active gait")
	u.data["ankle_deg"] = rad_to_deg(swing)
	_assess()
	await _cross_camera()
	u.check(_scans == 1 and _releases == 1 and _slot._age == 0.0, "one paused event throughout")
	if OS.get_cmdline_user_args().has("budget"):
		await _budget(fx)
	fx.clear()
	u.check(not _slot.visible and not _slot._contact.visible, "clear resets slot")
	bus.explosion.disconnect(_release_event)
	cast.scanned.disconnect(_scan_event)
	root.canvas_cull_mask = layers
	_actor.queue_free()
	game.open_main_menu()
	game.graphics.apply(old)
	await u.frames(5)


## Observe first use after the real title warmup. Measure presentation
## intervals without readbacks, a fixed timestep or a synthetic second pulse.
func _dispatch(cast: Node) -> void:
	var cap: int = Engine.max_fps
	var before: Array[float] = []
	var after: Array[float] = []
	var previous: int = 0
	if _timing:
		u.check(not OS.get_cmdline_args().has("--fixed-fps"), "uncapped first-use clock")
		Engine.max_fps = 0
		for frame: int in 56:
			await RenderingServer.frame_post_draw
			var now: int = Time.get_ticks_usec()
			if frame >= 24:
				before.append((now - previous) * 0.001)
			previous = now
	var start: int = Time.get_ticks_usec()
	cast._pulse(CUE)
	u.data["dispatch_usec"] = Time.get_ticks_usec() - start
	if _timing:
		for frame: int in 14:
			await RenderingServer.frame_post_draw
			var now: int = Time.get_ticks_usec()
			after.append((now - previous) * 0.001)
			previous = now
		Engine.max_fps = cap
		before.sort()
		u.data["startup"] = {
			"prior_p50_ms": before[15],
			"prior_p95_ms": before[30],
			"prior_peak_ms": before[-1],
			"first_three_ms": after.slice(0, 3),
			"first_three_peak_ms": after.slice(0, 3).max(),
			"first_fourteen_ms": after,
		}


## Optional isolated visual cost test, after the single-event review.
## Reopen the render pool directly at the same position. Do not add a
## second gameplay scan, a synthetic combat signal, capture or audio cue.
func _budget(fx: Node3D) -> void:
	var cap: int = Engine.max_fps
	Engine.max_fps = 0
	u.check(not OS.get_cmdline_args().has("--fixed-fps"), "uncapped warm interval")
	var survey: Environment = _lens.environment
	_lens.environment = null
	_aim("front")
	_animate(0.0, 0.0)
	fx.clear()
	_slot = _bank.slots[fx._next]
	fx._rng.seed = 240101
	var timing: Array[Dictionary] = []
	var passes: Array[String] = ["empty", "pool", "no_sheet", "no_contact"]
	if _tier != &"low":
		passes.append("no_lamp")
	if u.data["entry_glow"]:
		passes.append("no_glow")
	for label: String in passes:
		var sample: Array[float] = []
		var first: Array[float] = []
		var peak: int = 0
		if label == "no_glow":
			_lens.environment = survey
		if label == "pool":
			# Reuse the normal room output for the second visual. Include
			# dispatch in the first measured interval as for the first draw.
			await RenderingServer.frame_post_draw
		var previous: int = Time.get_ticks_usec()
		if label == "pool":
			if not _prior:
				var targets: Array[Node3D] = [_actor]
				_bank._scan(CUE, targets)
			_bank.prime_pulse(CUE, _flash)
			fx.play(CUE, game.get_node("RelayCast/Lumen").reveal_radius)
			u.data["second_visual_usec"] = Time.get_ticks_usec() - previous
			u.check(_slot.has_pulse() and _slot._turn == u.data["angle"], "matched repeat")
		_slot._sheet.visible = label != "no_sheet"
		for step: int in 216:
			if label != "empty":
				_slot._draw_at(float(step % 24) / 60.0)
				if label == "no_contact":
					_slot._contact.hide()
				if label == "no_lamp":
					_slot._pulse.hide()
			await RenderingServer.frame_post_draw
			var now: int = Time.get_ticks_usec()
			if step < 3:
				first.append((now - previous) * 0.001)
			if step >= 24:
				sample.append((now - previous) * 0.001)
				peak = maxi(
						peak,
						root.get_render_info(
								Viewport.RENDER_INFO_TYPE_VISIBLE,
								Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
						)
				)
			previous = now
		sample.sort()
		timing.append(
				{
					"pass": label,
					"first_ms": first,
					"p50_ms": sample[95],
					"p95_ms": sample[182],
					"p99_ms": sample[190],
					"worst_ms": sample[-1],
					"peak_draws": peak,
				}
		)
	u.data["budget"] = timing
	_slot._sheet.show()
	Engine.max_fps = cap
	u.check(_scans == 1 and _releases == 1, "visual timing never replays a gameplay event")


func _scan_event(at: Vector3, targets: Array[Node3D]) -> void:
	_scans += 1
	_marked = targets.has(_actor) and at.is_equal_approx(CUE)


func _release_event(at: Vector3, radius: float) -> void:
	_releases += 1
	u.check(at.is_equal_approx(CUE) and radius > 2.0, "world location and scale")


func _aim(angle: String) -> void:
	_lens.look_at_from_position(VANTAGE[angle], CUE + Vector3.UP * 0.58, Vector3.UP)


func _animate(t: float, dt: float) -> void:
	_actor.global_position = CUE + WALK + SPEED * t
	_actor._state_time = t + 0.14
	_anim.advance(dt)
	_skin.advance(dt)


func _read() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _save(img: Image, key: String) -> void:
	if _sparse and key not in ["front_0000", "pier_0000", "front_0086", "front_0600"]:
		return
	u.check(img.save_png(u.out_dir.path_join(key + ".png")) == OK, "saved " + key)


func _measure(angle: String, ms: int, off_axis: bool = false) -> void:
	_aim(angle)
	if off_axis:
		_lens.look_at(CUE + Vector3(0.0, 0.58, -2.1), Vector3.UP)
	_slot.show()
	_slot._sheet.show()
	_slot._draw_at(ms * 0.001)
	var batch: MultiMesh = _slot._contact.multimesh
	var key: String = "%s_%04d" % ["off_axis" if off_axis else angle, ms]
	await RenderingServer.frame_post_draw
	var live: Image = await _read()
	var lights: Array = _lights_in_view(_lens)
	_slot._sheet.hide()
	var bounce: Image = await _read()
	_slot.hide()
	var bare: Image = await _read()
	var plume: Dictionary = _coverage(bounce, live)
	var row: Dictionary = _coverage(bare, live)
	row["lights"] = lights[0]
	row["cards"] = batch.visible_instance_count
	row["centre"] = plume.sight
	row["plume"] = plume.changed
	row["core"] = _delta(bounce, live, CUE, 0.14)
	if ms == 0 or ms == 86 or ms == 232:
		for index: int in batch.visible_instance_count:
			var p: Vector3 = CUE + batch.get_instance_transform(index).origin
			var label: String = ["deck", "foot", "mask"][index]
			row[label] = _delta(bare, bounce, p, 0.10 if index == 2 else 0.21)
	if ms == 232 and angle == "pier":
		# At this instant the uninterrupted wave would have crossed the
		# east face, which is 4.66 metres past the event.
		var rear := Vector3(39.56, 0.13, CUE.z)
		u.check(_lens.is_position_in_frustum(rear), "rear floor probe on screen")
		row["rear_ripple"] = _delta(bounce, live, rear, 0.19, true)
	if ms == 600 and angle == "front":
		_actor.hide()
		var room: Image = await _read()
		_actor.show()
		row.merge(_legs(room, bare, live))
		_save(bare, key + "_no_smoke")
	if ms == 0 and angle == "front":
		_save(bare, "front_0000_no_light")
		_save(bounce, "front_0000_light")
	if angle == "front" or ms in [0, 86, 232, 600]:
		_save(live, key)
	u.check(lights[0] < lights[2], key + " light budget")
	u.check(row.clipped < 0.03, key + " no wash")
	if ms >= 140:
		u.check(row.centre < 2.0, key + " clear centre")
	_data[key] = row
	_slot.show()
	_slot._sheet.show()


## Sweep the camera through the volume and away from the pulse, then
## beyond its maximum draw distance. The same event stays frozen in world space.
func _cross_camera() -> void:
	var peak: float = 0.0
	for step: int in range(-4, 5):
		var eye := CUE + Vector3(step * 0.32, 0.71, 0.0)
		_lens.look_at_from_position(eye, eye + Vector3.RIGHT, Vector3.UP)
		_slot._draw_at(0.232)
		var lit: Image = await _read()
		_slot._sheet.hide()
		var base: Image = await _read()
		_slot._sheet.show()
		var row: Dictionary = _coverage(base, lit)
		peak = maxf(peak, row.changed)
		u.check(row.sight < 2.0, "sight through pulse " + str(step))
		u.check(row.changed < 0.32, "no screen-covering card " + str(step))
	u.data["peak_crossing"] = peak
	for facing: String in ["away", "far"]:
		var eye: Vector3 = CUE + Vector3(-3.6, 1.4, 0.0)
		if facing == "far":
			eye = CUE + Vector3(0.0, 1.4, 37.0)
		var target: Vector3 = CUE if facing == "far" else eye + Vector3.LEFT
		_lens.look_at_from_position(eye, target, Vector3.UP)
		_slot._draw_at(0.086)
		var lit: Image = await _read()
		_slot._sheet.hide()
		var base: Image = await _read()
		_slot._sheet.show()
		var row: Dictionary = _coverage(base, lit)
		u.data[facing] = row
		u.check(row.changed < 0.001, "no sheet visible " + facing)


func _delta(a: Image, b: Image, p: Vector3, metres: float, absolute: bool = false) -> float:
	var scale: Vector2 = Vector2(b.get_size()) / root.get_visible_rect().size
	var at: Vector2 = _lens.unproject_position(p) * scale
	var offset: Vector2 = _lens.unproject_position(p + _lens.global_basis.x * metres) * scale
	var r: int = maxi(3, roundi(at.distance_to(offset)))
	var value: float = 0.0
	var n: int = 0
	for y: int in range(maxi(0, int(at.y) - r), mini(b.get_height(), int(at.y) + r + 1)):
		for x: int in range(maxi(0, int(at.x) - r), mini(b.get_width(), int(at.x) + r + 1)):
			if Vector2(x, y).distance_squared_to(at) > r * r:
				continue
			var diff: Color = b.get_pixel(x, y) - a.get_pixel(x, y)
			if absolute:
				value += (absf(diff.r) + absf(diff.g) + absf(diff.b)) * 85.0
			else:
				value += maxf(0.0, (diff.r + diff.g + diff.b) * 85.0)
			n += 1
	return value / maxf(1, n)


## The no-actor exposure gives the actual silhouette, including feet. Test
## only those pixels in the lower 85 cm that differ from the empty stage.
func _legs(empty: Image, actor: Image, live: Image) -> Dictionary:
	var p: Vector3 = _actor.global_position
	var scale: Vector2 = Vector2(live.get_size()) / root.get_visible_rect().size
	var toe: Vector2 = _lens.unproject_position(p) * scale
	var knee: Vector2 = _lens.unproject_position(p + Vector3.UP * 0.85) * scale
	var width: int = ceili(toe.distance_to(knee) * 0.76)
	var body: int = 0
	var clear: int = 0
	var nearest: float = INF
	var midpoint: Vector2 = Vector2(live.get_size()) * 0.5
	for y: int in range(maxi(0, int(knee.y)), mini(live.get_height(), int(toe.y) + 2)):
		for x: int in range(
				maxi(0, int(toe.x) - width),
				mini(live.get_width(), int(toe.x) + width)
		):
			var a: Color = actor.get_pixel(x, y)
			var diff: Color = a - empty.get_pixel(x, y)
			if (absf(diff.r) + absf(diff.g) + absf(diff.b)) * 85.0 < 12.0:
				continue
			body += 1
			nearest = minf(nearest, midpoint.distance_to(Vector2(x, y)))
			diff = a - live.get_pixel(x, y)
			clear += int((absf(diff.r) + absf(diff.g) + absf(diff.b)) * 85.0 < 10.0)
	return {
		"lower_pixels": body,
		"unchanged": float(clear) / maxf(1.0, body),
		"reticle_distance": nearest / live.get_height() if body else 0.0,
	}


func _assess() -> void:
	var front: Dictionary = _data["front_0000"]
	var rear: Dictionary = _data["pier_0000"]
	var walk: Dictionary = _data["front_0600"]
	var outside: Dictionary = _data["off_axis_0600"]
	if _flash > 0.0:
		u.check(front.core > 15.0 and rear.core < front.core * 0.1, "core hidden behind pier")
		u.check(front.deck > 2.0 and front.foot > 2.0, "deck and pier pick up light")
		if not _prior:
			u.check(front.get("mask", 0.0) > 1.0, "mask catches the same glint")
	else:
		u.check(front.deck < 2.0 and front.foot < 2.0 and front.cards == 2, "no flash reflection")
		u.check(_data["front_0086"].foot < 1.0, "dim mode has no delayed colour on the pillar")
	if not _prior:
		u.check(_data["pier_0232"].rear_ripple < 1.0, "dust does not reappear behind the pier")
	u.check(walk.lower_pixels > 60 and walk.unchanged > 0.8, "feet survive the 600 ms crossing")
	u.check(outside.reticle_distance > 0.15, "whole lower silhouette outside the reticle fade")
	u.check(outside.lower_pixels > 60 and outside.unchanged > 0.8, "feet survive off axis")
	u.check(_data["front_0086"].plume > _data["front_0600"].plume, "cloud clears low")
