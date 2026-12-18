extends XenoEnemy
## D40-MONSTERS 吐酸异种 (docs/design_v2.md §18.4): a ranged xeno that keeps 8-14 m from the
## marine and spits green acid globs (XenoAcid.tscn, 14 m/s, 12 damage, `normal` attack: dodge,
## block or parry it). Backs off when the marine closes in and only spits again from a distance.
## Uses the shared enemy state machine: windup = rear back, attack = release the glob (_try_hit),
## so chainsword staggers, blocks, glory kills and parry shoves all behave like other xenos.

## D40-LEAK: loaded in _ready (main thread), not preloaded. This script is compiled on a loader
## thread when a level stages XenoSpitter.tscn in the background (load_threaded_request), and a
## preload of a scene that is not cached yet leaks one RefCounted per such load in Godot 4.7
## ("ObjectDB instance leaked at exit"). Each spitter holds the (cached) scene from _ready, so the
## first spit never loads.
const ACID_SCENE_PATH := "res://game/v2/enemies/XenoAcid.tscn"

## Preferred distance band (m). Closer than keep_min it backs off; farther than keep_max (or with
## no clear line) it walks in.
@export var keep_min: float = 8.0
@export var keep_max: float = 14.0
## Within this distance it only retreats (no spitting at close range).
@export var panic_range: float = 5.0
@export var acid_speed: float = 14.0
## Seconds between globs (attack cooldown).
@export var fire_interval: float = 1.2
## Retreat speed as a fraction of move_speed.
@export var retreat_factor: float = 0.9
## Spits at the marine's chest; 0 = no lead (strafing dodges it), 1 = full lead.
@export_range(0.0, 1.0, 0.05) var aim_lead: float = 0.0
@export var spit_clip_speed: float = 1.3
@export var walk_clip_speed: float = 1.6

## &"approach", &"hold" or &"retreat" (checks and presentation read it).
var move_mode: StringName = &"hold"
## Globs this spitter fired (checks).
var shots_fired: int = 0
var _acid_scene: PackedScene

@onready var _mouth: Node3D = find_child("Mouth", true, false) as Node3D
@onready var _spit_glow: OmniLight3D = get_node_or_null(^"SpitGlow") as OmniLight3D


func _apply_tuning() -> void:
	# Own keys (v2.spitter.*); never the swarm's bite/speed or charged-pounce roll.
	charger = false
	var tuning_script: Script = load("res://game/v2/v2_tuning.gd") as Script
	keep_min = float(tuning_script.call(&"number", self, &"v2.spitter.keep_min", keep_min))
	keep_max = float(tuning_script.call(&"number", self, &"v2.spitter.keep_max", keep_max))
	acid_speed = float(tuning_script.call(&"number", self, &"v2.spitter.acid_speed", acid_speed))
	(
			fire_interval
	) = float(tuning_script.call(&"number", self, &"v2.spitter.fire_interval", fire_interval))
	var hp: float = float(
			tuning_script.call(&"number", self, &"v2.spitter.health", data.max_health)
	)
	var speed: float = float(
			tuning_script.call(&"number", self, &"v2.spitter.speed", data.move_speed)
	)
	var acid: float = float(
			tuning_script.call(&"number", self, &"v2.spitter.acid_damage", data.attack_damage)
	)
	# fire_interval is the whole spit cycle: windup + recover + cooldown.
	var cooldown := maxf(0.05, fire_interval - data.attack_windup - data.attack_recover)
	if (
			not is_equal_approx(hp, data.max_health)
			or not is_equal_approx(speed, data.move_speed)
			or not is_equal_approx(acid, data.attack_damage)
			or not is_equal_approx(cooldown, data.attack_cooldown)
	):
		data = data.duplicate() as EnemyData
		data.max_health = hp
		data.move_speed = speed
		data.attack_damage = acid
		data.attack_cooldown = cooldown
		health = hp


