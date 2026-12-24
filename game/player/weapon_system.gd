class_name WeaponSystem
extends Node
## Player weapons: owned slots, firing, Tarkov-style reloads, melee swings, executions, the kick
## and the overclock loadout. Reads the parent FpsPlayer's intent every physics tick; resolves hits
## through CombatRules and announces actions on CombatEvents. The view model and the camera only
## mirror this state (presentation).

signal ammo_changed()
signal weapon_changed(data: WeaponData)
## give_weapon() handed over a weapon; is_new is false when only ammo was added.
signal weapon_given(data: WeaponData, is_new: bool)
## Presentation hooks (D-29): a traced shot (tracer / rail beam), a projectile event and the
## chainsaw state. Gameplay has already resolved when these fire; listeners never write back.
signal shot_traced(weapon_id: StringName, from: Vector3, to: Vector3)
## kind: &"bounce", &"detonate", &"launch", &"spin_start", &"spin_stop", &"saw_start", &"saw_stop".
signal arsenal_event(kind: StringName, weapon_id: StringName, at: Vector3)

## Weapons the player starts with, in slot order (design.md: axe + Glock 17 in chapter 1).
@export var loadout: Array[WeaponData]
## Every weapon give_weapon(id) can hand out (map pickup pads, chapter-2 start).
@export var catalog: Array[WeaponData]
## Melee weapon that takes slot 1 while overclock runs (巨型激光斧).
@export var overclock_melee: WeaponData
## The kick (any weapon): damage, range, cone half-angle, cooldown (swing_time), hit moment.
@export var kick_data: WeaponData
@export var start_slot: int = 2
## Reserve rounds per caliber at level start.
@export var start_reserve: Dictionary = {&"9x19": 51}
## Caliber pool caps (design.md 规则与状态). Caliber ids are frozen: 9x19, 5.45x39, 12x70.
@export var reserve_caps: Dictionary = {
	&"9x19": 120, &"12x70": 32, &"5.45x39": 180,
	&".357": 36, &"7.62x51": 300, &"cell": 200, &"slug": 18, &"rocket": 10, &"40mm": 18,
}
## Overclock fire-rate multiplier for every firearm (design.md: +30 %).
@export var overclock_rate_multiplier: float = 1.3
## Collision mask for bullets: world (layer 1) + enemy hitboxes (layer 4). Enemy movement capsules
## (layer 3) are skipped so head shots are not swallowed by the body capsule's rounded top.
@export_flags_3d_physics var hit_mask: int = 1 | 8

var player: FpsPlayer
var view_model: Node3D
var current: WeaponData
## D40-MAGNET: V2 tuning reader and the enemy the last swing was pulled toward (checks).
const V2TuningScript = preload("res://game/v2/v2_tuning.gd")
var magnet_target: Node3D
## Owned weapons sorted by slot. The tactical axe stays owned during overclock; slot 1 then
## resolves to overclock_melee.
var owned: Array[WeaponData] = []
## Rounds in each weapon's magazine (chambered round included), keyed by weapon id.
var magazine: Dictionary = {}
var reserve: Dictionary = {}
var reloading: bool = false
var reload_empty: bool = false
var reload_left: float = 0.0
## Melee energy calibration (R on the tactical axe / laser axe): start, one step, finish or cancel.
var calibrating: bool = false
var calibration_left: float = 0.0
var swinging: bool = false
var swing_left: float = 0.0
## True while overclock runs (FpsPlayer calls on_overclock_started / on_overclock_ended).
var overclock: bool = false
## Last recoil kick in degrees (x horizontal, y vertical) and shots in the current burst (checks).
var last_kick: Vector2 = Vector2.ZERO
var burst_shots: int = 0
## Seconds until the next kick is allowed.
var kick_cooldown_left: float = 0.0
var _swing_hit_done: bool = false
var _swing_weapon: WeaponData
## Firearm to return to after a quick melee (melee key pressed while holding a gun).
var _return_weapon: WeaponData
var _last_firearm: WeaponData
var _cooldown: float = 0.0
var _melee_cooldown: float = 0.0
## A trigger press that arrived during the cooldown fires as soon as the gun is ready.
var _fire_buffer: float = 0.0
## One-shot buffers for actions pressed during a recovery window (Balance.input_buffer_time).
var _reload_buffer: float = 0.0
var _melee_buffer: float = 0.0
var _kick_buffer: float = 0.0
var _slot_buffer: int = 0
var _slot_buffer_left: float = 0.0
var _cycle_buffer: int = 0
## Spread cone of the last shot in degrees (checks: aiming tightens it).
var last_spread_degrees: float = 0.0
var _trigger_released: bool = true
var _field_empty_held: bool = false
var _sway_phase: float = 0.0
## Pump action: seconds until the pump is worked after a shot (-1 = none pending).
var _pump_left: float = -1.0
var _pump_weapon: WeaponData
## Shell-by-shell reload phase: &"start", &"insert", &"pump" (started empty); &"" otherwise.
var _round_phase: StringName = &""
var _round_left: float = 0.0
var _reload_total: float = 1.0
var _reload_weapon: WeaponData
var _calibration_total: float = 0.0
var _calibration_weapon: WeaponData
var _calibration_step_done: bool = false
var _mag_in_done: bool = false
var _bolt_done: bool = false
## Kick wind-up: seconds until the kick lands (-1 = none pending).
var _kick_pending: float = -1.0
## Magazines when overclock started; restored when it ends (design.md 超频暴走).
var _mag_snapshot: Dictionary = {}
var _rng := RandomNumberGenerator.new()
## Blast radius from which an explosion is announced on CombatEvents (screen shake, big FX).
const BIG_BLAST_RADIUS: float = 2.5
## Chaingun barrel spin 0..1 (rises while the trigger is held, falls when released).
var spin: float = 0.0
## True while the chainsaw is cutting (trigger held on a continuous melee weapon).
var cutting: bool = false
var _saw_left: float = 0.0
## Weapon id last held in each slot (Doom style: a slot key returns to it).
var _slot_memory: Dictionary = {}
var _flow: FlowSystem
## Weapon whose shot / blast is resolving right now (attributes kills that carry weapon id explosion).
var _resolving: WeaponData
## Seconds until a launcher / break-action gun reloads itself after its last round (-1 = none).
var _auto_reload_left: float = -1.0


func _ready() -> void:
	player = get_parent() as FpsPlayer
	view_model = player.get_node_or_null("Head/Camera/ViewModel") as Node3D
	_rng.seed = 1701
	if not CombatEvents.enemy_killed.is_connected(_on_enemy_killed):
		CombatEvents.enemy_killed.connect(_on_enemy_killed)


## The archetype chain (child "Flow" of the player); null in fixtures that omit it.
func flow() -> FlowSystem:
	if _flow == null or not is_instance_valid(_flow):
		_flow = player.get_node_or_null("Flow") as FlowSystem if player != null else null
	return _flow
	# The player calls reset_loadout() once its hands exist (FpsPlayer._ready / respawn).


## Seed the spread RNG (tests and replays use fixed seeds).
func set_seed(value: int) -> void:
	_rng.seed = value


## Level start: full magazines, starting reserves, default slot.
func reset_loadout() -> void:
	_cancel_reload()
	owned.clear()
	magazine.clear()
	for data in loadout:
		_add_owned(data)
	reserve = start_reserve.duplicate()
	reloading = false
	calibrating = false
	calibration_left = 0.0
	_calibration_total = 0.0
	_calibration_weapon = null
	_calibration_step_done = false
	_round_phase = &""
	swinging = false
	_swing_weapon = null
	_swing_hit_done = false
	overclock = false
	_mag_snapshot.clear()
	_return_weapon = null
	_last_firearm = null
	_pump_left = -1.0
	_kick_pending = -1.0
	kick_cooldown_left = 0.0
	burst_shots = 0
	last_kick = Vector2.ZERO
	spin = 0.0
	_auto_reload_left = -1.0
	_stop_cutting()
	_slot_memory.clear()
	if flow() != null:
		flow().reset()
	for node in get_tree().get_nodes_in_group(&"arsenal_projectile") if is_inside_tree() else []:
		node.queue_free()
	current = null
	select_slot(start_slot, true)
	_cooldown = 0.0
	_melee_cooldown = 0.0
	_fire_buffer = 0.0
	_reload_buffer = 0.0
	_melee_buffer = 0.0
	_kick_buffer = 0.0
	_slot_buffer = 0
	_slot_buffer_left = 0.0
	_cycle_buffer = 0
	_trigger_released = true
	ammo_changed.emit()


