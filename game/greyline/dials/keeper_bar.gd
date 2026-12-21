extends Control
## The nameplate belongs to the last heavy opponent struck by this player.
## Incoming hits and lesser enemies never borrow or reset that display.

const Dial = preload("res://game/greyline/dials/phone_dial.gd")
const Meter = preload("res://game/greyline/dials/meter.gd")

@export_range(0.06, 0.22, 0.01) var strike_seconds: float = 0.14
@export_range(0.2, 0.5, 0.01) var empty_seconds: float = 0.35

var _game: Node
var _heavy: XenoBrute
var _chapter: int
var _at_tower: bool
var _empty: float
var _strike: float
var _spent: bool

@onready var _hud: Control = $"../../Hud"
@onready var _mark: Control = $Confirmation

@onready var _seals: NinePatchRect = $Seals
@onready var _first: Rect2 = _seals.region_rect


func _ready() -> void:
	_game = get_node("../../..")
	$Meter.configure(Meter.Kind.BOSS)
	_hud.field_interrupted.connect(dismiss)
	_mark.draw.connect(_press_stamps)
	GameText.language_changed.connect(_refresh)
	dismiss()


func _process(delta: float) -> void:
	if _empty > 0.0:
		_empty -= delta / maxf(Engine.time_scale, 0.001)
		if _empty <= 0.0:
			dismiss()
	elif not _owns_plate():
		dismiss()
	else:
		_sample()
		if _strike > 0.0:
			_strike = maxf(0.0, _strike - delta / maxf(Engine.time_scale, 0.001))
			_mark.queue_redraw()


func _owns_plate() -> bool:
	return (
			is_instance_valid(_heavy) and _heavy.is_inside_tree()
			and not _heavy.is_queued_for_deletion() and _heavy.is_alive()
	)


func set_field(on: bool) -> void:
	dismiss()
	if on and not CombatEvents.hit_landed.is_connected(_landed):
		CombatEvents.hit_landed.connect(_landed)
	elif not on and CombatEvents.hit_landed.is_connected(_landed):
		CombatEvents.hit_landed.disconnect(_landed)


func dismiss() -> void:
	set_process(false)
	_heavy = null
	_chapter = 0
	_empty = 0.0
	_confirm(false, true)
	$Meter.reset()
	hide()


func place_below(edge: float) -> void:
	var top: float = ceilf(edge) + 2.0
	if not is_equal_approx(position.y, top):
		position.y = top


## A ticket can cross the keeper as the player strafes. Reserve the moving
## visor and the lit sides of the warning for the current opponent only.
func reserve_sight(camera: Camera3D, blocks: Array[Rect2]) -> void:
	if _empty > 0.0 or not _owns_plate() or not _heavy.is_visible_in_tree():
		return
	var weak: Node3D = _heavy.get_node(^"HeadHitbox")
	var point: Vector3 = weak.global_position
	if not camera.is_position_behind(point):
		var centre: Vector2 = camera.unproject_position(point)
		var unit: float = centre.distance_to(camera.unproject_position(point + camera.global_basis.x))
		var half := Vector2(clampf(0.78 * unit, 20.0, 126.0), clampf(0.44 * unit, 18.0, 84.0))
		blocks.append(Rect2(centre - half, half * 2.0))
	# The charge strip locks to the ground. Its two leading corners
	# are still visible when the guard has already run off the mark.
	var strip: Node3D = _heavy.warning()
	if strip != null and strip.is_visible_in_tree():
		var cue: Dictionary = strip.warning_state()
		if cue.shape == &"line":
			_reserve_strip(strip, cue["size"], camera, blocks)
	var telegraph: Node = _heavy.get_node_or_null(^"FieldSignal")
	if telegraph != null:
		telegraph.reserve_arcs(camera, blocks)


## Only expose the warning that actually owns this band. A stage change
## or the short empty-meter hold must stop steering the ticket immediately.
func live_charge() -> Node3D:
	if not is_visible_in_tree() or _empty > 0.0 or not _owns_plate():
		return null
	if not _heavy.is_visible_in_tree() or _heavy.state not in [&"charge_windup", &"charge"]:
		return null
	return _heavy.warning()