func _chase(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var dist := _target_distance()
	var sees := _can_see(target)
	if dist < keep_min:
		_set_move_mode(&"retreat")
		if dist >= panic_range and sees and _try_start_spit():
			return Vector3.ZERO
		return _retreat_velocity(delta)
	if dist <= keep_max and sees:
		_set_move_mode(&"hold")
		_face_target(delta)
		_try_start_spit()
		return Vector3.ZERO
	_set_move_mode(&"approach")
	return _approach_velocity(delta)


func _try_start_spit() -> bool:
	if _attack_cooldown > 0.0 or state != &"chase":
		return false
	var tokens := AttackTokens.find(self)
	if tokens != null and not tokens.acquire(self, data.token_kind, is_on_screen()):
		return false
	_has_token = tokens != null
	_set_state(&"windup")
	return true


func _approach_velocity(delta: float) -> Vector3:
	_repath -= delta
	if _repath <= 0.0:
		_repath = repath_interval
		agent.target_position = target.global_position
	var next := agent.get_next_path_position()
	var dir := next - global_position
	dir.y = 0.0
	if dir.length() < 0.05 or agent.is_navigation_finished():
		dir = target.global_position - global_position
		dir.y = 0.0
	if dir.length() < 0.01:
		return Vector3.ZERO
	dir = dir.normalized()
	_face_dir(dir, delta)
	return dir * data.move_speed


## Back away from the marine while still facing it; slide sideways off walls behind.
func _retreat_velocity(delta: float) -> Vector3:
	_face_target(delta)
	var away := global_position - target.global_position
	away.y = 0.0
	if away.length() < 0.01:
		away = global_basis.z
	away = away.normalized()
	var probe := PhysicsRayQueryParameters3D.create(
			global_position + Vector3(0, 0.6, 0),
			global_position + Vector3(0, 0.6, 0) + away * 1.2,
			1
	)
	if not get_world_3d().direct_space_state.intersect_ray(probe).is_empty():
		# Wall behind: sidestep (deterministic side per instance).
		var side := away.cross(Vector3.UP) * (1.0 if hash(name) % 2 == 0 else -1.0)
		away = side.normalized()
	return away * data.move_speed * retreat_factor


func _set_move_mode(mode: StringName) -> void:
	if mode == move_mode:
		return
	move_mode = mode
	if state == &"chase":
		_play_state_anim(&"chase")


## Attack frame: release one glob from the mouth at the marine's chest (no melee reach check).
func _try_hit(damage: float, _reach: float) -> void:
	if target == null or not target.alive or not is_inside_tree():
		return
	var from := _mouth.global_position if _mouth != null else global_position + Vector3(0, 1.35, 0)
	var aim := target.global_position + Vector3(0, 0.95, 0)
	if aim_lead > 0.0:
		aim += target.velocity * (from.distance_to(aim) / maxf(acid_speed, 0.1)) * aim_lead
	if _acid_scene == null:
		_acid_scene = load(ACID_SCENE_PATH) as PackedScene
	var acid := _acid_scene.instantiate()
	acid.set(&"speed", acid_speed)
	acid.set(&"damage", damage)
	get_parent().add_child(acid)
	acid.call(&"launch", from, aim - from, self)
	shots_fired += 1
	CombatEvents.enemy_attack.emit(self, data.attack_id)


func _ready() -> void:
	super._ready()
	_acid_scene = load(ACID_SCENE_PATH) as PackedScene


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _spit_glow != null:
		var charging := state == &"windup"
		_spit_glow.visible = charging
		if charging:
			var windup := windup_time if windup_time > 0.0 else data.attack_windup
			(
					_spit_glow.light_energy
			) = lerpf(0.5, 3.0, clampf(_state_time / maxf(windup, 0.05), 0.0, 1.0))


func _play_state_anim(next: StringName) -> void:
	match next:
		&"idle":
			_play(&"idle")
		&"chase":
			match move_mode:
				&"retreat":
					_play(&"retreat", 1.2)
				&"approach":
					_play(&"walk", walk_clip_speed)
				_:
					_play(&"idle")
		&"windup":
			_play(&"spit", spit_clip_speed)
		&"stagger":
			_play(&"hit", 1.4)
		&"attack":
			pass
		_:
			super._play_state_anim(next)
