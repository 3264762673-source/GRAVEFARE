extends "res://tests/seven/day_sweep.gd"
## Move through two live receivers with the same touch path. Swap the soft
## and plated bodies, then compare sound, cast and the single forearm stop.

var _arm: Node
var _record_pair: bool
var _notes: Array[StringName] = []
var _landings: Array[Dictionary] = []
var _stamp: int = -1
var _draws: Array[Dictionary] = []
var _plated_frames: int
var _strongest: float
var _max_hold: float
var _plate_id: int
var _sound_at: Vector3
var _plate_at: Vector3
var _floor_plate: bool
var _last_tactile: int
var _haptics: int


func _sweep_marker() -> String:
	return "SHIFT_PAIR_RESULT"


func _walk(rate: int) -> void:
	_arm = player.view_model.hands.get_node("Model/Skeleton3D/Performance")
	_record_pair = "record" in OS.get_cmdline_user_args()
	u.data["images"] = _record_pair
	_pixels = false
	game.settings.can_save = false
	game.settings.set_value(&"vibration", not _quiet)
	var work: Node = level.get_node("FieldSound/Handwork")
	work.accent.connect(_note)
	_last_tactile = pad._next_pulse
	await super._walk(rate)
	work.accent.disconnect(_note)


func _spawn(at: Vector3, id: StringName) -> Node3D:
	if _mode != "miss" and at.z < 31.0:
		at.x += 1.02
		at.z = 32.04
		id = &"elite" if _mode == "soft" else &"xeno"
	var actor: Node3D = super._spawn(at, id)
	if id == &"elite":
		_plate_id = actor.get_instance_id()
	return actor


func _note(kind: StringName, at: Vector3) -> void:
	if kind in [&"stone", &"metal"]:
		_notes.append(kind)
		_sound_at = at


func _land(info: RefCounted) -> void:
	if info.attacker != player or not info.is_melee:
		return
	_arrival = _frame
	_contacts += 1
	u.check(info.damage > 0.0 and info.target in [_actor, _witness], "actual victim")
	var material: StringName = SURFACE.for_hit(info)
	if material == &"metal":
		_plate_at = info.position
	_landings.append(
			{
				"material": material,
				"killed": info.killed,
				"damage": info.damage,
				"distance": info.distance,
				"process": Engine.get_process_frames(),
				"physics": Engine.get_physics_frames(),
				"duration": _arm._resistance_left,
				"plate": _arm._plated,
				"impact": _arm._impact,
			}
	)


func _observe() -> void:
	if pad._next_pulse != _last_tactile:
		_last_tactile = pad._next_pulse
		_haptics += 1
	if _arrival < 0:
		u.check(_arm._resistance <= 0.0, "no preemptive resistance")
		return
	if _stamp < 0:
		_stamp = _frame
	_strongest = maxf(_strongest, _arm._impact)
	_max_hold = maxf(_max_hold, _arm._resistance_left)
	if _arm._resistance > 0.0 and _arm._plated:
		_plated_frames += 1
	if _rack._winner != 0:
		_floor_plate = _rack._winner == _plate_id
	if _frame - _stamp <= 8:
		_draws.append(
				{
					"frame": _frame,
					"action": _arm.action,
					"held": _arm._resistance,
					"remaining": _arm._resistance_left,
					"plate": _arm._plated,
					"impact": _arm._impact,
					"squeeze": _arm._contact,
					"time_scale": Engine.time_scale,
					"plates": _rack.placements,
					"floor": _rack._winner == _plate_id,
				}
		)
		if _record_pair:
			var key: String = "f%02d" % (_frame - _stamp)
			var image: Image = root.get_texture().get_image()
			u.check(image.save_png(u.out_dir.path_join(key + ".png")) == OK, key)


func _review() -> void:
	var miss: bool = _mode == "miss"
	var cast: bool = not miss and not _quiet and _detail
	var expected: int = 0 if miss else 2
	var presses: int = 1 if not miss and not _quiet else 0
	var evidence: Dictionary = {
		"contacts": _contacts,
		"notes": _notes,
		"plate_draws": _plated_frames,
		"swing": _swung,
		"seats": _rack.placements,
		"casts": _rack.accents,
		"on_plate": _floor_plate,
		"haptics": _haptics,
		"peak": _strongest,
		"hold": _max_hold,
	}
	u.data["pair"] = evidence
	u.data["landings"] = _landings
	u.data["poses"] = _draws
	print("PAIR ", JSON.stringify(evidence))
	print("PAIR_CONTACT ", JSON.stringify(_landings))
	if _record_pair:
		u.check(_draws.size() == (0 if miss else 9), "contact frames available")
	u.check(_swung == 1 and player.weapons.current.id == _original_weapon, "one cut and return")
	u.check(_contacts == expected, "one real contact on each body")
	if _landings.size() == 2:
		u.check(_landings[0].process == _landings[1].process, "single presentation batch")
		u.check(_landings[0].physics == _landings[1].physics, "single contact tick")
		u.check(_landings[0].distance <= _landings[1].distance, "nearest first")
		var first: StringName = &"metal" if _mode == "plate" else &"flesh"
		u.check(
				_landings[0].material == first and _landings[1].material != first,
				"requested order"
		)
		u.check(is_equal_approx(_landings[1].duration, _landings[0].duration), "one stop envelope")
		u.check(
				is_equal_approx(_landings[1].duration, _arm.resistance_seconds if _detail else 0.0),
				"one regular interval"
		)
		u.check(_landings[1].impact >= _landings[0].impact, "retain stronger result")
		if _detail:
			u.check(_landings[1].plate, "initial batch includes armour regardless of order")
			u.check(
					_plated_frames > 0
					and not _draws.is_empty()
					and _draws[0].plate
					and _draws[0].held > 0.0,
					"first rendered contact loads the plated grip"
			)
			u.check(
					_plated_frames == ceili(_arm.resistance_seconds * u.data.rate),
					"no second stop"
			)
		else:
			u.check(_plated_frames == 0 and _max_hold == 0.0, "simple grip")
	u.check(_notes.size() == int(not miss and _detail), "single hard-surface note")
	if not _notes.is_empty():
		u.check(_notes[0] == &"metal" and _sound_at.is_equal_approx(_plate_at), "note on plate")
	u.check(_haptics == presses, "one permitted tactile onset")
	u.check(_stamp == _arrival and (not miss or _stamp < 0), "same onset in hand and hit")
	u.check(_rack.placements == (expected if _detail else 0), "receiver limit")
	u.check(_rack.accents == int(cast) and _floor_plate == cast, "single deck accent")
	u.check(
			not _rack.is_processing() and not _strip.visible and not _rack._floor.visible,
			"effects retired"
	)
	u.check(not player.weapons.swinging and _arm._resistance == 0.0, "forearm recovers")
