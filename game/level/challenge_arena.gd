class_name ChallengeArena
extends Node3D
## Optional three-wave encounter. Main-level rules stay independent; the challenge registers its
## own kill/treasure budgets only when those rewards become available.

signal started()
signal wave_started(wave: int)
signal completed()
signal reward_claimed()

@export_range(1, 4) var chapter: int = 1
@export var initial_delay: float = 0.9
@export var between_wave_delay: float = 2.0
@export var accent_color: Color = Color("45e6fa")
@export var floor_color: Color = Color("101a25")
@export var wall_color: Color = Color("182b36")
@export var light_color: Color = Color("68dffa")

var player: FpsPlayer
var inside: bool = false
var active: bool = false
var finished: bool = false
var claimed: bool = false
var wave_index: int = 0
var live_enemies: Array[Enemy] = []
var total_enemies: int = 0
var _return_transform := Transform3D.IDENTITY
var _next_wave_left: float = -1.0

@onready var arrival: Node3D = $Arrival
@onready var wave_host: Node3D = $WaveEnemies
@onready var spawn_points: Node3D = $SpawnPoints
@onready var banner: Label3D = $WaveBanner
@onready var cache: RiftCache = $RewardCache
@onready var treasure: Area3D = $RewardTreasure


func _ready() -> void:
	player = get_tree().get_first_node_in_group(&"player") as FpsPlayer
	($Navigation as NavigationRegion3D).enabled = false
	_apply_palette()
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	total_enemies = 0
	for wave in wave_plan():
		(
				total_enemies
		) += (
				int(wave.get(&"scroller", 0))
				+ int(wave.get(&"keyboard", 0))
				+ int(wave.get(&"colossus", 0))
		)
	treasure.monitoring = false
	treasure.collision_layer = 0
	treasure.visible = false
	treasure.remove_from_group(&"treasure")
	_refresh_banner()


func _apply_palette() -> void:
	($Floor as MeshInstance3D).material_override.albedo_color = floor_color
	($NorthWall as MeshInstance3D).material_override.albedo_color = wall_color
	($Trim as MeshInstance3D).material_override.albedo_color = accent_color
	($Trim as MeshInstance3D).material_override.emission = accent_color
	($KeyLight as OmniLight3D).light_color = light_color
	($Ceiling as MeshInstance3D).visible = chapter != 4


func wave_plan() -> Array[Dictionary]:
	match chapter:
		1:
			return [
				{ &"scroller": 4 },
				{ &"scroller": 3, &"keyboard": 1 },
				{ &"scroller": 5, &"keyboard": 2 },
			]
		2:
			return [
				{ &"scroller": 4, &"keyboard": 1 },
				{ &"scroller": 4, &"keyboard": 2 },
				{ &"scroller": 3, &"colossus": 1 },
			]
		3:
			return [
				{ &"scroller": 5 },
				{ &"scroller": 4, &"keyboard": 2 },
				{ &"scroller": 6, &"colossus": 1 },
			]
		_:
			return [
				{ &"scroller": 5, &"keyboard": 1 },
				{ &"scroller": 4, &"keyboard": 2 },
				{ &"scroller": 4, &"keyboard": 2, &"colossus": 1 },
			]


func enter(actor: FpsPlayer) -> void:
	if actor == null or not actor.alive:
		return
	player = actor
	_return_transform = player.global_transform
	inside = true
	($Navigation as NavigationRegion3D).enabled = true
	if not active and not finished:
		active = true
		GameState.register_enemies(total_enemies)
		_next_wave_left = initial_delay
		started.emit()
	_set_enemy_simulation(true)
	_teleport(arrival.global_transform)
	_refresh_banner()


func leave(actor: FpsPlayer) -> void:
	if actor == null or not inside:
		return
	inside = false
	_set_enemy_simulation(false)
	($Navigation as NavigationRegion3D).enabled = false
	_teleport(_return_transform)
	_refresh_banner()


func _teleport(target_transform: Transform3D) -> void:
	player.intent.clear()
	player.velocity = Vector3.ZERO
	player.global_transform = target_transform
	player.rotation.y = target_transform.basis.get_euler().y
	player.pitch = 0.0
	player.head.rotation.x = 0.0
	player.camera.call(&"reset_view")


func _physics_process(delta: float) -> void:
	if not active or finished or not inside:
		return
	if player == null or not player.alive:
		return
	if _next_wave_left > 0.0:
		_next_wave_left = maxf(0.0, _next_wave_left - delta)
		if _next_wave_left <= 0.0:
			_advance_wave()
	if not live_enemies.is_empty():
		_refresh_banner()


