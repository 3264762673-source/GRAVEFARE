extends SquadBoss
## 算法, final boss (design.md §5): 10 m hovering core, 15000 health, arena of 16 tiles.
## Phase 1: rotating ring lasers (`laser_beams` low beams sweeping around the core out to
##   `laser_length`; jump over them) + falling blocks (red circles of `block_radius` on heroes).
## Phase 2: data-line tentacles: a circle of `tentacle_radius` locks on each hero; heroes still
##   inside when it lands are rooted for `tentacle_root_time` and damaged.
## Phase 3: arena tiles under the heroes warn for `tile_warn_time` (1.5 s, flashing red), then
##   drop; dropped tiles restore after `tile_restore_time`. Plus summons.
## Arena tile contract (SQ-VIS ArenaCore.tscn): nodes in group `arena_tile` with warn(seconds),
## drop(), restore(); optional `tile_radius` property (judgment and telegraph radius) and
## is_dropped(). The scene root stays on the ground; the core floats at `hover_height`.

const ATTACK_LASER := &"algorithm_ring_laser"
const ATTACK_BLOCKS := &"algorithm_blocks"
const ATTACK_TENTACLES := &"algorithm_tentacles"
const ATTACK_TILES := &"algorithm_tiles"
const ATTACK_SUMMON := &"algorithm_summon"

@export var orbit_radius: float = 8.0
@export var orbit_speed: float = 0.25
@export_group("Ring laser")
@export var laser_beams: int = 4
@export var laser_length: float = 28.0
@export var laser_turn_speed: float = 55.0
@export var laser_time: float = 4.0
@export var laser_windup: float = 1.2
## Beam half-width (m) and height above the arena floor; heroes above `laser_jump_clearance`
## are jumping over it.
@export var laser_width: float = 0.6
@export var laser_jump_clearance: float = 0.8
@export var laser_damage_scale: float = 0.5
@export_group("Falling blocks")
@export var block_radius: float = 2.5
@export var blocks_per_hero: int = 2
@export var block_windup: float = 1.3
@export var block_damage_scale: float = 0.8
@export_group("Tentacles")
@export var tentacle_radius: float = 1.8
@export var tentacle_windup: float = 1.0
@export var tentacle_root_time: float = 2.0
@export var tentacle_damage_scale: float = 0.4
@export_group("Tiles")
@export var tile_warn_time: float = 1.5
@export var tile_restore_time: float = 7.0
@export var tiles_per_wave: int = 4
## Never drop below this many standing tiles.
@export var min_standing_tiles: int = 8
@export var default_tile_radius: float = 4.0
@export_group("Summon")
@export var summon_scenes: Array[PackedScene] = [preload("res://game/squad/enemies/Imp.tscn"), preload("res://game/squad/enemies/Flyer.tscn")]
@export var summon_count: int = 4
@export var summon_windup: float = 1.0
@export var max_minions: int = 8

var _arena_center: Vector3 = Vector3.ZERO
var _orbit_angle: float = 0.0
var _laser_angle: float = 0.0
var _block_points: Array[Vector3] = []
var _tentacle_points: Array[Vector3] = []
var _warned_tiles: Array[Node3D] = []
var _dropped: Array[Dictionary] = []
var _minions: Array[Node3D] = []
## Last ring-laser hit per hero in attack-state seconds (D36-FULLRUN fix: the base `_attack_hit` is a
## `Dictionary[Node3D, bool]`, so a time stored there read back as 1.0 and the 0.5 s re-hit guard
## stopped working 1.5 s into the sweep; a hero inside a beam was hit every physics frame).
var _laser_hit_at: Dictionary[Node3D, float] = {}


func _on_ready() -> void:
	flying = true
	_arena_center = global_position


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_step_tiles(delta)


func _chase_motion(delta: float) -> Vector3:
	_orbit_angle += orbit_speed * delta
	var goal: Vector3 = _arena_center + Vector3(cos(_orbit_angle), 0.0, sin(_orbit_angle)) * orbit_radius
	var to: Vector3 = goal - global_position
	to.y = 0.0
	_face_target(delta)
	return to.limit_length(_move_speed())


func _idle_motion(delta: float) -> Vector3:
	return _chase_motion(delta) * 0.5