func _reserve_strip(
		strip: Node3D, extent: Vector2, camera: Camera3D, blocks: Array[Rect2]
) -> void:
	var length: float = minf(0.90, extent.y * 0.12)
	# Protect the first chevron without making the entire band opaque
	# to navigation. The player can still see the route between its arms.
	var head: float = minf(extent.x * 0.5, extent.y * 0.12)
	var point: Vector3 = strip.to_global(Vector3(0.0, 0.0, -head))
	if not camera.is_position_behind(point):
		blocks.append(Rect2(camera.unproject_position(point), Vector2.ZERO).grow(8.0))
	for side: float in [-0.48, 0.48]:
		var corner: Vector3 = strip.to_global(Vector3(extent.x * side, 0.0, 0.0))
		var tip: Vector3 = corner - strip.global_basis.z * length
		if camera.is_position_behind(corner) or camera.is_position_behind(tip):
			continue
		var band := Rect2(camera.unproject_position(corner), Vector2.ZERO)
		blocks.append(band.expand(camera.unproject_position(tip)).grow(8.0))


func _landed(hit: HitInfo) -> void:
	if hit.attacker != _game.player or not hit.target is XenoBrute or hit.damage <= 0.0:
		return
	if not get_parent().is_visible_in_tree() or not is_instance_valid(_game.level):
		return
	var heavy: XenoBrute = hit.target as XenoBrute
	if not _game.level.is_ancestor_of(heavy) or heavy.data == null or heavy.data.max_health <= 0.0:
		return
	if _heavy != heavy:
		_confirm(false, true)
		_heavy = heavy
		_chapter = _game.field_chapter()
		_at_tower = _chapter == 5 and heavy.get_meta(&"segment", &"") == &"lever"
		_refresh()
		$Meter.reset()
		# Use the actual pre-contact area, including damage by other actors.
		$Meter.sample(
				(heavy.health + hit.damage * heavy.damage_taken_multiplier())
				/ heavy.data.max_health,
				true
		)
	_empty = empty_seconds if hit.killed else 0.0
	_sample()
	show()
	set_process(true)


func _sample() -> void:
	var quiet: bool = not _game.settings.impact_detail or _game.settings.flash_strength <= 0.0
	# On a killing blow the empty band outlives its owner for a moment.
	# No sliver of the previous damage trail should read as surviving HP.
	$Meter.sample(0.0 if _empty > 0.0 else _heavy.health / _heavy.data.max_health, quiet or _empty > 0.0)
	_confirm(_empty <= 0.0 and _hud.can_confirm_finisher(_heavy), quiet)


## The compass may point at another hostile. Only lend the stamp to the
## opponent whose name and health are actually printed in this band.
func ticket_seal(subject: Node3D) -> Rect2:
	if not is_visible_in_tree() or _empty > 0.0 or not _owns_plate():
		return Rect2()
	if subject != _heavy:
		return Rect2()
	return Rect2(31, _seals.region_rect.position.y + 11.0, 66, 66)


func _confirm(ready_now: bool, quiet: bool) -> void:
	var spent: bool = _empty > 0.0
	if _spent != spent or ready_now != _mark.visible:
		_spent = spent
		_mark.visible = ready_now
		_strike = strike_seconds if ready_now and not quiet else 0.0
		if spent:
			_seals.self_modulate = Color(0.52, 0.56, 0.60)
			$Title.self_modulate = Color(0.80, 0.83, 0.88)
		else:
			_seals.self_modulate = Color(1.24, 0.91, 0.69) if ready_now else Color.WHITE
			$Title.self_modulate = Color.WHITE
	elif quiet and _strike > 0.0:
		_strike = 0.0
		_mark.queue_redraw()


## Use the very same painted insert as the action under the thumb. Both
## impressions stay within the original metal frame for the entire strike.
func _press_stamps() -> void:
	var travel: float = _strike / strike_seconds
	var diameter: float = 42.0 + 7.0 * travel * travel
	for x: float in [34.0, _mark.size.x - 34.0]:
		var centre := Vector2(x, _mark.size.y * 0.5 - 0.5)
		Dial.stamp(_mark, Dial.Face.ALERT, centre, diameter, Color.WHITE)
		Dial.stamp(_mark, Dial.Glyph.FINISH, centre, diameter * 0.71, Color.WHITE)


func _refresh() -> void:
	if _chapter == 0:
		return
	# Each station has its own brass seal. Re-read the first row on every
	# refresh so changing language mid-fight never advances the artwork.
	var region: Rect2 = _first
	region.position.y += 96.0 * (_chapter - 1)
	_seals.region_rect = region
	match _chapter:
		1:
			$Title.text = GameText.text("keeper.bell", "Belfry Warden", {})
		2:
			$Title.text = GameText.text("keeper.kiln", "Kiln Warden", {})
		3:
			$Title.text = GameText.text("keeper.post", "Dead Letter Guard", {})
		4:
			$Title.text = GameText.text("keeper.lift", "Lift Keeper", {})
		5:
			if _at_tower:
				$Title.text = GameText.text("keeper.tower", "East Tower Guard", {})
			else:
				$Title.text = GameText.text("keeper.dawn", "East Tower Guard", {})