## The first owned weapon in a slot (1..6), or null. While overclock runs, slot 1 is the laser axe.
func weapon_in_slot(slot: int) -> WeaponData:
	if slot == 1 and overclock and overclock_melee != null:
		return overclock_melee
	for data in owned:
		if data.slot == slot:
			return data
	return null


## Every owned weapon sharing a slot, ordered by slot_rank.
func weapons_in_slot(slot: int) -> Array[WeaponData]:
	var result: Array[WeaponData] = []
	for data in owned:
		if data.slot == slot:
			result.append(data)
	return result


## Weapon the melee key (F) swings: the starting melee weapon of the loadout (classic chapters:
## the tactical axe; V2: the chainsword), so a picked-up axe or chainsaw sharing slot 1 never takes
## over the quick melee (D-39). Overclock keeps the laser axe; without a loadout melee weapon the
## first owned slot-1 weapon is used.
func quick_melee_weapon() -> WeaponData:
	if overclock and overclock_melee != null:
		return overclock_melee
	for data in loadout:
		if data != null and data.slot == 1 and data.kind == WeaponData.Kind.MELEE and _owned_by_id(data.id) != null:
			return _owned_by_id(data.id)
	return weapon_in_slot(1)


func has_weapon(id: StringName) -> bool:
	return _owned_by_id(id) != null


## Every owned firearm, sorted by slot (IMP-05: universal ammo boxes, drops).
func owned_firearms() -> Array[WeaponData]:
	var result: Array[WeaponData] = []
	for data in owned:
		if data.kind == WeaponData.Kind.FIREARM:
			result.append(data)
	return result


## The firearm held most recently; the Glock 17 when no gun was held yet.
func last_firearm() -> WeaponData:
	if _last_firearm != null:
		return _last_firearm
	var glock := _owned_by_id(&"glock17")
	return glock if glock != null else _find_weapon(&"glock17")


## Hand over a weapon (map pickup pads, chapter-2 start). A new weapon joins its slot with its
## starting magazine and returns true; an owned one adds one magazine to its caliber pool and
## returns false. Emits only this node's signals: no CombatEvents, notices or sounds. With
## `equip`, a new weapon is also drawn (that switch announces weapon_switched like any other).
func give_weapon(id: StringName, equip: bool = false) -> bool:
	var mine := _owned_by_id(id)
	if mine != null:
		if mine.kind == WeaponData.Kind.FIREARM:
			add_reserve(mine.caliber, mine.ammo_box if mine.ammo_box > 0 else mine.magazine_size)
		weapon_given.emit(mine, false)
		return false
	var data := _find_weapon(id)
	if data == null:
		push_warning("give_weapon: unknown weapon id '%s'" % id)
		return false
	_add_owned(data)
	if data.kind == WeaponData.Kind.FIREARM and data.pickup_reserve > 0:
		add_reserve(data.caliber, data.pickup_reserve)
	weapon_given.emit(data, true)
	ammo_changed.emit()
	if equip and not busy():
		_select_data(data, false)
	return true


## Slot key: the first press draws the weapon last used in that slot; pressing the key of the
## held weapon's slot again moves on to the next weapon sharing the slot (Doom style).
func select_slot(slot: int, silent: bool = false) -> void:
	var data := weapon_in_slot(slot)
	if data == null:
		return
	var list := weapons_in_slot(slot)
	if not (slot == 1 and overclock) and list.size() > 1:
		if current != null and list.has(current):
			data = list[(list.find(current) + 1) % list.size()]
		else:
			var remembered := _owned_by_id(StringName(_slot_memory.get(slot, &"")))
			data = remembered if remembered != null else list[0]
	if data == current:
		return
	_select_data(data, silent)


## Draw a specific owned weapon (HUD chips, touch). Returns false when not owned or busy.
func select_weapon_id(id: StringName) -> bool:
	var data := _owned_by_id(id)
	if data == null or busy():
		return false
	_select_data(data, false)
	return true


func _select_data(data: WeaponData, silent: bool) -> void:
	if data.slot == 1 and overclock and overclock_melee != null:
		data = overclock_melee
	if data == current:
		return
	# A manual switch discards actions that were queued for the previous weapon.
	_reload_buffer = 0.0
	_melee_buffer = 0.0
	_kick_buffer = 0.0
	_equip(data, silent)
	_cooldown = 0.25


## Next (+1) or previous (-1) owned weapon (mouse wheel, touch swap), in slot order.
func cycle(direction: int) -> void:
	var data: WeaponData = cycle_target(direction)
	if data != null:
		_select_data(data, false)


## The preview and actual switch must follow the same ownership order.
func cycle_target(direction: int = 1) -> WeaponData:
	if owned.is_empty() or current == null:
		return null
	# Greyline's quick swing borrows a blade. A queued swap resolves on
	# return to the original item, so preview the cycle from that item.
	var origin: WeaponData = _return_weapon if _return_weapon != null and player.field_mode else current
	var index := owned.find(origin)
	if index < 0:
		for i in owned.size():
			if owned[i].slot == origin.slot:
				index = i
				break
	index = maxi(index, 0)
	return owned[wrapi(index + direction, 0, owned.size())]


func fire_execution_target() -> Node3D:
	if not player.field_mode or not player.alive or busy() or calibrating or _melee_cooldown > 0.0 or player.defence_holds_attack(true):
		return null
	return player.find_execution_target()


## A paused or disconnected thumb should not leave requests behind. Keep
## active animations, cooldowns and automatic empty refills intact.
func clear_field_requests() -> void:
	if not player.field_mode:
		return
	_fire_buffer = 0.0
	_melee_buffer = 0.0
	_reload_buffer = 0.0
	_kick_buffer = 0.0
	_slot_buffer = 0
	_slot_buffer_left = 0.0
	_cycle_buffer = 0


func _field_execute(target: Node3D) -> void:
	clear_field_requests()
	_stop_cutting()
	_cancel_reload()
	_cancel_pump()
	player.start_execution(target)


func rounds() -> int:
	return int(magazine.get(current.id, 0)) if current != null else 0


func reserve_for(caliber: StringName) -> int:
	return int(reserve.get(caliber, 0))


## Magazine count shown as "N" plus "+1" when a round is chambered on top of a full magazine.
## "infinite" is true while overclock runs (no ammo is used).
func display_rounds() -> Dictionary:
	if current == null or current.kind != WeaponData.Kind.FIREARM:
		return {"magazine": -1, "chambered": false, "reserve": 0, "infinite": false}
	if overclock:
		return {"magazine": current.magazine_size, "chambered": current.chamber, "reserve": reserve_for(current.caliber), "infinite": true}
	var total := rounds()
	var chambered := current.chamber and total > current.magazine_size
	return {"magazine": mini(total, current.magazine_size), "chambered": chambered, "reserve": reserve_for(current.caliber), "infinite": overclock}


## Add rounds to a caliber pool, clamped to its cap. Returns the rounds actually added.
func add_reserve(caliber: StringName, amount: int) -> int:
	if amount <= 0 or caliber == &"":
		return 0
	var cap: int = int(reserve_caps.get(caliber, 999))
	var before := reserve_for(caliber)
	reserve[caliber] = mini(cap, before + amount)
	ammo_changed.emit()
	return reserve_for(caliber) - before


## Execution supply (design.md 规则与状态): the held gun's caliber gets its execution_ammo (5, MP-133
## 2); holding a melee weapon supplies the last gun held (Glock 9x19 if none). Clamped at the cap.
func add_execution_ammo() -> int:
	var gun := current if current != null and current.kind == WeaponData.Kind.FIREARM else last_firearm()
	if gun == null:
		return 0
	return add_reserve(gun.caliber, gun.execution_ammo)