func _pick_move(_distance: float) -> StringName:
	var options: Array[StringName] = []
	match phase:
		1:
			options.append_array([ATTACK_LASER, ATTACK_BLOCKS])
		2:
			options.append_array([ATTACK_TENTACLES, ATTACK_BLOCKS, ATTACK_LASER])
		_:
			options.append_array([ATTACK_TILES, ATTACK_TENTACLES])
			if _alive_minions() < max_minions:
				options.append(ATTACK_SUMMON)
	var usable: Array[StringName] = []
	for move: StringName in options:
		if cooldown_ready(move):
			usable.append(move)
	if usable.is_empty():
		return &""
	return usable[_rng.randi() % usable.size()]


func _move_cooldown(move: StringName) -> float:
	match move:
		ATTACK_LASER:
			return 9.0
		ATTACK_BLOCKS:
			return 4.0
		ATTACK_TENTACLES:
			return 6.0
		ATTACK_TILES:
			return 5.0
		ATTACK_SUMMON:
			return 14.0
	return 4.0


func _start_move(move: StringName) -> bool:
	match move:
		ATTACK_LASER:
			start_attack(ATTACK_LASER, laser_windup, laser_time, ATTACK_LASER, global_position, laser_length)
		ATTACK_BLOCKS:
			_block_points.clear()
			for hero: Node3D in _targets():
				for i: int in blocks_per_hero:
					var jitter: Vector3 = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * block_radius * float(i)
					_block_points.append(hero.global_position + jitter)
			if _block_points.is_empty():
				return false
			start_attack(ATTACK_BLOCKS, block_windup, 0.2, ATTACK_BLOCKS, _block_points[0], block_radius, false)
			for point: Vector3 in _block_points:
				telegraph(ATTACK_BLOCKS, point, block_radius, block_windup)
		ATTACK_TENTACLES:
			_tentacle_points.clear()
			for hero: Node3D in _targets():
				_tentacle_points.append(hero.global_position)
			if _tentacle_points.is_empty():
				return false
			start_attack(ATTACK_TENTACLES, tentacle_windup, 0.2, ATTACK_TENTACLES, _tentacle_points[0], tentacle_radius, false)
			for point: Vector3 in _tentacle_points:
				telegraph(ATTACK_TENTACLES, point, tentacle_radius, tentacle_windup)
		ATTACK_TILES:
			var tiles: Array[Node3D] = _pick_tiles()
			if tiles.is_empty():
				return false
			start_attack(ATTACK_TILES, tile_warn_time, 0.1, ATTACK_TILES, tiles[0].global_position, tile_radius(tiles[0]), false)
			for tile: Node3D in tiles:
				if tile.has_method(&"warn"):
					tile.call(&"warn", tile_warn_time)
				telegraph(ATTACK_TILES, tile.global_position, tile_radius(tile), tile_warn_time)
			_warned_tiles = tiles
		ATTACK_SUMMON:
			start_attack(ATTACK_SUMMON, summon_windup, 0.2, ATTACK_SUMMON, _arena_center, orbit_radius)
		_:
			return false
	return true


func _targets() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for hero: Node3D in _heroes:
		if _selectable(hero) and hero.global_position.distance_to(global_position) <= def.sight_range:
			found.append(hero)
	return found


func tile_radius(tile: Node3D) -> float:
	var value: Variant = tile.get(&"tile_radius")
	return float(value) if value != null else default_tile_radius


func _tile_standing(tile: Node3D) -> bool:
	if tile.has_method(&"is_dropped"):
		return not bool(tile.call(&"is_dropped"))
	return true


## Standing tiles nearest to each hero first, then random ones, keeping min_standing_tiles.
func _pick_tiles() -> Array[Node3D]:
	var standing: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group(&"arena_tile"):
		var tile: Node3D = node as Node3D
		if tile != null and _tile_standing(tile) and not _warned_tiles.has(tile):
			standing.append(tile)
	var budget: int = mini(tiles_per_wave, standing.size() - min_standing_tiles)
	var picked: Array[Node3D] = []
	for hero: Node3D in _targets():
		if picked.size() >= budget:
			break
		var best: Node3D = null
		var best_d: float = INF
		for tile: Node3D in standing:
			var d: float = tile.global_position.distance_to(hero.global_position)
			if d < best_d and not picked.has(tile):
				best_d = d
				best = tile
		if best != null:
			picked.append(best)
	while picked.size() < budget:
		var tile: Node3D = standing[_rng.randi() % standing.size()]
		if not picked.has(tile):
			picked.append(tile)
	return picked


