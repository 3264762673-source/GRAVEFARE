extends "res://tests/induction/field_phone.gd"
## Use the real local damage and relay scan paths. No test event emission.
## Run at fixed 15, 30, 60 and 120 Hz to cover both boundary directions.

const BELFRY_PIER := Vector3(34.34, 0.19, 33.90)
const FOUNDRY_PIER := Vector3(26.02, 0.34, 36.26)
var _cue_at: Vector3
var _bank: Node3D
var _relay: Node
var _director: Node
var _fx: Node3D
var _bus: Node
var _damage_count: int = 0
var _release_count: int = 0
var _scan_count: int = 0
var _control: float
var _physics_offsets: Array[int] = []

var _same_tick: Array[int] = []
var _view: Camera3D
var _other: Camera3D


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	_cue_at = BELFRY_PIER if u.data["chapter"] == 1 else FOUNDRY_PIER
	mission.set_physics_process(false)
	player.invulnerable = false
	game.settings.impact_detail = true
	game.settings.flash_strength = 1.0
	_director = game.get_node("EffectsDirector")
	_fx = _director.get_node("ExplosionFX")
	_relay = game.get_node("RelayCast")
	_bus = root.get_node("CombatEvents")
	_bus.player_damaged.connect(_on_damage)
	_bus.explosion.connect(_on_release)
	_relay.scanned.connect(_on_scan)
	_bank = level.get_node("GreyBlast")
	_view = player.camera
	_director.clear()
	_bank._quality(&"high", 1.0)
	var a: Node3D = _pulse()
	_control = a._pulse.light_energy
	u.check(_control > 0.0 and a._halo == 1.0, "pulse alone preserves the light")
	_director.clear()
	u.check(_fx._pool() == _bank.slots, "live station pool")
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_other = rig.get_node("Camera")
	_view.make_current()
	await process_frame
	for first: bool in [true, false]:
		await _steps(first)
		await _miss(first)
		_lifetime(first)
		_guards(first)
		_alternate_view(first)
	_ordinary_flash()
	_reset()
	_break_shell()
	var last: Node3D = _pulse()
	u.check(last._halo == 0.25, "pair before exit")
	game.open_main_menu()
	u.check(last._halo == 1.0 and not last.is_active(), "menu clears priority")
	u.check(
			not RenderingServer.frame_pre_draw.is_connected(last._check_eye),
			"menu releases camera hook"
	)
	await u.frames(3)
	u.check(_release_count == _scan_count, "one scan at every cue")
	u.data["physics_spread"] = _physics_offsets
	u.data["next_update_spread"] = _same_tick
	u.data["prior_energy"] = _control
	u.data["releases"] = _release_count
	u.data["receipts"] = _damage_count
	print(
			"CINDER_PRIORITY physics=",
			_physics_offsets,
			" crossed=",
			_same_tick,
			" source=",
			_control,
			" reduced=",
			_control * 0.25,
			" receipts=",
			_damage_count,
			" scans=",
			_scan_count
	)
	u.finish("CINDER_PRIORITY_RESULT")


func _reset() -> void:
	_view.make_current()
	game.settings.flash_strength = 1.0
	game.settings.impact_detail = true
	_bank.pulse_enabled = true
	_bank.break_halo = 0.25
	_director.clear()
	_bank._quality(&"high", 1.0)
	u.check(_bank._pair_frame == -1 and _bank._pair_jet == null, "empty receipt on clear")


func _pair(first: bool) -> Node3D:
	if first:
		_break_shell()
	var jet: Node3D = _pulse()
	if not first:
		_break_shell()
	return jet


## A normal release can overlap a tagged scan. It uses a different sheet
## and clock, but both must obey the same accessibility preference.
func _ordinary_flash() -> void:
	_reset()
	var tagged: Node3D = _pulse()
	var at: Vector3 = _cue_at + Vector3(0.4, 0.2, 0.0)
	var plain: Node3D = _bank.slots[_fx._next]
	_fx.play(at, 3.5)
	u.check(not plain.has_pulse() and plain._pulse.visible, "ordinary lamp at full power")
	u.check(tagged._retired, "only the newest nearby lamp shines")
	var energy: float = plain._pulse.light_energy
	plain.set_speed(0.0)
	game.settings.set_value(&"flash_strength", 0.5)
	u.check(is_equal_approx(plain._pulse.light_energy, energy * 0.5), "held lamp halves")
	u.check(plain._material.get_shader_parameter(&"flare") == 0.5, "held core follows lamp")
	game.settings.set_value(&"flash_strength", 0.0)
	u.check(not plain._pulse.visible and plain._pulse.light_energy == 0.0, "held lamp off")
	u.check(plain._material.get_shader_parameter(&"flare") == 0.0, "hot core off")
	u.check(plain._sheet.visible and plain.is_active() and plain._age == 0.0, "mist held")
	game.settings.set_value(&"flash_strength", 1.0)
	plain.set_speed(1.0)
	plain.quality(&"low")
	plain.quality(&"high")
	u.check(not plain._pulse.visible, "raising quality cannot relight the old sample")
	plain._process(0.75)
	u.check(not plain.is_active(), "ordinary smoke keeps its own clock")
	_reset()
	game.settings.flash_strength = 0.0
	game.settings.impact_detail = false
	for i: int in _bank.slots.size():
		var quiet: Node3D = _pulse()
		u.check(not quiet.has_pulse() and not quiet._pulse.visible, "quiet fallback %d" % i)
		u.check(quiet._material.get_shader_parameter(&"flare") == 0.0, "cool fallback %d" % i)
	game.settings.flash_strength = 1.0
	var next: Node3D = _pulse()
	u.check(next._pulse.visible and next._material.get_shader_parameter(&"flare") == 1.0,
			"reuse restores the next onset")