func busy() -> bool:
	return swinging or player.locked


## Overclock started: snapshot the magazines, draw the laser axe, no state is consumed from here on.
func on_overclock_started() -> void:
	_mag_snapshot = magazine.duplicate()
	overclock = true
	_cancel_reload()
	_cancel_pump()
	_cancel_swing()
	_return_weapon = null
	burst_shots = 0
	_fire_buffer = 0.0
	_reload_buffer = 0.0
	_melee_buffer = 0.0
	_kick_buffer = 0.0
	_slot_buffer = 0
	_slot_buffer_left = 0.0
	_cycle_buffer = 0
	_cooldown = 0.05
	var axe := weapon_in_slot(1)
	if axe != null and current != axe:
		_equip(axe, false)
		CombatEvents.weapon_switched.emit(axe.id)


## Overclock ended: give the pre-overclock magazines back and return to the previous gun.
func on_overclock_ended() -> void:
	overclock = false
	for id in _mag_snapshot:
		if magazine.has(id):
			magazine[id] = _mag_snapshot[id]
	_mag_snapshot.clear()
	_cancel_reload()
	_cancel_pump()
	_cancel_swing()
	burst_shots = 0
	_fire_buffer = 0.0
	_reload_buffer = 0.0
	_melee_buffer = 0.0
	_kick_buffer = 0.0
	_slot_buffer = 0
	_slot_buffer_left = 0.0
	_cycle_buffer = 0
	var back: WeaponData = _last_firearm if _last_firearm != null else weapon_in_slot(1)
	if back != null:
		_equip(back, false)
		CombatEvents.weapon_switched.emit(back.id)
	ammo_changed.emit()


func _physics_process(delta: float) -> void:
	var intent: PlayerIntent = player.intent
	var buffer := _buffer_time()
	_cooldown = maxf(0.0, _cooldown - delta)
	_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	_fire_buffer = maxf(0.0, _fire_buffer - delta)
	_reload_buffer = maxf(0.0, _reload_buffer - delta)
	_melee_buffer = maxf(0.0, _melee_buffer - delta)
	_kick_buffer = maxf(0.0, _kick_buffer - delta)
	_slot_buffer_left = maxf(0.0, _slot_buffer_left - delta)
	kick_cooldown_left = maxf(0.0, kick_cooldown_left - delta)
	_sway_phase += delta
	if not intent.fire or intent.fire_pressed:
		_field_empty_held = false
	if player.field_mode and not intent.fire:
		_fire_buffer = 0.0
	if intent.fire_pressed:
		_fire_buffer = buffer
	if intent.reload:
		_reload_buffer = buffer
	if intent.melee:
		_melee_buffer = buffer
	if intent.kick:
		_kick_buffer = buffer
	if intent.weapon_slot > 0:
		_slot_buffer = intent.weapon_slot
		_slot_buffer_left = buffer
	if intent.weapon_cycle != 0:
		_cycle_buffer = intent.weapon_cycle
		_slot_buffer_left = buffer
	if not player.alive:
		if calibrating:
			_cancel_reload()
		intent.clear_one_shots()
		return
	_update_pump(delta)
	_update_kick(delta)
	if _auto_reload_left >= 0.0:
		_auto_reload_left -= delta
		# The lesson settles an empty magazine at the end of this tick. A
		# finisher or a swap on the exact expiry tick must take priority.
		if not player.field_mode and _auto_reload_left < 0.0 and not reloading and not swinging and current != null \
				and current.kind == WeaponData.Kind.FIREARM and rounds() <= 0 and not overclock:
			start_reload()
	if reloading:
		_update_reload(delta)
	if swinging:
		_update_swing(delta)
	_update_spin(delta, intent)
	if cutting and not _saw_wanted(intent):
		_stop_cutting()
	if not busy():
		if _slot_buffer > 0 and _slot_buffer_left > 0.0:
			var slot := _slot_buffer
			_slot_buffer = 0
			_slot_buffer_left = 0.0
			select_slot(slot)
		elif _cycle_buffer != 0 and _slot_buffer_left > 0.0:
			var direction := _cycle_buffer
			_cycle_buffer = 0
			_slot_buffer_left = 0.0
			cycle(direction)
		# Switching still cancels a calibration above; its short finish commits the hands, and a
		# trigger press during it cannot start an extra swing before that finish.
		# V2 defence: a dodge holds fire and swings, a block holds fire (F still swings/executes).
		var hold_swing := player.defence_holds_attack(true)
		var hold_fire := player.defence_holds_attack(false)
		if not calibrating:
			if _kick_buffer > 0.0 and kick_cooldown_left <= 0.0:
				_kick_buffer = 0.0
				_try_kick()
			elif _melee_buffer > 0.0 and _melee_cooldown <= 0.0 and not hold_swing:
				_melee_buffer = 0.0
				_melee_requested()
			elif _reload_buffer > 0.0 and _pump_left < 0.0:
				_reload_buffer = 0.0
				start_reload()
			elif hold_fire or (hold_swing and _melee_buffer > 0.0):
				pass
			elif current != null and current.kind == WeaponData.Kind.FIREARM:
				var wants := _fire_buffer > 0.0 or (intent.fire and (current.automatic or _trigger_released))
				if current.fire_mode == WeaponData.FireMode.SPINUP:
					wants = intent.fire and spin >= current.spin_fire_threshold
				if wants:
					_try_fire()
			elif current != null and current.kind == WeaponData.Kind.MELEE and current.continuous:
				if intent.fire:
					_update_saw(delta)
			elif current != null and current.kind == WeaponData.Kind.MELEE and (intent.fire_pressed or intent.fire):
				start_swing(current)
	# Recheck after a switch, an interrupted reload, or the return from a finisher.
	# Never complete an old magazine into the newly selected weapon.
	if player.field_mode and current != null and current.kind == WeaponData.Kind.FIREARM \
			and not busy() and not reloading and not overclock and rounds() == 0 \
			and _auto_reload_left < 0.0 and reserve_for(current.caliber) > 0:
		start_reload()
	_trigger_released = not intent.fire
	if not intent.fire:
		burst_shots = 0
	intent.weapon_slot = 0
	intent.weapon_cycle = 0
	intent.melee = false
	intent.kick = false
	intent.reload = false
	intent.fire_pressed = false


func _buffer_time() -> float:
	return player.balance.input_buffer_time if player != null and player.balance != null else 0.22


## Cancel a swing without returning to a gun (overclock transitions and level restart).
func _cancel_swing() -> void:
	swinging = false
	swing_left = 0.0
	_swing_hit_done = true
	_swing_weapon = null
	_return_weapon = null


# ---------- Firearms ----------