func _advance_wave() -> void:
	if wave_index >= 3:
		_complete()
		return
	_spawn_wave(wave_index)
	wave_started.emit(wave_index + 1)
	GameState.notify(&"rift.wave_started", "Rift wave {wave}/3", { "wave": wave_index + 1 })
	_refresh_banner()


func _spawn_wave(index: int) -> void:
	var plan: Dictionary = wave_plan()[index]
	var serial := 0
	for kind in [&"scroller", &"keyboard", &"colossus"]:
		for count in int(plan.get(kind, 0)):
			var scene := load(_enemy_scene(kind)) as PackedScene
			if scene == null:
				continue
			var enemy := scene.instantiate() as Enemy
			wave_host.add_child(enemy)
			var marker := (
					spawn_points.get_child(
							(serial + index * 3) % spawn_points.get_child_count()
					) as Node3D
			)
			enemy.global_position = marker.global_position
			enemy.target = player
			enemy.set_meta(&"challenge_arena", self)
			live_enemies.append(enemy)
			enemy.call(&"_set_state", &"chase")
			serial += 1


func _enemy_scene(kind: StringName) -> String:
	match kind:
		&"keyboard":
			return (
					"res://game/enemies/KeyboardWarriorC1.tscn" if chapter == 1
					else "res://game/enemies/KeyboardWarrior.tscn"
			)
		&"colossus":
			return "res://game/enemies/Colossus.tscn"
	match chapter:
		1:
			return "res://game/enemies/Scroller.tscn"
		2:
			return "res://game/enemies/ScrollerC2.tscn"
		3:
			return "res://game/enemies/ScrollerC3.tscn"
		_:
			return "res://game/enemies/ScrollerC4.tscn"


func _on_enemy_killed(enemy: Node3D, _info: HitInfo) -> void:
	var typed := enemy as Enemy
	if typed == null or not live_enemies.has(typed):
		return
	live_enemies.erase(typed)
	_refresh_banner()
	if live_enemies.is_empty() and inside and not finished:
		wave_index += 1
		_next_wave_left = between_wave_delay


func _complete() -> void:
	if finished:
		return
	finished = true
	active = false
	treasure.visible = true
	treasure.collision_layer = 16
	treasure.monitoring = true
	treasure.add_to_group(&"treasure")
	GameState.register_treasure(1)
	cache.set_available(true)
	GameState.notify(&"rift.complete", "Rift cleared · cache unlocked", {})
	completed.emit()
	_refresh_banner()


func claim_reward(actor: FpsPlayer) -> bool:
	if not finished or claimed or actor == null or not actor.alive:
		return false
	claimed = true
	var lowest: StringName = &"garlic_aura"
	var lowest_level := 4
	for id in OccultSystem.IDS:
		var level := actor.occult.level_of(id)
		if level < lowest_level:
			lowest_level = level
			lowest = id
	actor.occult.collect(lowest)
	actor.heal(25.0, &"rift_cache", false)
	# D-29: the cache refills every owned gun's reserve by one box, so any build can keep going.
	for owned_gun in actor.weapons.owned_firearms():
		var box: int = owned_gun.ammo_box if owned_gun.ammo_box > 0 else owned_gun.magazine_size
		actor.weapons.add_reserve(owned_gun.caliber, box)
	GameState.add_score(750)
	CombatEvents.pickup_collected.emit(&"rift_cache", 1)
	GameState.notify(&"rift.reward", "Cache claimed · occult +1", {})
	cache.mark_opened()
	reward_claimed.emit()
	return true


func _set_enemy_simulation(enabled: bool) -> void:
	for enemy in live_enemies:
		if not is_instance_valid(enemy) or not enemy.is_alive():
			continue
		enemy.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
		if enabled:
			enemy.target = player


func _refresh_banner() -> void:
	if banner == null:
		return
	if finished:
		banner.text = GameText.text("rift.banner_done", "CACHE UNLOCKED", {})
	elif not active:
		banner.text = GameText.text("rift.banner_ready", "RIFT // 03 WAVES", {})
	else:
		(
				banner.text
		) = GameText.text(
				"rift.banner_wave",
				"WAVE {wave}/3 · {left}",
				{ "wave": mini(wave_index + 1, 3), "left": live_enemies.size() }
		)
