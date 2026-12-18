extends "res://tests/seven/day_crush.gd"
## Follow a real hit through physics, the following process calls and presentation.
## The desktop records the gate and the winning request without driving a motor.

var _buzz: Array[Dictionary] = []
var _mix: Node
var _foley: Node
var _silent_bus: StringName
var _enabled: bool
var _tones: Array[StringName] = []


func _walk(rate: int) -> void:
	game.settings.can_save = false
	_silent_bus = StringName(_arg("mute", ""))
	u.check(_silent_bus in [&"", &"SFX", &"Master"], "known bus")
	if _silent_bus in [&"SFX", &"Master"]:
		game.settings.set_volume(_silent_bus, 0.0)
	await super(rate)
	if _foley != null and _mode == "plate":
		# The Dummy mixer advances on a different clock from fixed physics.
		# Let the borrowed spatial voice finish before checking its release.
		var limit: int = Time.get_ticks_msec() + 1200
		while _foley._spatial and Time.get_ticks_msec() < limit:
			await process_frame
		u.check(not _foley._spatial and _foley._contact.stream == _foley._air, "voice returned")
		u.check(
				_foley._contact.volume_db == _foley._wet_db and _foley._contact.pitch_scale == 1.0,
				"spatial gain and pitch restored"
		)


func _start_swing(id: StringName) -> void:
	super(id)
	_mix = _scan.get_node("ImpactSound")
	_foley = level.get_node("FieldSound/Handwork")
	_foley.accent.connect(_on_tone)
	_enabled = "disabled" not in OS.get_cmdline_user_args()
	game.settings.set_value(&"vibration", _enabled)
	pad._next_pulse = 0
	_sample_buzz("swing")


func _on_tone(kind: StringName, _at: Vector3) -> void:
	_tones.append(kind)


func _sample_buzz(phase: String) -> void:
	_buzz.append(
			{
				"phase": phase,
				"event": _frame,
				"physics": Engine.get_physics_frames(),
				"update": Engine.get_process_frames(),
				"draws": Engine.get_frames_drawn(),
				"time": Time.get_ticks_msec(),
				"next": pad._next_pulse,
				"ms": pad._pulse_length,
				"gain": pad._pulse_amplitude,
				"pending": pad._pulse_priority,
				"active": pad._pulse_enabled(),
				"breaks": _mix.breaks,
				"muted": _mix._muted,
				"beacon": _mix.answer.volume_db,
				"body": _mix.get_node("BodyA").volume_db,
				"ring": _foley._spatial,
				"wind": _foley._winding,
				"dry": _foley._local,
				"air": _foley._contact.volume_db,
				"rest": _foley._wet_db,
				"crack": _mix.crack.playing,
				"ping": _mix.answer.playing,
			}
	)


func _land(info: RefCounted) -> void:
	super(info)
	if info.is_melee and info.attacker == player:
		_sample_buzz("contact")


func _pulse_check() -> void:
	if _applied < 0 and _frame >= 0 and player.weapons.swinging and player.weapons._swing_hit_done:
		_sample_buzz("process")
	super()


func _lose_armour() -> void:
	super()
	_sample_buzz("loss")


func _light_relay() -> void:
	super()
	_sample_buzz("relay")


func _observe() -> void:
	super()
	if _applied >= 0 and _frame <= _applied + 1:
		_sample_buzz("draw")


func _review() -> void:
	super()
	if _foley == null or _applied < 0 or _buzz.size() < 4:
		u.check(false, "incomplete contact trace")
		return
	_sample_buzz("end")
	_foley.accent.disconnect(_on_tone)
	u.data["buzz"] = _buzz
	u.data["tones"] = _tones
	u.data["mute"] = _silent_bus
	u.data["enabled"] = _enabled
	u.check(_lag == 0, "one presentation")
	var pair: bool = _order != "alone"
	var hit: bool = _mode != "miss"
	var audible: bool = _silent_bus.is_empty()
	var active: bool = _enabled and (pair or hit)
	var process: Dictionary = _buzz[2 if hit else 1]
	var first: Dictionary = _buzz[-3]
	var ms: int = 66 if pair else 32
	print("BUZZ ", JSON.stringify(first), " ", _tones)
	u.check(process.phase == "process" and first.phase == "draw", "captured the first draw")
	u.check(process.next == 0, "physics has not spent the gate before the other requests")
	u.check(process.pending == (4 if hit and _enabled else -1), "first contact priority")
	u.check(first.active == _enabled and first.pending == -1, "settled by the first draw")
	u.check(first.update == process.update and first.draws == process.draws, "same presentation")
	if hit:
		u.check(_buzz[1].phase == "contact" and _buzz[1].update == first.update, "physics hit")
	if active:
		var strength: float = 1.0 if pair else 0.61
		u.check(first.ms == ms and is_equal_approx(first.gain, strength), "strongest request")
		u.check(first.next >= process.time + 100 and first.next <= first.time + 100, "gate")
	else:
		u.check(first.next == 0, "no request")
	u.check(_buzz[-1].next == first.next and _buzz[-1].pending == -1, "no repeat")
	u.check(first.muted != audible and first.breaks == int(pair and audible), "sound preference")
	if pair and audible:
		u.check(first.beacon == -17.0 and first.body == -9.0, "break has priority")
		u.check(first.crack and first.ping, "both cues started")
	else:
		u.check(not first.crack and not first.ping, "no extra cue")
	u.check(_tones.count(&"metal") == int(_mode == "plate"), "one spatial ring per plate")
	u.check(_buzz[0].wind and _buzz[0].dry, "wind at the start of the cut")
	u.check(not first.wind and not first.dry, "wind released by the contact test")
	if _mode == "plate":
		u.check(first.ring and first.air == first.rest - 6.0, "ring at reduced gain")