func _try_fire() -> void:
	if _cooldown > 0.0:
		return
	# A pump-action shot interrupted by the pump still fires; the pump finishes afterwards.
	if _pump_left >= 0.0:
		return
	if reloading:
		if not current.reload_per_round:
			return
		# Tube magazine: firing interrupts the reload and fires immediately (design.md MP-133).
		_cancel_reload()
	_trigger_released = false
	_fire_buffer = 0.0
	var left := rounds()
	if left <= 0 and not overclock:
		if player.field_mode and reserve_for(current.caliber) > 0:
			if _auto_reload_left < 0.0:
				start_reload()
			return
		# One empty cue per hold in the field. Keeping the same thumb
		# down must not restart the cooldown before the next real press.
		if player.field_mode:
			if _field_empty_held:
				return
			_field_empty_held = true
		_cooldown = 0.25
		CombatEvents.dry_fire.emit(current.id)
		if reserve_for(current.caliber) > 0:
			start_reload()
		return
	_field_empty_held = false
	# Overclock: infinite ammunition, no reloads (design.md 超频暴走).
	var cost: int = maxi(current.ammo_per_shot, 1)
	var shot_scale: float = 1.0
	if not overclock:
		var used: int = mini(cost, left)
		magazine[current.id] = left - used
		shot_scale = float(used) / float(cost)
	var flow_node := flow()
	var rate := current.rpm
	if current.fire_mode == WeaponData.FireMode.SPINUP:
		var ramp := clampf((spin - current.spin_fire_threshold) / maxf(1.0 - current.spin_fire_threshold, 0.01), 0.0, 1.0)
		rate = lerpf(current.spin_min_rpm, current.rpm, ramp)
	rate *= (overclock_rate_multiplier if overclock else 1.0)
	if flow_node != null:
		rate *= flow_node.rate_scale(current)
	_cooldown = 60.0 / maxf(rate, 1.0)
	var muzzle: Transform3D = view_model.call(&"muzzle_transform") if view_model else player.camera.global_transform
	CombatEvents.weapon_fired.emit(current.id, muzzle)
	if view_model != null:
		view_model.call(&"play_fire", current)
	burst_shots += 1
	_apply_recoil()
	_resolving = current
	if current.fire_mode == WeaponData.FireMode.PROJECTILE:
		_fire_projectile(current)
	elif current.pellets > 1:
		_fire_shotgun_pellets(current, maxi(1, roundi(current.pellets * shot_scale)))
	elif current.pierce_count > 1:
		_fire_pierce(current)
	else:
		var result := _fire_ray(current)
		if not result.is_empty():
			var info: HitInfo = result["info"]
			CombatRules.resolve(info, false, player.overclock_active())
			_post_hit(current, info)
	_resolving = null
	# One- and two-round guns (rocket launcher, double barrel) reload themselves after the last
	# round so the next press fires instead of clicking dry.
	if player.field_mode and not overclock and rounds() == 0 and reserve_for(current.caliber) > 0:
		_auto_reload_left = 0.12
	elif not overclock and current.magazine_size <= 2 and rounds() <= 0 and reserve_for(current.caliber) > 0:
		_auto_reload_left = minf(_cooldown, 0.35) + 0.1
	if current.pump_time > 0.0:
		_pump_left = current.pump_time
		_pump_weapon = current
		if view_model != null:
			view_model.call(&"play_pump", current.pump_time)
	ammo_changed.emit()


## Aim direction for one shot: the camera axis with a random cone (spread tightens while aiming).
func _spread_dir(data: WeaponData) -> Vector3:
	var cam := player.camera
	var spread := data.spread_degrees * (data.aim_spread_multiplier if player.intent.aim else 1.0)
	var dir := -cam.global_basis.z
	if spread > 0.0:
		var angle := deg_to_rad(spread) * sqrt(_rng.randf())
		var spin_angle := _rng.randf() * TAU
		var offset := (cam.global_basis.x * cos(spin_angle) + cam.global_basis.y * sin(spin_angle)) * tan(angle)
		dir = (dir + offset).normalized()
	last_spread_degrees = spread
	return dir


func _muzzle_origin() -> Vector3:
	if view_model != null:
		return (view_model.call(&"muzzle_transform") as Transform3D).origin
	return player.camera.global_position


## Shared damage rule for a ray / pellet / projectile hit on `enemy` at `distance`.
func _make_hit(data: WeaponData, enemy: Node3D, position: Vector3, normal: Vector3, dir: Vector3, distance: float, weak: bool) -> HitInfo:
	var info := HitInfo.new()
	info.attacker = player
	info.target = enemy
	info.position = position
	info.normal = normal
	info.direction = dir
	info.weapon_id = data.id
	info.distance = distance
	info.is_weakpoint = weak
	info.region = &"head" if weak else &"torso"
	var weak_mult: float = data.weakpoint_multiplier
	var flow_node := flow()
	if flow_node != null:
		weak_mult += flow_node.weak_bonus(data)
	var damage: float = data.damage * (weak_mult if weak else 1.0) * player.damage_multiplier()
	if flow_node != null:
		damage *= flow_node.damage_scale(data, distance)
	info.damage = damage
	return info


## Knockback and other follow-ups after CombatRules.resolve for a player weapon hit.
func _post_hit(data: WeaponData, info: HitInfo) -> void:
	if data.knockback <= 0.0 or info.killed:
		return
	var enemy := info.target
	if enemy == null or not is_instance_valid(enemy) or not enemy.has_method(&"apply_knockback"):
		return
	var flat := Vector3(info.direction.x, 0.0, info.direction.z)
	if flat.length() < 0.01:
		return
	var falloff := clampf(1.0 - info.distance / maxf(data.range, 1.0), 0.35, 1.0)
	var impulse: Vector3 = flat.normalized() * data.knockback * falloff
	if not info.is_melee and enemy.has_method(&"apply_ranged_knockback"):
		enemy.call(&"apply_ranged_knockback", impulse)
	else:
		enemy.call(&"apply_knockback", impulse)


func _fire_ray(data: WeaponData) -> Dictionary:
	var cam := player.camera
	var dir := _spread_dir(data)
	var from := cam.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * data.range, hit_mask, [player.get_rid()])
	query.collide_with_areas = true
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if data.pellets <= 1:
		var end_point: Vector3 = hit.position if not hit.is_empty() else from + dir * data.range
		shot_traced.emit(data.id, _muzzle_origin(), end_point)
	if hit.is_empty():
		return {}
	var enemy := CombatRules.enemy_of(hit.collider)
	if enemy == null:
		CombatEvents.surface_hit.emit(hit.position, hit.normal, data.id, hit.collider)
		return {}
	var weak: bool = (hit.collider as Node).is_in_group(&"weakpoint")
	var distance: float = from.distance_to(hit.position)
	var info := _make_hit(data, enemy, hit.position, hit.normal, dir, distance, weak)
	return {
		"info": info,
		"target": enemy,
		"distance": info.distance,
		"flat_distance": Vector2(hit.position.x - from.x, hit.position.z - from.z).length(),
	}


## D40-AIMREAD read-only aim query: what the centre of the crosshair is on, with the same ray a
## hitscan shot uses (camera position, the held weapon's range or 90 m, `hit_mask`, areas on,
## the player excluded) but without spread. Returns {} when nothing is hit, else {"enemy": the
## live enemy or null, "weak": weak-point hitbox, "position": hit point}. Never changes state.
func aim_query() -> Dictionary:
	if player == null or player.camera == null or not player.is_inside_tree():
		return {}
	var cam := player.camera
	var reach := current.range if current != null and current.range > 0.0 else 90.0
	var from := cam.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * reach, hit_mask, [player.get_rid()])
	query.collide_with_areas = true
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var enemy := CombatRules.enemy_of(hit.collider)
	var alive := enemy != null and enemy.has_method(&"is_alive") and bool(enemy.call(&"is_alive"))
	return {
		"enemy": enemy if alive else null,
		"weak": alive and (hit.collider as Node).is_in_group(&"weakpoint"),
		"position": hit.position,
		"collider": hit.collider,
	}


## Piercing ray (revolver, rail rifle): passes through up to pierce_count enemies, each further
## target taking pierce_falloff of the previous damage. World geometry always stops the ray.
func _fire_pierce(data: WeaponData) -> void:
	var cam := player.camera
	var dir := _spread_dir(data)
	var from := cam.global_position
	var space := player.get_world_3d().direct_space_state
	var exclude: Array[RID] = [player.get_rid()]
	var struck: Array[Node3D] = []
	var infos: Array[HitInfo] = []
	var end_point: Vector3 = from + dir * data.range
	for i in 32:
		var query := PhysicsRayQueryParameters3D.create(from, from + dir * data.range, hit_mask, exclude)
		query.collide_with_areas = true
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			break
		var enemy := CombatRules.enemy_of(hit.collider)
		if enemy == null:
			end_point = hit.position
			CombatEvents.surface_hit.emit(hit.position, hit.normal, data.id, hit.collider)
			break
		exclude.append((hit.collider as CollisionObject3D).get_rid())
		if struck.has(enemy):
			continue
		struck.append(enemy)
		var weak: bool = (hit.collider as Node).is_in_group(&"weakpoint")
		var info := _make_hit(data, enemy, hit.position, hit.normal, dir, from.distance_to(hit.position), weak)
		info.damage *= pow(data.pierce_falloff, infos.size())
		infos.append(info)
		if infos.size() >= data.pierce_count:
			end_point = hit.position
			break
	shot_traced.emit(data.id, _muzzle_origin(), end_point)
	for info in infos:
		CombatRules.resolve(info, false, player.overclock_active())
		_post_hit(data, info)