func _attack_fire(id: StringName) -> void:
	match id:
		ATTACK_LASER:
			_laser_angle = 0.0
			_laser_hit_at.clear()
		ATTACK_BLOCKS:
			for point: Vector3 in _block_points:
				damage_heroes_in_radius(point, block_radius, def.damage * block_damage_scale, ATTACK_BLOCKS, 4.0, 0.0, 3.0)
		ATTACK_TENTACLES:
			for point: Vector3 in _tentacle_points:
				for hero: Node3D in _heroes:
					var off: Vector3 = hero.global_position - point
					off.y = 0.0
					if off.length() > tentacle_radius or not _damageable(hero):
						continue
					log_judgment(ATTACK_TENTACLES, tentacle_radius)
					hit_hero(hero, def.damage * tentacle_damage_scale, ATTACK_TENTACLES)
					root_hero(hero, tentacle_root_time)
		ATTACK_TILES:
			for tile: Node3D in _warned_tiles:
				if not is_instance_valid(tile):
					continue
				log_judgment(ATTACK_TILES, tile_radius(tile))
				if tile.has_method(&"drop"):
					tile.call(&"drop")
				_dropped.append({"tile": tile, "left": tile_restore_time})
			_warned_tiles.clear()
		ATTACK_SUMMON:
			for i: int in summon_count:
				var scene: PackedScene = summon_scenes[i % summon_scenes.size()] if summon_scenes.size() > 0 else null
				var minion: Node3D = spawn_minion(scene, _arena_center, orbit_radius + 4.0)
				if minion != null:
					_minions.append(minion)


func _attack_motion(id: StringName, delta: float) -> Vector3:
	if id == ATTACK_LASER:
		_laser_angle += deg_to_rad(laser_turn_speed) * delta
		telegraph_direction = _attack_dir.rotated(Vector3.UP, _laser_angle)
		_laser_step()
	return Vector3.ZERO


## Beam i points along attack_dir rotated by laser_angle + i * TAU / beams. Each hero is hit at
## most once per sweep pass of a beam (0.5 s re-hit guard).
func _laser_step() -> void:
	var now: float = _state_time
	for hero: Node3D in _heroes:
		if not _damageable(hero):
			continue
		var off: Vector3 = hero.global_position - global_position
		var above: float = hero.global_position.y - _arena_center.y
		off.y = 0.0
		var d: float = off.length()
		if d > laser_length or d < 0.5 or above > laser_jump_clearance:
			continue
		var last: float = _laser_hit_at.get(hero, -10.0)
		if now - last < 0.5:
			continue
		for i: int in laser_beams:
			var beam: Vector3 = _attack_dir.rotated(Vector3.UP, _laser_angle + TAU * float(i) / float(laser_beams))
			var along: float = off.dot(beam)
			if along <= 0.0:
				continue
			if (off - beam * along).length() <= laser_width + 0.4:
				_laser_hit_at[hero] = now
				log_judgment(ATTACK_LASER, laser_length)
				hit_hero(hero, def.damage * laser_damage_scale, ATTACK_LASER)
				break


func _step_tiles(delta: float) -> void:
	for i: int in range(_dropped.size() - 1, -1, -1):
		var entry: Dictionary = _dropped[i]
		var left: float = float(entry["left"]) - delta
		entry["left"] = left
		if left > 0.0:
			continue
		var tile: Node3D = entry["tile"] as Node3D
		if is_instance_valid(tile) and tile.has_method(&"restore"):
			tile.call(&"restore")
		_dropped.remove_at(i)


func _alive_minions() -> int:
	for i: int in range(_minions.size() - 1, -1, -1):
		if not is_instance_valid(_minions[i]) or not (_minions[i] as SquadEnemy).is_alive():
			_minions.remove_at(i)
	return _minions.size()


func _on_boss_death(_info: HitInfo) -> void:
	for entry: Dictionary in _dropped:
		var tile: Node3D = entry["tile"] as Node3D
		if is_instance_valid(tile) and tile.has_method(&"restore"):
			tile.call(&"restore")
	_dropped.clear()
