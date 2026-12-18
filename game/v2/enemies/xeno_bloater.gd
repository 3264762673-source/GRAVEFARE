extends XenoEnemy
## D40-MONSTERS 自爆囊虫 (docs/design_v2.md §18.4): rushes the marine at 6 m/s, stops within
## `trigger_range`, swells with a red `unblockable` telegraph for `swell_time` and bursts: 40 damage
## to the marine in `blast_radius` through resolve_enemy_attack (block / parry useless, dodge
## invulnerability avoids it) and to every other enemy in range through CombatRules (weapon_id
## bloater_burst, so other bloaters chain). Killed early, it bursts where it died after
## `death_delay`. Once the swell starts only death stops it (no hit or shove cancels it).
## A glory / execution kill still bursts but spares the executioner (they were invulnerable at
## the kill and would otherwise eat a blast they could not avoid).

@export var trigger_range: float = 2.0
@export var swell_time: float = 0.8
@export var blast_radius: float = 3.5
@export var blast_damage: float = 40.0
@export var death_delay: float = 0.15
## Model scale reached at the end of the swell (uniform, pulsing on top).
@export var swell_scale: float = 1.3
@export var run_clip_speed: float = 1.3

## True from the start of the swell until the burst.
var swelling: bool = false
## True once the burst happened (or is scheduled after death).
var exploded: bool = false
## Last blast summary (checks): {"position", "player_result", "enemies_hit"}.
var last_blast: Dictionary = {}
var _model_base_scale: Vector3 = Vector3.ONE
## The executioner when it died in a glory / cinematic execution (spared by the burst).
var _spared: Node3D
var _burst_timer: SceneTreeTimer

@onready var _swell_glow: Node3D = find_child("SwellGlow", true, false) as Node3D
@onready var _swell_light: OmniLight3D = find_child("SwellLight", true, false) as OmniLight3D


func _ready() -> void:
	super._ready()
	_model_base_scale = model_root.scale
	_show_swell(0.0)


func _apply_tuning() -> void:
	charger = false
	var tuning_script: Script = load("res://game/v2/v2_tuning.gd") as Script
	(
			trigger_range
	) = float(tuning_script.call(&"number", self, &"v2.bloater.trigger_range", trigger_range))
	swell_time = float(tuning_script.call(&"number", self, &"v2.bloater.swell_time", swell_time))
	(
			blast_radius
	) = float(tuning_script.call(&"number", self, &"v2.bloater.blast_radius", blast_radius))
	(
			blast_damage
	) = float(tuning_script.call(&"number", self, &"v2.bloater.blast_damage", blast_damage))
	var hp: float = float(
			tuning_script.call(&"number", self, &"v2.bloater.health", data.max_health)
	)
	var speed: float = float(
			tuning_script.call(&"number", self, &"v2.bloater.speed", data.move_speed)
	)
	if not is_equal_approx(hp, data.max_health) or not is_equal_approx(speed, data.move_speed):
		data = data.duplicate() as EnemyData
		data.max_health = hp
		data.move_speed = speed
		health = hp


func _chase(delta: float) -> Vector3:
	if target != null and state == &"chase" and _target_distance() <= trigger_range:
		start_swell()
		return Vector3.ZERO
	return super._chase(delta)


## Begin the red swell (also callable by checks / scripted encounters).
func start_swell() -> void:
	if swelling or exploded or not is_alive():
		return
	_release_token()
	_set_state(&"windup")
	swelling = true
	windup_time = swell_time
	telegraph(&"unblockable", swell_time)
	CombatEvents.enemy_cue.emit(self, &"bloater_swell")


func _set_state(next: StringName) -> void:
	# Point of no return: during the swell only the burst (attack), death or an execution
	# change state; staggers and shoves still move the body but do not cancel the swell.
	if swelling and next != &"attack" and next != &"dead" and next != &"executed":
		return
	super._set_state(next)
	if next == &"windup" and swelling:
		windup_time = swell_time


func receive_hit(info: HitInfo) -> void:
	if not swelling:
		super.receive_hit(info)
		return
	# Swelling: damage only (no stagger / shove); lethal damage bursts it early.
	if not is_alive():
		return
	health -= info.damage * damage_taken_multiplier()
	if health <= 0.0:
		info.killed = true
		info.overkill = true
		_die(info)


## Attack frame of the swell: burst now.
func _try_hit(_damage: float, _reach: float) -> void:
	if exploded or not is_alive():
		return
	exploded = true
	var at := global_position
	_blast(at, null)
	# The bloater dies in its own blast (gibs through the normal kill path).
	var info := HitInfo.new()
	info.attacker = self
	info.target = self
	info.position = aim_point()
	info.direction = Vector3.UP
	info.normal = Vector3.UP
	info.weapon_id = &"bloater_burst"
	info.damage = maxf(health, data.max_health) + 1.0
	info.overkill = true
	info.region = &"torso"
	CombatRules.resolve(info, false, false)