## Shotgun: merge every pellet that hit the same target into one HitInfo (damage summed, first
## impact position). Point-blank (<= point_blank_range) with all pellets on one target pre-marks
## overkill. Each pellet that missed a living target emits surface_hit.
func _fire_shotgun_pellets(data: WeaponData, pellet_count: int = -1) -> void:
	var order: Array[Node3D] = []
	var merged: Dictionary = {}
	var counts: Dictionary = {}
	var flat: Dictionary = {}
	var total: int = pellet_count if pellet_count > 0 else maxi(data.pellets, 1)
	for pellet in total:
		var result := _fire_ray(data)
		if result.is_empty():
			continue
		var info: HitInfo = result["info"]
		var target: Node3D = result["target"]
		counts[target] = int(counts.get(target, 0)) + 1
		if not flat.has(target):
			flat[target] = float(result["flat_distance"])
		if not merged.has(target):
			merged[target] = info
			order.append(target)
			continue
		var first: HitInfo = merged[target]
		first.damage += info.damage
	if order.is_empty():
		return
	var all_on_one := order.size() == 1 and int(counts[order[0]]) == total
	for target in order:
		var info: HitInfo = merged[target]
		if all_on_one and float(flat.get(target, info.distance)) <= data.point_blank_range:
			info.overkill = true
		CombatRules.resolve(info, false, player.overclock_active())
		_post_hit(data, info)


## Recoil kick for one shot: vertical kick grows across a burst (climb), horizontal drifts with a
## sine sway plus a random jitter. Feeds the camera and view-model springs on the presentation
## side (player.aim_kick / view_model.play_fire) — it never changes gameplay aim.
func _apply_recoil() -> void:
	if current == null:
		return
	var data := current
	var scale := data.aim_recoil_multiplier if player.intent.aim else 1.0
	var climb := minf(data.recoil_climb_max, data.recoil_climb * maxi(burst_shots - 1, 0))
	var sway := sin(_sway_phase * 7.3 + burst_shots * 1.9) * data.recoil_sway
	var horizontal := sway + _rng.randf_range(-data.recoil_horizontal, data.recoil_horizontal)
	var vertical := data.recoil_vertical * (1.0 + climb)
	var flow_node := flow()
	if flow_node != null:
		scale *= flow_node.recoil_scale(data)
	last_kick = Vector2(horizontal, vertical) * scale
	player.apply_weapon_camera_kick(last_kick, data)
	if view_model != null:
		view_model.call(&"add_recoil", last_kick, data)


func _update_pump(delta: float) -> void:
	if _pump_left < 0.0:
		return
	_pump_left -= delta
	if _pump_left > 0.0:
		return
	_pump_left = -1.0
	if _pump_weapon != null:
		CombatEvents.reload_step.emit(_pump_weapon.id, &"pump")
	_pump_weapon = null
	burst_shots = 0


func _cancel_pump() -> void:
	if _pump_left >= 0.0:
		_pump_left = -1.0
		_pump_weapon = null
		if view_model != null:
			view_model.call(&"stop_pump")


func _update_kick(delta: float) -> void:
	if _kick_pending < 0.0:
		return
	_kick_pending -= delta
	if _kick_pending > 0.0:
		return
	_kick_pending = -1.0
	_resolve_kick()


func start_reload() -> bool:
	if current == null or reloading or _pump_left >= 0.0:
		return false
	if current.kind == WeaponData.Kind.MELEE:
		return _start_calibration(current)
	if overclock:
		return false
	var left := rounds()
	var full := current.magazine_size + (1 if current.chamber else 0)
	if left >= full or reserve_for(current.caliber) <= 0:
		return false
	_fire_buffer = 0.0
	# A held field touch survives the refill. The next report starts a fresh
	# hand, sound and haptic sequence without synthesising a new press.
	if player != null and player.field_mode:
		burst_shots = 0
	reloading = true
	reload_empty = left == 0
	_reload_weapon = current
	_mag_in_done = false
	_bolt_done = false
	_round_phase = &""
	reload_left = current.empty_reload_time if reload_empty else current.tactical_reload_time
	_reload_total = maxf(reload_left, 0.1)
	CombatEvents.reload_started.emit(current.id, reload_empty)
	if current.reload_per_round:
		_round_phase = &"start"
		_round_left = current.reload_start_time
		reload_left = _round_reload_time(current, left)
		_reload_total = reload_left
		if view_model != null:
			view_model.call(&"play_reload", reload_left, reload_empty, current)
		return true
	CombatEvents.reload_step.emit(current.id, &"mag_out")
	if view_model != null:
		view_model.call(&"play_reload", reload_left, reload_empty, current)
	return true


## Melee R: a short energy calibration with a start, one step, and a finish. It has no magazine,
## reserve, damage or cooldown effect; switching, death, level restart and overclock transitions
## cancel it without emitting reload_finished.
func _start_calibration(data: WeaponData) -> bool:
	var length := data.calibration_time
	if length <= 0.0:
		return false
	calibrating = true
	calibration_left = length
	_calibration_total = length
	_calibration_weapon = data
	_calibration_step_done = false
	reloading = true
	reload_empty = false
	reload_left = length
	_reload_total = length
	_reload_weapon = null
	_round_phase = &""
	_mag_in_done = false
	_bolt_done = false
	_fire_buffer = 0.0
	CombatEvents.reload_started.emit(data.id, false)
	if view_model != null:
		view_model.call(&"play_calibrate", length, data.id == &"laser_axe")
	return true


## Tube-fed reload: rounds go in one by one over round_insert_time; starting from empty adds a
## lead-in and a closing pump.
func _round_reload_time(data: WeaponData, left: int) -> float:
	var room := maxi(data.magazine_size - left, 0)
	var rounds := mini(room, reserve_for(data.caliber))
	if rounds <= 0:
		return data.reload_start_time
	return data.reload_start_time + rounds * data.round_insert_time + data.reload_end_time


func _update_reload(delta: float) -> void:
	if calibrating:
		_update_calibration(delta)
		return
	reload_left -= delta
	var data := _reload_weapon
	if data == null:
		_cancel_reload()
		return
	if data.reload_per_round:
		_update_round_reload(delta, data)
		return
	if not _mag_in_done and reload_left <= _reload_total * (1.0 - data.mag_in_fraction):
		_mag_in_done = true
		CombatEvents.reload_step.emit(data.id, &"mag_in")
	if reload_empty and not _bolt_done and reload_left <= _reload_total * 0.18:
		_bolt_done = true
		CombatEvents.reload_step.emit(data.id, &"bolt")
	if reload_left <= 0.0:
		_finish_reload()


func _update_calibration(delta: float) -> void:
	calibration_left -= delta
	reload_left = maxf(calibration_left, 0.0)
	var data := _calibration_weapon
	if data == null:
		_cancel_reload()
		return
	if not _calibration_step_done and calibration_left <= _calibration_total * (1.0 - data.calibration_step_fraction):
		_calibration_step_done = true
		CombatEvents.reload_step.emit(data.id, &"calibrate")
		if view_model != null:
			view_model.call(&"calibrate_step")
	if calibration_left > 0.0:
		return
	calibrating = false
	calibration_left = 0.0
	reloading = false
	_calibration_weapon = null
	_calibration_step_done = false
	_reload_weapon = null
	_round_phase = &""
	if view_model != null:
		view_model.call(&"stop_calibrate")
	CombatEvents.reload_finished.emit(data.id)


func _update_round_reload(delta: float, data: WeaponData) -> void:
	var left := rounds()
	var room := maxi(data.magazine_size - left, 0)
	if room <= 0 or reserve_for(data.caliber) <= 0:
		_finish_reload()
		return
	if _round_phase == &"start":
		_round_left -= delta
		if _round_left <= 0.0:
			_round_phase = &"insert"
			_round_left = data.round_insert_time
			CombatEvents.reload_step.emit(data.id, &"shell_in")
		return
	if _round_phase == &"insert":
		_round_left -= delta
		if _round_left > 0.0:
			return
		var take := mini(1, mini(maxi(data.magazine_size - rounds(), 0), reserve_for(data.caliber)))
		if take > 0:
			magazine[data.id] = rounds() + take
			reserve[data.caliber] = reserve_for(data.caliber) - take
			ammo_changed.emit()
		if rounds() >= data.magazine_size or reserve_for(data.caliber) <= 0:
			_finish_reload()
			return
		CombatEvents.reload_step.emit(data.id, &"shell_in")
		_round_left = data.round_insert_time
		return
	_finish_reload()


