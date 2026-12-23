extends "res://game/d54/m1_belfry/belfry_mission.gd"
## An inherited, unranked mission. Reuse both checkpoint snapshots and all real
## encounter rules. Only this scene owns the lesson sequence and the shorter waves.

signal staging(active: bool)

enum Step { MOVE, FIRE, BLADE, RELOAD, LEVER, BRIDGE, CROSS, RELAY, HOLD, BELL, CLEAR, EXIT, END }

const CREATURES: Dictionary[StringName, PackedScene] = {
	&"xeno": preload("res://game/induction/creatures/FieldXeno.tscn"),
	&"spitter": preload("res://game/induction/creatures/FieldSpitter.tscn"),
	&"bloater": preload("res://game/induction/creatures/FieldBloater.tscn"),
	&"elite": preload("res://game/induction/creatures/FieldElite.tscn"),
}

@export var reload_practice_seconds: float = 2.0
## Covers an empty rail magazine (2.7 s) plus input and physics tick order.
@export_range(0.0, 3.0, 0.05) var reload_finish_grace_seconds: float = 2.75
@export_range(0.0, 0.38, 0.01) var final_contact_seconds: float = 0.36
@onready var orders: Node3D = $"../Orders"
var step: int = -1
var _reload_start: float = -1.0
var _reloaded: bool = false
var _returning: bool = false
var _evacuating: bool = false
var _show_exit_after: float = 0.0


func _scene_for(kind: StringName) -> PackedScene:
	if CREATURES.has(kind):
		return CREATURES[kind]
	return super._scene_for(kind)


func start_mission(new_player: FpsPlayer) -> void:
	super.start_mission(new_player)
	lever.locked_prompt_default = ""
	stats["mission_id"] = &"field_belfry"
	# Let the player see a pack before the gallery without firing on a
	# stationary beginner. Survivors count toward the existing bridgehead.
	var delay: float = 0.18
	for anchor: Node3D in $"../Forecourt".get_children():
		_queue_spawn(anchor.global_position, &"xeno", &"rim", delay, false)
		delay += 0.18
	orders.finished.connect(_resume)
	orders.rotation_pause.connect(_rotation_pause)
	CombatEvents.reload_finished.connect(_on_reload)
	CombatEvents.hit_landed.connect(_on_lesson_hit)
	player.defence_event.connect(_on_defence_result)
	_begin(Step.MOVE)
	if orders.preparing:
		$"../MonsterPrewarm".begin()


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName, aggro: bool) -> Node3D:
	var enemy: Node3D = super._spawn_enemy(pos, kind, segment, aggro)
	if segment == &"rim" and kind == &"xeno" and not aggro:
		enemy.setup_feeding(5.5)
	return enemy


func _rotation_pause(on: bool) -> void:
	staging.emit(on)


func _begin(next: int) -> void:
	step = next
	if step == Step.MOVE:
		staging.emit(true)
		orders.play_order(step, player)
		return
	orders.live_order(step)
	if step == Step.CLEAR:
		# The train reports in while Seven is still covering the south bank.
		orders.call_in(Step.END, true)


func _resume() -> void:
	staging.emit(false)


func _on_door_reached() -> void:
	if phase == &"exit" and not _evacuating and player.alive:
		_evacuating = true
		step = Step.END
		orders.finish_field(step)
		super._on_door_reached()


func _on_reload(id: StringName) -> void:
	if step != Step.RELOAD or spawned_segments.has(&"gallery3"):
		return
	var gun: WeaponData = player.weapons.current
	# Melee calibration also emits reload_finished.
	if gun != null and gun.id == id and gun.kind == WeaponData.Kind.FIREARM:
		_reloaded = true
		orders.acknowledge(&"reload")


func _on_lesson_hit(info: HitInfo) -> void:
	if info.attacker != player or info.damage <= 0.0 or not is_instance_valid(info.target):
		return
	if not enemies.is_ancestor_of(info.target):
		return
	if step == Step.FIRE and not info.is_melee:
		orders.acknowledge(&"fire")
	elif step in [Step.FIRE, Step.BLADE, Step.RELOAD] and info.is_melee and info.weapon_id != &"parry":
		orders.acknowledge(&"melee")


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	# The inherited mission owns the actual award, including the full-armour cap.
	var gained: float = float(stats.get("armor_gained", 0.0))
	super._on_enemy_killed(enemy, info)
	if phase == &"clear" and is_instance_valid(enemy) and enemies.is_ancestor_of(enemy):
		_show_exit_after = _clock + final_contact_seconds
	if step in [Step.FIRE, Step.BLADE, Step.RELOAD] and float(stats.get("armor_gained", 0.0)) > gained:
		orders.acknowledge(&"armor")


func _on_defence_result(result: StringName, _attacker: Node3D) -> void:
	if step != Step.BRIDGE and step != Step.CROSS and step != Step.HOLD:
		return
	if result in [&"dodged", &"perfect_dodge"]:
		orders.acknowledge(result)


func close_attacker(reach: float) -> bool:
	# Keep the lesson's narrower entry radius, but never advertise a swing
	# through cover, outside its arc or while the weapon is unavailable.
	return player.weapons.field_melee_in_reach(reach)


func scope_available() -> bool:
	return phase == &"relay" and not _returning and not _north_clear()