func _die(info: HitInfo) -> void:
	if state == &"executed":
		_spared = info.attacker
	info.overkill = true
	super._die(info)
	_show_swell(0.0)
	model_root.scale = _model_base_scale
	if exploded:
		return
	# Killed before the burst: burst where it fell after death_delay.
	exploded = true
	var at := global_position
	_burst_timer = get_tree().create_timer(death_delay, false)
	_burst_timer.timeout.connect(_delayed_blast.bind(at))


func _delayed_blast(at: Vector3) -> void:
	_burst_timer = null
	if not is_inside_tree():
		return
	_blast(at, _spared)


## Damage the marine and other enemies within blast_radius of `at` (line of sight on the world
## layer), then announce CombatEvents.explosion. `spare` is never damaged.
func _blast(at: Vector3, spare: Node3D) -> void:
	var center := at + Vector3(0, 0.7, 0)
	var space := get_world_3d().direct_space_state
	var player_result: StringName = &""
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player != null and player.alive and player != spare:
		var chest := player.global_position + Vector3(0, 0.9, 0)
		var in_range := chest.distance_to(center) <= blast_radius + 0.3
		if (
				not in_range
				and player.defence_enabled
				and player.is_dodging()
				and player.dodge_invulnerable()
		):
			# Dodged out of the blast during the invulnerability: still an evaded attack (cues).
			(
					in_range
			) = (
					(player.dodge_start_position + Vector3(0, 0.9, 0)).distance_to(center)
					<= blast_radius + 0.3
			)
		if in_range and _clear(space, center, chest, player):
			if player.defence_enabled:
				(
						player_result
				) = player.resolve_enemy_attack(self, blast_damage, &"unblockable", data.id)
			else:
				player.take_damage(blast_damage, at, data.id)
				player_result = &"hit"
			CombatEvents.enemy_attack.emit(self, data.attack_id)
	var hit_count := 0
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if enemy == null or enemy == self or enemy == spare or not is_instance_valid(enemy):
			continue
		if not bool(enemy.call(&"is_hittable")):
			continue
		var point: Vector3 = enemy.call(&"aim_point")
		if (
				point.distance_to(center) > blast_radius + 0.4
				or not _clear(space, center, point, enemy)
		):
			continue
		var info := HitInfo.new()
		info.attacker = self
		info.target = enemy
		info.position = point
		var dir := point - center
		info.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
		info.normal = -info.direction
		info.weapon_id = &"bloater_burst"
		info.damage = blast_damage
		info.distance = dir.length()
		info.region = &"torso"
		CombatRules.resolve(info, false, false)
		hit_count += 1
	last_blast = { "position": at, "player_result": player_result, "enemies_hit": hit_count }
	CombatEvents.explosion.emit(center, blast_radius)


func _clear(
		space: PhysicsDirectSpaceState3D,
		from: Vector3,
		to: Vector3,
		target_node: Node3D
) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := space.intersect_ray(query)
	return hit.is_empty() or hit.collider == target_node


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if swelling and is_alive():
		var t := clampf(_state_time / maxf(swell_time, 0.05), 0.0, 1.0)
		_show_swell(t)


## t in [0, 1]: body swells and pulses faster, the core glow and red light grow.
func _show_swell(t: float) -> void:
	if t <= 0.0:
		if _swell_glow != null:
			_swell_glow.visible = false
		if _swell_light != null:
			_swell_light.visible = false
		return
	var pulse := 0.04 * sin(t * t * 40.0)
	model_root.scale = _model_base_scale * (1.0 + (swell_scale - 1.0) * t + pulse)
	if _swell_glow != null:
		_swell_glow.visible = true
		_swell_glow.scale = Vector3.ONE * lerpf(0.6, 1.6, t)
	if _swell_light != null:
		_swell_light.visible = true
		_swell_light.light_energy = lerpf(1.0, 6.0, t)


func is_executable() -> bool:
	# Not while swelling: the burst is already committed.
	return not swelling and super.is_executable()


func _exit_tree() -> void:
	super._exit_tree()
	if _burst_timer != null and _burst_timer.timeout.is_connected(_delayed_blast):
		_burst_timer.timeout.disconnect(_delayed_blast)
	_burst_timer = null


func _play_state_anim(next: StringName) -> void:
	match next:
		&"idle":
			_play(&"idle")
		&"chase":
			_play(&"run", run_clip_speed)
		&"windup":
			_play(&"swell", 0.8 / maxf(swell_time, 0.1))
		&"stagger":
			_play(&"hit", 1.4)
		&"attack", &"lunge":
			pass
		_:
			super._play_state_anim(next)