func _finish_reload() -> void:
	var data := _reload_weapon if _reload_weapon != null else current
	var was_empty := reload_empty
	reloading = false
	_round_phase = &""
	_reload_weapon = null
	if data == null:
		return
	var left := rounds()
	# Tactical reload: the chambered round stays, a fresh magazine goes in on top ("+1").
	# Empty reload: the bolt is pulled to chamber a round from the new magazine (no "+1").
	var chambered := 1 if (data.chamber and left > 0) else 0
	var want := data.magazine_size
	var available := reserve_for(data.caliber) + maxi(left - chambered, 0)
	var loaded := mini(want, available)
	reserve[data.caliber] = available - loaded
	magazine[data.id] = loaded + chambered
	if was_empty and data.kind == WeaponData.Kind.FIREARM:
		if data.reload_per_round:
			if data.pump_time > 0.0:
				CombatEvents.reload_step.emit(data.id, &"pump")
				if view_model != null:
					view_model.call(&"play_pump", data.pump_time)
		elif not _bolt_done or player == null or not player.field_mode:
			# The field already latched at the timed step. Keep the completion
			# cue for other modes and for refills that skipped that step.
			CombatEvents.reload_step.emit(data.id, &"bolt")
	CombatEvents.reload_finished.emit(data.id)
	ammo_changed.emit()


func _cancel_reload() -> void:
	if calibrating:
		calibrating = false
		calibration_left = 0.0
		_calibration_total = 0.0
		_calibration_weapon = null
		_calibration_step_done = false
		reloading = false
		reload_left = 0.0
		_reload_total = 0.0
		_reload_weapon = null
		_round_phase = &""
		if view_model != null:
			view_model.call(&"stop_calibrate")
		return
	if reloading:
		reloading = false
		_round_phase = &""
		_reload_weapon = null
		if view_model != null:
			view_model.call(&"stop_reload")


# ---------- Melee ----------

func _melee_requested() -> void:
	# The melee key executes a wounded enemy in reach; otherwise it swings the melee weapon.
	# Field confirmation already ran on the press edge. A buffered swing
	# must not execute a different enemy entering range during recovery.
	var target: Node3D = null if player.field_mode else player.find_execution_target()
	if target != null:
		_cancel_reload()
		_cancel_pump()
		player.start_execution(target)
		return
	var melee := quick_melee_weapon()
	if melee != null:
		# Quick melee: swing the axe, then go back to the gun that was in hand.
		if current != null and current.kind == WeaponData.Kind.FIREARM:
			_return_weapon = current
		start_swing(melee)


func start_swing(data: WeaponData) -> void:
	if swinging or _melee_cooldown > 0.0:
		return
	_cancel_reload()
	if current != data:
		_equip(data, false)
	swinging = true
	swing_left = data.swing_time
	_swing_hit_done = false
	_swing_weapon = data
	_try_magnet(data)
	CombatEvents.melee_swung.emit(data.id)
	if view_model != null:
		view_model.call(&"play_swing", data.action_clip, data.swing_time, data)
	if data.cam_kick_pitch_degrees > 0.0 or data.cam_kick_yaw_degrees > 0.0:
		player.apply_melee_camera_kick(data)


## HUD and lesson use the same unobstructed sweep. The lesson may also
## restrict entry distance to avoid flicker near the edge of the swing.
func field_melee_in_reach(max_distance: float = INF) -> bool:
	if not player.field_mode or busy() or calibrating or _melee_cooldown > 0.0 or player.defence_holds_attack(true):
		return false
	var data := quick_melee_weapon()
	if data == null:
		return false
	var eye := player.eye_position()
	var forward := player.forward_dir()
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if enemy == null or enemy.is_queued_for_deletion() or not enemy.call(&"is_hittable"):
			continue
		if player.global_position.distance_squared_to(enemy.global_position) > max_distance * max_distance:
			continue
		var point: Vector3 = enemy.call(&"aim_point")
		if _inside_sweep(point - eye, forward, data) and _line_clear(eye, point, enemy):
			return true
	return false


func _inside_sweep(to: Vector3, forward: Vector3, data: WeaponData) -> bool:
	var flat := Vector3(to.x, 0.0, to.z)
	var facing := Vector3(forward.x, 0.0, forward.z)
	return (flat.length() <= data.melee_range + 0.05
			and (not player.field_mode or absf(to.y) <= data.melee_range)
			and rad_to_deg(facing.normalized().angle_to(flat.normalized())) <= data.melee_arc_degrees)


## D40-MAGNET (docs/design_v2.md §19): Space Marine 2-style chainsword magnetism, V2 only (the
## player's defence is on). When no enemy is inside the swing arc but a live, visible one stands
## just outside it (arc .. v2.magnet.angle degrees, within v2.magnet.range metres), the swing turns
## toward it (at most v2.magnet.max_turn degrees) and lunges up to v2.magnet.lunge metres over the
## first v2.magnet.time seconds, so the normal arc resolve at hit_time then catches it. Damage, the
## arc and the cooldown are untouched; finishers never come through here.
## Returns the chosen enemy (null when none).
func _try_magnet(data: WeaponData) -> Node3D:
	if not player.defence_enabled or data.kind != WeaponData.Kind.MELEE or data.melee_arc_degrees <= 0.0:
		return null
	var range_m := _magnet_number(&"v2.magnet.range", 3.0)
	var max_angle := _magnet_number(&"v2.magnet.angle", 80.0)
	var max_turn := _magnet_number(&"v2.magnet.max_turn", 30.0)
	var eye := player.eye_position()
	var forward := player.forward_dir()
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	var best: Node3D = null
	var best_dist := INF
	var best_signed := 0.0
	var best_dir := Vector3.ZERO
	var pool: Array = get_tree().get_nodes_in_group(&"enemy")
	for enemy in pool:
		var e := enemy as Node3D
		if e == null or not e.call(&"is_hittable"):
			continue
		var aim_point: Vector3 = e.call(&"aim_point")
		var flat := Vector3(aim_point.x - eye.x, 0.0, aim_point.z - eye.z)
		var dist := flat.length()
		if dist < 0.05 or (player.field_mode and absf(aim_point.y - eye.y) > data.melee_range):
			continue
		var angle := rad_to_deg(flat_forward.angle_to(flat.normalized()))
		if dist <= data.melee_range + 0.05 and angle <= data.melee_arc_degrees:
			# Someone is already in the arc: the swing stays where the player aimed it.
			if _line_clear(eye, aim_point, e):
				return null
			continue
		if dist > range_m or angle > max_angle or angle <= data.melee_arc_degrees:
			continue
		if not _line_clear(eye, aim_point, e):
			continue
		if dist < best_dist:
			best_dist = dist
			best = e
			best_signed = flat_forward.signed_angle_to(flat.normalized(), Vector3.UP)
			best_dir = flat.normalized()
	if best == null:
		return null
	var turn := clampf(rad_to_deg(best_signed), -max_turn, max_turn)
	# Lunge toward it up to body contact (stop ~1.1 m short of its centre), at most v2.magnet.lunge.
	# Straight at the enemy: moving along the line to it keeps its bearing, so after the capped turn
	# it is still at most (angle - max_turn) degrees off, inside the arc.
	var lunge := clampf(best_dist - 1.1, 0.0, _magnet_number(&"v2.magnet.lunge", 1.0))
	player.start_melee_magnet(deg_to_rad(turn), best_dir * lunge, _magnet_number(&"v2.magnet.time", 0.12))
	magnet_target = best
	return best


func _magnet_number(key: StringName, fallback: float) -> float:
	return V2TuningScript.number(player, key, fallback)