func _needs_reload() -> bool:
	var kit: WeaponSystem = player.weapons
	# Quick melee borrows a blade. The cycle origin remains the selected item.
	var gun: WeaponData = kit.cycle_target(0)
	if gun == null or gun.kind != WeaponData.Kind.FIREARM:
		return false
	var full: int = gun.magazine_size + int(gun.chamber)
	return int(kit.magazine.get(gun.id, 0)) < full and kit.reserve_for(gun.caliber) > 0


func _beat_ready(prev: StringName, next: StringName, at_alive: int) -> bool:
	if not super._beat_ready(prev, next, at_alive):
		return false
	# A quiet reload window, with an escape for a full magazine or a melee-only run.
	if next == &"gallery3":
		if _reload_start < 0.0:
			_reload_start = _clock
			return false
		if step != Step.RELOAD:
			return false
		if _needs_reload() and not _reloaded:
			# Let an accepted late tap finish and receive its lesson credit.
			# Cancelling releases the cue. Restarting never extends this deadline.
			var window: float = reload_practice_seconds
			if player.weapons.reloading:
				window += reload_finish_grace_seconds
			return _clock - _reload_start >= window
	return true


func _physics_process(delta: float) -> void:
	if player == null or not player.alive or _evacuating or orders.active:
		return
	super._physics_process(delta)
	if not player.alive or player.locked or _evacuating:
		return
	var next: int = step
	match phase:
		&"approach":
			if _gallery_clear():
				next = Step.LEVER
			elif _reload_start >= 0.0 and not spawned_segments.has(&"gallery3"):
				next = Step.RELOAD
			elif spawned_segments.has(&"gallery2") and step < Step.BLADE:
				next = Step.BLADE
			elif gallery_entered and step < Step.FIRE:
				next = Step.FIRE
		&"bridge":
			next = Step.BRIDGE
		&"relay":
			next = Step.RELAY if _north_clear() else Step.CROSS
		&"hold":
			next = Step.HOLD
		&"bell":
			next = Step.BELL
		&"clear":
			next = Step.CLEAR
		&"exit":
			# Leave the last hit legible before changing the route caption.
			if _clock >= _show_exit_after:
				next = Step.EXIT
	if next != step:
		_begin(next)
	var mouth: Vector3 = waypoints.get_node("GalleryMouth").global_position
	if _returning and (player.global_position.x >= 18.0 or player.global_position.distance_to(mouth) < 2.6):
		_returning = false


func _on_lever_pulled() -> void:
	super._on_lever_pulled()
	_returning = phase == &"bridge"
	# The winch draws any untouched scavengers toward the returning player.
	for enemy: Node3D in enemies.get_children():
		if enemy.is_in_group(&"xeno_feeding") and _live(enemy):
			enemy.setup_swarm(player, false, Vector3.INF)


func restore_checkpoint(new_player: FpsPlayer) -> void:
	super.restore_checkpoint(new_player)
	_show_exit_after = 0.0
	_evacuating = false
	_returning = false
	step = Step.CROSS if checkpoint_id == &"bridge" else Step.BELL
	orders.restore(step)


func objective_info() -> Dictionary:
	var info: Dictionary = super.objective_info()
	if player == null:
		return info
	if phase == &"approach":
		if not gallery_entered:
			const PASSAGE_EXIT_Z := 45.0
			if player.global_position.z > PASSAGE_EXIT_Z:
				info.text = GameText.text("field.passage", "Go straight, then left into maintenance", {})
			else:
				info.text = GameText.text("field.first_path", "Raise the bridge · Left passage", {})
		elif not _gallery_clear():
			var wave := 3 if spawned_segments.has(&"gallery3") else (2 if spawned_segments.has(&"gallery2") else 1)
			info.text = GameText.text("field.gallery_dead", "Clear a path to the winch · Wave {count}/3", {"count": wave})
			# Lead through the passage until the fight itself is the obstacle.
			# The base mission supplies the nearest living gallery enemy.
			var left := _left(&"gallery") + _left(&"gallery2") + _left(&"gallery3")
			if wave == 3 and left == 1 and info.target != lever:
				info.text = GameText.text("field.last_bug", "Clear the last bug to unlock the winch", {})
			elif player.global_position.distance_to(lever.global_position) < 3.0:
				info.text = GameText.text("field.locked", "Winch locked · Clear the gallery", {})
			else:
				info.target = lever
	elif phase in [&"bell", &"clear"]:
		# Don't point back to the bell after the signal has been sent.
		info.text = GameText.text("field.south", "Cover the train on the south bank", {})
		if phase == &"bell":
			info.target = _nearest_of([], waypoints.get_node("BankCenter") as Node3D)
	elif info.id == &"d54_m1_return":
		info.text = GameText.text("field.resume", "Return to the relay to resume charging", {})
	elif info.id == &"d54_m1_hold":
		if relay_progress >= 1.0:
			info.text = GameText.text("field.relay_clear", "Relay charged · Clear the altar", {})
		else:
			info.text = GameText.text("field.hold", "Hold the relay to clear the train", {})
	elif phase == &"exit" and not back_door.call(&"is_open"):
		info.text = GameText.text("field.opening", "Gate opening. Move to the exit", {})
	elif phase == &"relay" and _north_clear():
		info.text = GameText.text("field.console", "Start the relay to clear the train", {})
	elif _returning and (phase == &"bridge" or phase == &"relay"):
		info.text = GameText.text("field.return", "Backtrack to the footbridge", {})
		info.target = waypoints.get_node("GalleryMouth")
	elif phase == &"bridge":
		info.text = GameText.text("field.rising", "The bridge is rising", {})
	return info