func _steps(first: bool) -> void:
	_reset()
	await process_frame
	await physics_frame
	var tick: int = Engine.get_physics_frames()
	var stamp: int = Engine.get_process_frames()
	var jet: Node3D
	if first:
		_break_shell()
	else:
		jet = _pulse()
	await process_frame
	u.check(stamp == Engine.get_process_frames(), "same update")
	_physics_offsets.append(Engine.get_physics_frames() - tick)
	if first:
		jet = _pulse()
	else:
		_break_shell()
	u.check(is_equal_approx(jet._pulse.light_energy, _control * 0.25), "same view pairing")
	u.check(jet._halo == 0.25 and jet._flash == 1.0, "only the rim changes")
	u.check(jet._contact.visible and jet._patches == 2, "floor and pier remain")
	var marks: Vector3 = jet.cloud.get_shader_parameter(&"pulse")
	u.check(marks.x == 1.0 and marks.z == 1.0, "centre and smoke retained")
	u.check(_bank._pair_frame == -1 and _bank._pair_jet == null, "single-use pair")
	var arc: Dictionary = game.hud._arcs.back()
	u.check(arc.crack > 0.0 and arc.dir.dot(-player.global_basis.x) > 0.99, "real left fracture")
	var second: Node3D = _pulse()
	u.check(
			second._halo == 1.0 and second._pulse.light_energy == _control,
			"same-frame next pulse clear"
	)
	u.check(jet._retired and not jet._pulse.visible, "the old smoke still yields to the new pulse")


func _miss(first: bool) -> void:
	_reset()
	await process_frame
	await physics_frame
	await process_frame
	var tick: int = Engine.get_physics_frames()
	var stamp: int = Engine.get_process_frames()
	var jet: Node3D
	if first:
		_break_shell()
	else:
		jet = _pulse()
	await process_frame
	u.check(stamp < Engine.get_process_frames(), "different update")
	_same_tick.append(Engine.get_physics_frames() - tick)
	if first:
		jet = _pulse()
	else:
		_break_shell()
	u.check(jet._halo == 1.0, "crossing an update expires the window")


func _lifetime(first: bool) -> void:
	_reset()
	var jet: Node3D = _pair(first)
	var lamp: float = jet._pulse.light_energy
	for tier: StringName in [&"low", &"medium", &"high"]:
		_bank._quality(tier, 1.0)
		var hot: float = jet.cloud.get_shader_parameter(&"halo")
		var stone: float = jet._salt.get_shader_parameter(&"halo")
		u.check(hot == 0.25 and stone == 0.25, "retained tier switch " + tier)
		u.check(jet._pulse.visible == (tier != &"low"), "lamp policy " + tier)
		u.check(jet._contact.multimesh.visible_instance_count == 2, "two real patches " + tier)
	u.check(jet._pulse.light_energy == lamp, "no compounding across tier changes")
	jet.set_speed(0.0)
	jet._process(0.4)
	u.check(jet._age == 0.0 and jet._halo == 0.25, "presentation hold")
	jet.set_speed(1.0)
	jet._process(0.26)
	u.check(jet._halo == 1.0 and not jet._pulse.visible, "no lingering light or recovery pulse")
	u.check(not RenderingServer.frame_pre_draw.is_connected(jet._check_eye), "camera guard retired")
	jet._process(0.34)
	var marks: Vector3 = jet.cloud.get_shader_parameter(&"pulse")
	u.check(is_equal_approx(jet._age, 0.60) and marks.z == 1.0, "600 ms ash unaffected")
	jet._process(0.891)
	u.check(jet.has_pulse(), "lifetime retained")
	jet._process(0.012)
	u.check(not jet.is_active() and not jet._contact.visible and jet._halo == 1.0, "clean stop")
	_reset()
	var late: Node3D = _pulse()
	late._draw_at(0.086)
	var prior: Vector4 = late.cloud.get_shader_parameter(&"burst")
	var prior_light: float = late._pulse.light_energy
	_break_shell()
	u.check(prior == late.cloud.get_shader_parameter(&"burst"), "late break never seeks the clock")
	u.check(
			is_equal_approx(late._pulse.light_energy, prior_light * 0.25),
			"late match scales current light"
	)
	var original: float = late.pulse_seconds
	late.pulse_seconds = 0.32
	late._draw_at(0.26)
	u.check(late._halo == 0.25 and late._pulse.visible, "longer tuned light cannot pop back")
	late._draw_at(0.33)
	u.check(late._halo == 1.0 and not late._pulse.visible, "release after extended light")
	late.pulse_seconds = original