func _update_swing(delta: float) -> void:
	swing_left -= delta
	if not _swing_hit_done and _swing_weapon.swing_time - swing_left >= _swing_weapon.hit_time:
		_swing_hit_done = true
		_resolve_swing(_swing_weapon)
	if swing_left <= 0.0:
		swinging = false
		_melee_cooldown = 0.05
		if _return_weapon != null:
			var back := _return_weapon
			_return_weapon = null
			_equip(back, false)
			# A trigger held through the quick melee resumes on the returned gun.
			_trigger_released = true
			burst_shots = 0
		elif view_model != null:
			view_model.call(&"play_idle", _swing_weapon.idle_clip)


## Wide horizontal sweep: every enemy within range and inside the arc, nearest first.
func _resolve_swing(data: WeaponData) -> int:
	var eye := player.eye_position()
	var forward := player.forward_dir()
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	var candidates: Array = []
	var pool: Array = get_tree().get_nodes_in_group(&"enemy") + get_tree().get_nodes_in_group(&"damageable")
	for enemy in pool:
		var e := enemy as Node3D
		if not e.call(&"is_hittable"):
			continue
		var aim_point: Vector3 = e.call(&"aim_point")
		var to := aim_point - eye
		var flat := Vector3(to.x, 0.0, to.z)
		if not _inside_sweep(to, flat_forward, data):
			continue
		if not _line_clear(eye, aim_point, e):
			continue
		candidates.append([flat.length(), e, aim_point])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var hits := 0
	for entry in candidates:
		if data.max_targets > 0 and hits >= data.max_targets:
			break
		var e: Node3D = entry[1]
		var info := HitInfo.new()
		info.attacker = player
		info.target = e
		info.position = entry[2]
		info.direction = (Vector3(entry[2]) - eye).normalized()
		info.normal = -info.direction
		info.weapon_id = data.id
		info.is_melee = true
		info.distance = entry[0]
		info.region = &"torso"
		info.damage = data.damage * player.damage_multiplier()
		var flow_node := flow()
		if flow_node != null:
			info.damage *= flow_node.damage_scale(data, float(entry[0]))
		if data.melee_overkill:
			info.overkill = true
		_resolving = data
		CombatRules.resolve(info, false, player.overclock_active())
		_resolving = null
		_post_hit(data, info)
		hits += 1
	return hits


func _line_clear(from: Vector3, to: Vector3, target: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or CombatRules.enemy_of(hit.collider) == target


# ---------- Arsenal: spin-up, chainsaw, projectiles, blasts (D-29) ----------

func _update_spin(delta: float, intent: PlayerIntent) -> void:
	var spinning_gun: bool = current != null and current.kind == WeaponData.Kind.FIREARM and current.fire_mode == WeaponData.FireMode.SPINUP
	if not spinning_gun:
		if spin > 0.0:
			spin = 0.0
			if view_model != null:
				view_model.call(&"set_spin", 0.0)
		return
	var before := spin
	var time: float = maxf(current.spinup_time, 0.05)
	if intent.fire and not swinging and not reloading and player.alive and not player.locked:
		spin = minf(1.0, spin + delta / time)
	else:
		spin = maxf(0.0, spin - delta / (time * 1.4))
	if before <= 0.0 and spin > 0.0:
		arsenal_event.emit(&"spin_start", current.id, player.global_position)
	elif before > 0.0 and spin <= 0.0:
		arsenal_event.emit(&"spin_stop", current.id, player.global_position)
	if view_model != null:
		view_model.call(&"set_spin", spin)


func _saw_wanted(intent: PlayerIntent) -> bool:
	return current != null and current.kind == WeaponData.Kind.MELEE and current.continuous \
			and intent.fire and player.alive and not player.locked and not reloading


func _update_saw(delta: float) -> void:
	if not cutting:
		cutting = true
		_saw_left = 0.0
		arsenal_event.emit(&"saw_start", current.id, player.global_position)
		if view_model != null:
			view_model.call(&"set_cutting", true)
	_saw_left -= delta
	if _saw_left > 0.0:
		return
	_saw_left += maxf(current.tick_interval, 0.03)
	if _saw_left < 0.0:
		_saw_left = current.tick_interval
	var hits := _resolve_swing(current)
	if hits > 0:
		if view_model != null:
			view_model.call(&"saw_bite")
		player.apply_melee_camera_kick(current)
		arsenal_event.emit(&"saw_bite", current.id, player.eye_position() + player.forward_dir() * 1.5 + Vector3.DOWN * 0.15)


func _stop_cutting() -> void:
	if not cutting:
		return
	cutting = false
	arsenal_event.emit(&"saw_stop", current.id if current != null else &"", player.global_position if player != null else Vector3.ZERO)
	if view_model != null:
		view_model.call(&"set_cutting", false)


## Launch a projectile (plasma bolt, rocket, grenade) toward what the crosshair points at.
func _fire_projectile(data: WeaponData) -> void:
	if data.projectile_scene == null:
		return
	var cam := player.camera
	var dir := _spread_dir(data)
	var space := player.get_world_3d().direct_space_state
	var eye := cam.global_position
	var aim_query := PhysicsRayQueryParameters3D.create(eye, eye + dir * data.range, hit_mask, [player.get_rid()])
	var aim_hit := space.intersect_ray(aim_query)
	var target: Vector3 = aim_hit.position if not aim_hit.is_empty() else eye + dir * data.range
	var start := _muzzle_origin()
	var block_query := PhysicsRayQueryParameters3D.create(eye, start, 1, [player.get_rid()])
	if not space.intersect_ray(block_query).is_empty():
		start = eye + dir * 0.35
	var shot_dir := (target - start).normalized()
	if shot_dir.dot(dir) < 0.2:
		shot_dir = dir
	var node := data.projectile_scene.instantiate() as Node3D
	if node == null:
		return
	var parent := player.get_parent()
	parent.add_child(node)
	node.global_position = start
	node.call(&"configure", self, data, shot_dir)
	arsenal_event.emit(&"launch", data.id, start)


## Resolve a projectile's direct hit (plasma) and return the HitInfo that CombatRules resolved.
func projectile_direct_hit(data: WeaponData, enemy: Node3D, position: Vector3, normal: Vector3, dir: Vector3) -> void:
	var distance: float = player.eye_position().distance_to(position)
	var info := _make_hit(data, enemy, position, normal, dir, distance, false)
	_resolving = data
	CombatRules.resolve(info, false, player.overclock_active())
	_resolving = null
	_post_hit(data, info)


## Blast at `center` for a weapon: every living enemy and damageable prop in the radius takes
## falloff damage through CombatRules (kills near the centre burst into gibs); the shooter takes
## self damage; announces CombatEvents.explosion. `direct` (the enemy the projectile struck) takes
## the full damage.
func detonate(data: WeaponData, center: Vector3, direct: Node3D = null) -> void:
	var flow_node := flow()
	var radius: float = data.blast_radius * (flow_node.blast_scale(data) if flow_node != null else 1.0)
	var damage: float = data.blast_damage * player.damage_multiplier()
	CombatEvents.explosion.emit(center, radius)
	arsenal_event.emit(&"detonate", data.id, center)
	_resolving = data
	var killed_any := false
	var pool: Array = get_tree().get_nodes_in_group(&"enemy") + get_tree().get_nodes_in_group(&"damageable")
	var seen: Dictionary = {}
	for node in pool:
		var e := node as Node3D
		if e == null or not is_instance_valid(e) or seen.has(e):
			continue
		seen[e] = true
		if e.has_method(&"is_hittable") and not bool(e.call(&"is_hittable")):
			continue
		var point: Vector3 = e.call(&"aim_point") if e.has_method(&"aim_point") else e.global_position + Vector3.UP
		var dist: float = point.distance_to(center)
		if e != direct and (dist > radius or not _blast_clear(center, point, e)):
			continue
		var ratio: float = clampf(1.0 - dist / maxf(radius, 0.1), 0.0, 1.0)
		var info := HitInfo.new()
		info.attacker = player
		info.target = e
		info.position = point
		info.direction = (point - center).normalized() if dist > 0.05 else Vector3.UP
		info.normal = -info.direction
		info.weapon_id = &"explosion"
		info.distance = player.eye_position().distance_to(point)
		info.region = &"torso"
		info.damage = damage * (1.0 if e == direct else lerpf(0.35, 1.0, ratio))
		info.overkill = ratio > 0.45 or e == direct
		CombatRules.resolve(info, false, player.overclock_active())
		killed_any = killed_any or info.killed
		if not info.killed and e.is_in_group(&"enemy") and e.has_method(&"apply_knockback"):
			var flat := Vector3(info.direction.x, 0.0, info.direction.z)
			if flat.length() > 0.01:
				e.call(&"apply_knockback", flat.normalized() * data.knockback * lerpf(0.4, 1.0, ratio))
	_resolving = null
	if data.self_damage > 0.0 and player.alive:
		var eye: Vector3 = player.eye_position()
		var pd: float = eye.distance_to(center)
		if pd <= radius and _blast_clear(center, eye, player):
			var amount: float = data.self_damage * lerpf(0.3, 1.0, clampf(1.0 - pd / maxf(radius, 0.1), 0.0, 1.0))
			if not player.overclock_active():
				player.take_damage(amount, center, &"self_blast")
	if killed_any and flow_node != null and flow_node.demolition_refund(data) and not overclock:
		magazine[data.id] = mini(data.magazine_size, int(magazine.get(data.id, 0)) + 1)
		ammo_changed.emit()


func _blast_clear(from: Vector3, to: Vector3, target: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	var node := hit.collider as Node
	return node == target or (node != null and target.is_ancestor_of(node))


## Every kill the player dealt: advance the archetype chain and the marksman refund.
func _on_enemy_killed(_enemy: Node3D, info: HitInfo) -> void:
	if info == null or info.attacker != player:
		return
	# Executions have their own reward (heal + ammo); they do not feed the archetype chain.
	if info.tier >= HitInfo.TIER_EXECUTION and info.is_melee and info.damage >= 9000.0:
		return
	var data: WeaponData = _resolving if (_resolving != null and info.weapon_id == &"explosion") else _owned_by_id(info.weapon_id)
	if data == null and info.weapon_id == &"laser_axe":
		return
	if data == null:
		return
	var flow_node := flow()
	if flow_node == null:
		return
	var weak_refund: bool = info.is_weakpoint and data.refund_on_weakpoint_kill
	var marksman_refund: bool = info.is_weakpoint and flow_node.marksman_refund(data)
	flow_node.register_kill(data)
	if (weak_refund or marksman_refund) and not overclock and data.kind == WeaponData.Kind.FIREARM:
		magazine[data.id] = mini(data.magazine_size + (1 if data.chamber else 0), int(magazine.get(data.id, 0)) + 1)
		ammo_changed.emit()


# ---------- Kick ----------

## Kick (design.md: any weapon, Q / touch key): 10 damage through CombatRules, then knockback and an
## interrupted attack on anything still alive in the 2 m front cone. Kickable props (power
## cabinets) only get on_kicked. Announces CombatEvents.kicked(hit).
func _try_kick() -> void:
	if kick_cooldown_left > 0.0 or player.locked:
		return
	var data := kick_data
	if data == null:
		return
	_cancel_reload()
	kick_cooldown_left = data.swing_time
	_kick_pending = data.hit_time
	if view_model != null:
		view_model.call(&"play_kick", data.swing_time)
	player.apply_kick_camera_kick(data)


func _resolve_kick() -> void:
	var data := kick_data
	if data == null or not is_inside_tree():
		return
	var eye := player.eye_position()
	var forward := player.forward_dir()
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	var direction := (flat_forward + Vector3.UP * 0.25).normalized()
	var hit_any := false
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if not is_instance_valid(enemy) or not bool(enemy.call(&"is_hittable")):
			continue
		var point: Vector3 = enemy.call(&"aim_point")
		var to := point - eye
		var flat := Vector3(to.x, 0.0, to.z)
		if flat.length() > data.melee_range + 0.05:
			continue
		if flat.length() > 0.01 and rad_to_deg(flat_forward.angle_to(flat.normalized())) > data.melee_arc_degrees:
			continue
		if not _line_clear(eye, point, enemy):
			continue
		var info := HitInfo.new()
		info.attacker = player
		info.target = enemy
		info.position = point
		info.direction = direction
		info.normal = -direction
		info.weapon_id = &"kick"
		info.is_melee = true
		info.distance = flat.length()
		info.region = &"torso"
		info.damage = data.damage * player.damage_multiplier()
		CombatRules.resolve(info, false, player.overclock_active())
		hit_any = true
		if bool(enemy.call(&"is_alive")):
			enemy.set_meta(&"kicked", true)
			enemy.set_meta(&"kicked_by", player)
			if enemy.has_method(&"on_kicked"):
				enemy.call(&"on_kicked", flat.normalized() if flat.length() > 0.01 else flat_forward, player)
	for node in get_tree().get_nodes_in_group(&"kickable"):
		if node.is_in_group(&"enemy"):
			continue
		var prop := node as Node3D
		if prop == null or not is_instance_valid(prop):
			continue
		if prop.has_method(&"is_hittable") and not bool(prop.call(&"is_hittable")):
			continue
		var point := prop.global_position + Vector3.UP * 0.9
		var to := point - eye
		var flat := Vector3(to.x, 0.0, to.z)
		if flat.length() > data.melee_range + 0.4:
			continue
		if flat.length() > 0.01 and rad_to_deg(flat_forward.angle_to(flat.normalized())) > data.melee_arc_degrees:
			continue
		if not _line_clear(eye, point, prop):
			continue
		if prop.has_method(&"on_kicked"):
			prop.call(&"on_kicked", flat.normalized() if flat.length() > 0.01 else flat_forward, player)
			hit_any = true
	CombatEvents.kicked.emit(hit_any)


# ---------- Owned weapons ----------

func _add_owned(data: WeaponData) -> void:
	if data == null or _owned_by_id(data.id) != null:
		return
	owned.append(data)
	owned.sort_custom(func(a: WeaponData, b: WeaponData) -> bool:
		if a.slot != b.slot:
			return a.slot < b.slot
		if a.slot_rank != b.slot_rank:
			return a.slot_rank < b.slot_rank
		# Equal rank (V2: chainsword / axe, bolter / Glock): loadout weapons first, then catalog
		# order, so slot keys, the wheel and the HUD list keep one stable order.
		return _owned_order(a) < _owned_order(b))
	if data.kind == WeaponData.Kind.FIREARM:
		magazine[data.id] = data.start_magazine + (1 if data.chamber else 0)
		if not reserve.has(data.caliber):
			reserve[data.caliber] = 0


func _owned_by_id(id: StringName) -> WeaponData:
	for data in owned:
		if data.id == id:
			return data
	return null


func _owned_order(data: WeaponData) -> int:
	var index := loadout.find(data)
	if index >= 0:
		return index
	index = catalog.find(data)
	return 100 + index if index >= 0 else 1000


func _find_weapon(id: StringName) -> WeaponData:
	for data in catalog:
		if data.id == id:
			return data
	for data in loadout:
		if data.id == id:
			return data
	for data in [overclock_melee, kick_data]:
		if data != null and (data as WeaponData).id == id:
			return data
	return null


## Make `data` the held weapon (view model + signals). Selects call this through select_slot.
func _equip(data: WeaponData, silent: bool) -> void:
	_cancel_reload()
	_cancel_pump()
	current = data
	if player.field_mode:
		_field_empty_held = false
		_auto_reload_left = -1.0
		# A new weapon always starts at the hip, even between two firearms.
		player.intent.aim = false
		player.camera.call(&"set_aim", false, 70.0, 0.12)
	burst_shots = 0
	spin = 0.0
	_stop_cutting()
	_slot_memory[data.slot] = data.id
	# A stale click must not fire the gun we just drew; semi-auto needs a fresh press.
	_fire_buffer = 0.0
	_trigger_released = false
	if data.kind == WeaponData.Kind.FIREARM:
		_last_firearm = data
	if view_model != null:
		view_model.call(&"show_weapon", data)
	weapon_changed.emit(data)
	ammo_changed.emit()
	if not silent:
		CombatEvents.weapon_switched.emit(data.id)