func _guards(first: bool) -> void:
	_reset()
	game.settings.flash_strength = 0.0
	var muted: Node3D = _pair(first)
	u.check(
			muted._flash == 0.0 and muted._halo == 1.0 and muted._pulse.light_energy == 0.0,
			"no extra flash"
	)
	game.settings.flash_strength = 1.0
	u.check(_pulse()._halo == 1.0, "muted match consumes its receipt")
	_reset()
	game.settings.flash_strength = 0.38
	var soft: Node3D = _pair(first)
	u.check(
			is_equal_approx(soft._pulse.light_energy, _control * 0.38 * 0.25),
			"preference multiplied once"
	)
	_reset()
	game.settings.impact_detail = false
	var plain: Node3D = _pair(first)
	u.check(plain._halo == 1.0 and not plain.has_pulse(), "ordinary path unchanged")
	_reset()
	_bank.break_halo = 0.0
	var silent: Node3D = _pair(first)
	u.check(
			silent._halo == 0.0 and silent._pulse.light_energy == 0.0 and silent._flash == 1.0,
			"rim off keeps core"
	)
	_reset()
	_bank.break_halo = 1.0
	var ignored: Node3D = _pair(first)
	u.check(ignored._halo == 1.0 and ignored._pulse.light_energy == _control, "optional bypass")
	for interrupt: int in [
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
		Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		Node.NOTIFICATION_APPLICATION_PAUSED,
	]:
		_reset()
		_break_shell()
		_bank.notification(interrupt)
		u.check(_pulse()._halo == 1.0, "cleared after focus or OS interruption")
	_reset()
	_break_shell()
	paused = true
	paused = false
	u.check(_pulse()._halo == 1.0, "same update pause cancels a pending break")
	_reset()
	_break_shell()
	_director.clear()
	u.check(_pulse()._halo == 1.0, "restart cancels pending break")
	_reset()
	_break_shell()
	_bank.pulse_enabled = false
	_bank.pulse_enabled = true
	u.check(_pulse()._halo == 1.0, "toggle cancels pending break")
	for armor: float in [20.0, 0.0]:
		_reset()
		player.set_armor_capacity(armor)
		player.take_damage(1.0, player.global_position + Vector3.LEFT, &"xeno")
		u.check(not player.shell_broken and _pulse()._halo == 1.0, "unbroken armour or body only")
	_reset()
	_break_shell()
	_director.clear()
	player.invulnerable = true
	var count: int = _damage_count
	player.take_damage(100.0, player.global_position + Vector3.LEFT, &"xeno")
	u.check(count == _damage_count and _pulse()._halo == 1.0, "stale break cannot be polled")
	player.invulnerable = false


func _alternate_view(first: bool) -> void:
	_reset()
	_other.make_current()
	var foreign: Node3D = _pair(first)
	u.check(foreign._halo == 1.0, "non-player camera ignored")
	_reset()
	var jet: Node3D = _pair(first)
	u.check(
			jet._halo == 0.25 and RenderingServer.frame_pre_draw.is_connected(jet._check_eye),
			"temporary eye check"
	)
	_other.make_current()
	jet._draw_at(0.0)
	u.check(
			jet._halo == 1.0 and jet._pulse.light_energy == _control,
			"foreign camera does not inherit"
	)
	_view.make_current()
	jet._draw_at(0.0)
	u.check(jet._halo == 1.0, "no replay on camera return")
	_reset()
	var waiting: Node3D
	if first:
		_break_shell()
	else:
		waiting = _pulse()
	_other.make_current()
	if first:
		waiting = _pulse()
	else:
		_break_shell()
	u.check(waiting._halo == 1.0 and _bank._pair_frame == -1, "pair cannot straddle cameras")


func _pulse() -> Node3D:
	var jet: Node3D = _bank.slots[_fx._next]
	var count: int = _release_count
	var scans: int = _scan_count
	_relay._pulse(_cue_at)
	u.check(count + 1 == _release_count and scans + 1 == _scan_count, "single real receipt")
	u.check(jet.is_active() and jet.global_position.is_equal_approx(_cue_at), "local event")
	return jet


func _break_shell() -> void:
	var hp: float = player.health
	var count: int = _damage_count
	player.set_armor_capacity(10.0)
	player.take_damage(11.0, player.global_position - player.global_basis.x, &"xeno")
	u.check(player.shell_broken and player.armor_loss == 10.0, "real shell loss")
	u.check(player.health_loss == 1.0 and hp - player.health == 1.0, "real body loss")
	u.check(_damage_count == count + 1, "single damage receipt")


func _on_damage(_value: float, _from: Vector3, _source: StringName) -> void:
	_damage_count += 1


func _on_scan(_point: Vector3, _targets: Array[Node3D]) -> void:
	_scan_count += 1


func _on_release(_point: Vector3, _radius: float) -> void:
	_release_count += 1
