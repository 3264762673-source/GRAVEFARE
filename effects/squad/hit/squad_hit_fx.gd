class_name SquadHitFx
extends Node3D
## Squad-mode cartoon combat feedback (SQ-FX-A): impact starburst + data confetti + hit flash,
## damage numbers, cartoon data debris on death (small -> many small blocks, colossus -> few big
## blocks + coin fountain + screen shake request), hero hit sparks / shield cracks / screen edge,
## and ground telegraphs (danger ring, aim line, boss-phase warning bar, enemy wind-up highlight).
##
## Presentation only. It subscribes to the frozen CombatEvents bus (hit_landed, enemy_killed,
## enemy_state_changed) and the squad SquadEvents bus (telegraph, hero_damaged, hero_downed,
## hero_revived, hero_died, boss_phase) and never writes damage, health, cooldowns or hit results
## (design.md §11 表现层). Squad mode never uses realistic blood: debris is cartoon data
## (design.md §9 降级 4). Contract: docs/execution/SQ-FX-A.md.

## Requested camera shake for a colossus fall / boss phase (the camera owner consumes this).
signal shake_requested(amount: float, seconds: float)

@export_group("Scenes")
@export var star_scene: PackedScene
@export var chunk_scene: PackedScene
@export var number_scene: PackedScene
@export var ring_scene: PackedScene
@export var line_scene: PackedScene
## SQ-VFX2: weak-point outline ring / kill shock ring billboard and the boss full-screen ring.
@export var hit_ring_scene: PackedScene
@export var screen_shock_scene: PackedScene

@export_group("Budgets (high quality; halved at low quality)")
## Simultaneously active starburst / flash billboards.
@export_range(1, 64) var max_stars: int = 12
## Simultaneously simulated debris rigid bodies (design: 60).
@export_range(1, 200) var max_chunks: int = 60
## Simultaneously visible damage numbers (design: 24).
@export_range(1, 64) var max_numbers: int = 24
## Simultaneously visible ground rings + aim lines (design: 8).
@export_range(1, 32) var max_rings: int = 8

@export_group("Hit look")
## Starburst diameter per tier (index 0 = tier 1). Clamped to the last entry.
@export var tier_star_size: Array[float] = [0.55, 0.8, 1.0, 1.25, 1.45]
@export var star_core_color: Color = Color(1.0, 1.0, 1.0)
@export var star_normal_edge: Color = Color(0.12, 0.66, 1.0)
@export var star_weak_edge: Color = Color(1.0, 0.68, 0.06)
@export var star_kill_edge: Color = Color(1.0, 0.2, 0.85)
@export_range(1, 6) var star_frames: int = 2
@export_range(1, 6) var kill_star_frames: int = 3
@export_range(0.2, 3.0, 0.05) var weakpoint_scale: float = 1.2
## Data debris palette (cartoon, never red blood).
@export var data_colors: Array[Color] = [
	Color(0.27, 0.88, 1.0), Color(1.0, 0.35, 0.85), Color(1.0, 0.9, 0.3),
	Color(0.55, 1.0, 0.45), Color(0.66, 0.5, 1.0)]

@export_group("Hit confetti")
@export_range(0, 12) var confetti_light: int = 3
@export_range(0, 20) var confetti_heavy: int = 6
@export var confetti_size: float = 0.16
@export var confetti_speed: float = 5.5

@export_group("Death debris")
@export_range(0, 40) var death_blocks_small: int = 12
@export_range(0, 40) var death_blocks_medium: int = 8
@export_range(0, 40) var death_blocks_large: int = 5
@export_range(0, 40) var death_blocks_boss: int = 6
@export_range(0, 20) var death_glyphs_small: int = 3
@export_range(0, 20) var death_glyphs_medium: int = 4
@export_range(0, 20) var death_glyphs_large: int = 2
@export var block_size_small: float = 0.24
@export var block_size_medium: float = 0.4
@export var block_size_large: float = 0.7
@export var block_size_boss: float = 1.1
@export var debris_life: float = 2.0
@export var debris_fade: float = 0.6
@export var debris_speed: float = 6.0
@export var debris_spin: float = 9.0
@export_range(0, 40) var colossus_coin_count: int = 14
@export var colossus_shake: float = 0.8
@export var colossus_shake_seconds: float = 0.5

@export_group("SQ-VFX2 body feedback")
## Default flash (ms) for a heavy hit when GameTuning `feel.flash_ms` is unavailable.
@export var flash_ms_default: float = 80.0
## Flash length relative to `feel.flash_ms` (= heavy hit): light 50, kill 100, boss 120 of 80.
@export var flash_light_share: float = 0.625
@export var flash_kill_share: float = 1.25
@export var flash_boss_share: float = 1.5
@export var flash_color: Color = Color(1.0, 1.0, 1.0)

@export_group("SQ-VFX2 hit streaks")
## Directional streaks along HitInfo.direction: count and length (m) for light / heavy / kill.
@export var streaks_light: int = 2
@export var streaks_heavy: int = 3
@export var streaks_kill: int = 4
@export var streak_length_light: float = 0.55
@export var streak_length_heavy: float = 1.0
@export var streak_life: float = 0.12
@export var weak_ring_size: float = 1.3

@export_group("SQ-VFX2 death")
## Ground shock ring: radius (m) per size class and its life (s).
@export var shock_radius_small: float = 1.3
@export var shock_radius_medium: float = 2.0
@export var shock_radius_large: float = 3.6
@export var shock_radius_boss: float = 6.0
@export var shock_life: float = 0.25
@export var large_shake: float = 0.5
@export var large_shake_seconds: float = 0.4
@export var boss_screen_ring_color: Color = Color(1.0, 0.82, 0.3)

@export_group("Telegraphs")
## Kinds drawn as a directional aim line instead of a ground circle.
@export var line_kinds: Array[StringName] = [
	&"keyboard_laser", &"algorithm_ring_laser", &"trending_sweep", &"colossus_charge"]
## Kinds drawn as a ground ring outline instead of a filled circle.
@export var ring_kinds: Array[StringName] = [&"trending_rings"]
@export var telegraph_color: Color = Color(1.0, 0.16, 0.22)
@export var line_length: float = 15.0
@export var line_width: float = 0.6
## Radius used when a boss_phase telegraph carries radius 0.
@export var boss_phase_radius: float = 6.0

@export_group("Enemy / hero state")
## Enemy states that light the body overlay (also lit on any telegraph).
@export var highlight_states: Array[StringName] = [&"windup", &"phase_shift"]
@export var highlight_material: Material
@export var downed_material: Material

@onready var _star_root: Node3D = $Stars
@onready var _chunk_root: Node3D = $Chunks
@onready var _number_root: Node3D = $Numbers
@onready var _ring_root: Node3D = $Rings
@onready var _line_root: Node3D = $Lines
@onready var _bar: SquadBossPhaseBar = $BossBar
@onready var _edge: SquadHeroEdge = $HeroEdge

var quality_level: StringName = &"high"
var budget_scale: float = 1.0

var _stars: Array[SquadHitStar] = []
var _chunks: Array[SquadDataChunk] = []
var _numbers: Array[SquadDamageNumber] = []
var _rings: Array[SquadTelegraphRing] = []
var _lines: Array[SquadTelegraphLine] = []
var _overlays: Dictionary = {} ## instance id -> Array of [MeshInstance3D, Material]
var _highlight_until: Dictionary = {} ## instance id -> absolute expire time
var _serial: int = 0
var _number_frame: int = -1
var _number_index: int = 0
var _rng := RandomNumberGenerator.new()
var _streaks: Array[Node3D] = []
var _screen_shock: SquadScreenShock = null
## Last applied values (checks): flash seconds of the last hit, streak dirs, death stages.
var last_flash_seconds: float = 0.0
var last_hit_color: Color = Color.WHITE
var last_streak_dirs: Array[Vector3] = []
var last_death: Dictionary = {}
var ground_rings_spawned: int = 0
var weak_rings_spawned: int = 0


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"squad_hit_fx")
	if screen_shock_scene != null:
		_screen_shock = screen_shock_scene.instantiate() as SquadScreenShock
		add_child(_screen_shock)
	_connect_buses()
	_detect_quality()


func _process(_delta: float) -> void:
	_expire_highlights()


# ------------------------------------------------------------------ public API

## Impact feedback for one resolved hit (what hit_landed does). Kills show a bigger star; the body
## debris is played by spawn_death through enemy_killed.
func spawn_hit(info: HitInfo) -> void:
	if info == null:
		return
	var weak: bool = info.is_weakpoint
	var color: Color = SquadHitPalette.color_for(info.weapon_id, star_normal_edge)
	last_hit_color = color
	_play_star(info.position, info.tier, weak, info.killed, color)
	_play_flash(info.position, info.killed)
	_play_streaks(info, color)
	if weak:
		_play_weak_ring(info.position)
	_flash_body(info)
	_boss_bar_hit(info)
	if not info.killed:
		var count: int = confetti_heavy if info.tier >= HitInfo.TIER_HEAVY else confetti_light
		if weak:
			count += 2
		_scatter(info.position, info.direction, count, 0, confetti_size, confetti_speed, 1.1)
	_spawn_number(info)


## Cartoon data-debris burst for one killed enemy (what enemy_killed does). Small enemies shatter
## into many small blocks plus a few glyph shards; medium / large break into fewer, larger glyph
## shards; the colossus falls with a coin fountain and a screen-shake request (coins are spawned
## by SQ-RUN; this is only the visual). No realistic blood anywhere.
func spawn_death(enemy: Node3D, info: HitInfo) -> void:
	var size_class: StringName = _size_class_of(enemy, info)
	var at: Vector3 = _death_point(enemy, info)
	var away: Vector3 = Vector3.UP
	var color: Color = SquadHitPalette.color_for(info.weapon_id if info != null else &"", star_kill_edge)
	var ground: Vector3 = enemy.global_position if enemy != null and is_instance_valid(enemy) else at - Vector3.UP * 0.8
	var height: float = _enemy_height(enemy, size_class)
	last_death = {"size_class": size_class, "stages": 1, "coins": false, "shake": false, "screen_ring": false}
	_play_star(at, 5 if size_class == &"boss" else 4, false, true, color)
	_play_flash(at, true)
	match size_class:
		&"medium":
			# Two-stage break-up: blocks now, a second burst of bigger shards a beat later.
			_scatter(at, away, death_blocks_medium, death_glyphs_medium, block_size_medium, debris_speed, debris_life)
			_later(0.12, _scatter.bind(ground + Vector3.UP * height * 0.4, away, _scaled(4), 1,
				block_size_medium * 1.4, debris_speed * 0.8, debris_life))
			_ground_ring(ground, shock_radius_medium, color)
			last_death["stages"] = 2
		&"large":
			# Colossus: upper body shatters first, the legs a beat later, coins + shake.
			_scatter(ground + Vector3.UP * height * 0.78, away, death_blocks_large, death_glyphs_large,
				block_size_large, debris_speed * 0.9, debris_life)
			_later(0.22, _death_stage.bind(ground + Vector3.UP * height * 0.3, _scaled(3), block_size_large, color,
				ground, 0.0))
			_ground_ring(ground, shock_radius_large, color)
			_coin_fountain(at)
			shake_requested.emit(large_shake, large_shake_seconds)
			_call_camera_shake(large_shake, large_shake_seconds)
			last_death["stages"] = 2
			last_death["coins"] = true
			last_death["shake"] = true
		&"boss":
			# 1.2 s segmented collapse: head / torso / base, then the full-screen ring.
			_scatter(ground + Vector3.UP * height * 0.85, away, death_blocks_boss, 0, block_size_boss,
				debris_speed * 0.8, debris_life)
			_later(0.45, _death_stage.bind(ground + Vector3.UP * height * 0.55, _scaled(3), block_size_boss, color,
				ground, 0.0))
			_later(0.9, _death_stage.bind(ground + Vector3.UP * height * 0.2, _scaled(3), block_size_boss, color,
				ground, shock_radius_boss))
			_ground_ring(ground, shock_radius_boss, color)
			_coin_fountain(at)
			shake_requested.emit(colossus_shake, colossus_shake_seconds)
			_call_camera_shake(colossus_shake, colossus_shake_seconds)
			_play_screen_ring(at)
			last_death["stages"] = 3
			last_death["coins"] = true
			last_death["shake"] = true
			last_death["screen_ring"] = true
		_:
			_scatter(at, away, death_blocks_small, death_glyphs_small, block_size_small, debris_speed, debris_life)
			_ground_ring(ground, shock_radius_small, color)


## Ground telegraph for one enemy attack (what SquadEvents.telegraph does). radius / duration come
## from gameplay: the ring rim sits at that exact radius and lands when the attack fires.
func spawn_telegraph(enemy: Node3D, kind: StringName, position: Vector3, radius: float,
		duration: float) -> void:
	if kind == &"boss_phase":
		_spawn_ring(position, maxf(radius, boss_phase_radius), duration, Color(1.0, 0.75, 0.2))
		_show_boss_bar(0)
		_highlight_enemy(enemy, duration + 0.4)
		return
	if line_kinds.has(kind):
		var dir: Vector3 = _telegraph_dir(enemy, position)
		if _line_root != null:
			_spawn_line(enemy, position, dir, radius, duration)
	elif ring_kinds.has(kind):
		_spawn_ring(position, radius, duration, telegraph_color)
	else:
		_spawn_ring(position, radius, duration, telegraph_color)
	_highlight_enemy(enemy, duration + 0.4)


## Sets the effect budget tier (&"high" / &"medium" / &"low"); low halves every budget.
func set_quality(level: StringName) -> void:
	match level:
		&"low":
			quality_level = &"low"
			budget_scale = 0.5
		&"medium":
			quality_level = &"medium"
			budget_scale = 0.75
		_:
			quality_level = &"high"
			budget_scale = 1.0
	_trim_all()


## Drops every live effect and overlay (map change / restart).
func clear() -> void:
	for star: SquadHitStar in _stars:
		if is_instance_valid(star):
			star.kill()
	for streak: Node3D in _streaks:
		if is_instance_valid(streak):
			streak.queue_free()
	_streaks.clear()
	if _screen_shock != null:
		_screen_shock.reset()
	for chunk: SquadDataChunk in _chunks:
		if is_instance_valid(chunk):
			chunk.kill()
	for number: SquadDamageNumber in _numbers:
		if is_instance_valid(number):
			number.kill()
	for ring: SquadTelegraphRing in _rings:
		if is_instance_valid(ring):
			ring.kill()
	for line: SquadTelegraphLine in _lines:
		if is_instance_valid(line):
			line.kill()
	_stars.clear()
	_chunks.clear()
	_numbers.clear()
	_rings.clear()
	_lines.clear()
	for id: int in _overlays.keys():
		_restore_overlay(id)
	_overlays.clear()
	_highlight_until.clear()
	if _edge != null:
		_edge.reset()
	if _bar != null:
		_bar.reset()


## Counts and limits for checks / debug overlays.
func stats() -> Dictionary:
	_prune_all()
	return {
		"quality": quality_level,
		"budget_scale": budget_scale,
		"stars_active": _stars.size(),
		"star_limit": _limit(max_stars),
		"chunks_active": _chunks.size(),
		"chunk_limit": _limit(max_chunks),
		"numbers_active": _numbers.size(),
		"number_limit": _limit(max_numbers),
		"rings_active": _rings.size() + _lines.size(),
		"ring_limit": _limit(max_rings),
	}


# ------------------------------------------------------------------ buses

func _connect_buses() -> void:
	var combat: Node = _bus(&"CombatEvents")
	if combat != null:
		if combat.has_signal(&"hit_landed"):
			combat.connect(&"hit_landed", _on_hit_landed)
		if combat.has_signal(&"enemy_killed"):
			combat.connect(&"enemy_killed", _on_enemy_killed)
		if combat.has_signal(&"enemy_state_changed"):
			combat.connect(&"enemy_state_changed", _on_enemy_state_changed)
	var squad: Node = _bus(&"SquadEvents")
	if squad != null:
		for sig: StringName in [&"telegraph", &"hero_damaged", &"hero_downed", &"hero_revived",
				&"hero_died", &"boss_phase", &"boss_spawned", &"boss_defeated"]:
			if squad.has_signal(sig):
				squad.connect(sig, Callable(self, "_on_%s" % String(sig)))


func _bus(name: StringName) -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null(NodePath("/root/%s" % String(name)))


func _detect_quality() -> void:
	var director: Node = get_tree().get_first_node_in_group(&"effects_director")
	if director == null:
		return
	var level: Variant = director.get(&"quality_level")
	if level is StringName:
		set_quality(level as StringName)
	if director.has_signal(&"quality_changed"):
		director.connect(&"quality_changed", _on_director_quality)


func _on_director_quality(level: StringName, _scale: float) -> void:
	set_quality(level)


# ------------------------------------------------------------------ event handlers

func _on_hit_landed(info: HitInfo) -> void:
	spawn_hit(info)


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	spawn_death(enemy, info)


func _on_telegraph(enemy: Node3D, kind: StringName, position: Vector3, radius: float,
		duration: float) -> void:
	spawn_telegraph(enemy, kind, position, radius, duration)


func _on_hero_damaged(hero: Node3D, amount: float, from_position: Vector3) -> void:
	var has_shield: bool = false
	if hero != null and is_instance_valid(hero):
		var shield: Variant = hero.get(&"shield")
		has_shield = shield is float and float(shield) > 0.0
	if _edge != null:
		_edge.flash(amount, has_shield)
	var at: Vector3 = from_position if from_position != Vector3.ZERO else (
		hero.global_position + Vector3.UP if hero != null and is_instance_valid(hero) else Vector3.ZERO)
	_play_star(at, HitInfo.TIER_LIGHT, false, false)
	_scatter(at, (at - (hero.global_position if hero != null and is_instance_valid(hero) else at)),
		3, 2, 0.09, 4.0, 0.7)


func _on_hero_downed(hero: Node3D) -> void:
	_set_body_overlay(hero, downed_material, true)


func _on_hero_revived(hero: Node3D, _by: Node3D) -> void:
	_restore_overlay(hero.get_instance_id() if hero != null and is_instance_valid(hero) else 0)


func _on_hero_died(hero: Node3D) -> void:
	_restore_overlay(hero.get_instance_id() if hero != null and is_instance_valid(hero) else 0)


func _on_boss_phase(_boss: Node3D, phase: int) -> void:
	_show_boss_bar(phase)


func _on_boss_spawned(boss: Node3D) -> void:
	if _bar != null and _bar.health != null and boss != null:
		_bar.health.track(boss)


func _on_boss_defeated(_boss: Node3D) -> void:
	if _bar != null and _bar.health != null:
		_bar.health.on_boss_hit(_bar.health.boss)
		_later(1.2, _bar.health.stop)


func _on_enemy_state_changed(enemy: Node3D, state: StringName) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	# Toon bodies glow through windup_glow (progress-driven); others keep the overlay highlight.
	if highlight_states.has(state) and _track_windup(enemy, state):
		return
	if highlight_material == null:
		return
	if highlight_states.has(state):
		_set_body_overlay(enemy, highlight_material, false)
	else:
		var id: int = enemy.get_instance_id()
		if _overlays.has(id) and not _highlight_until.has(id):
			_restore_overlay(id)


# ------------------------------------------------------------------ spawns

func _play_star(pos: Vector3, tier: int, weak: bool, killed: bool, class_color: Color = Color(0, 0, 0, 0)) -> void:
	if star_scene == null or _star_root == null:
		return
	var size: float = _star_size(tier) * (weakpoint_scale if weak else 1.0)
	if killed:
		size *= 1.25
	var edge: Color = class_color if class_color.a > 0.0 else _edge_color(tier, weak)
	var look: Dictionary = {
		"points": 6.0, "inner": 0.34, "energy": 1.2, "core_share": 0.2, "pixels": 22.0,
		"color_core": star_core_color, "color_edge": edge,
		"color_mid": star_core_color.lerp(edge, 0.45), "hard_bands": 1.0,
	}
	_spawn_star(pos, size, kill_star_frames if killed else star_frames, -0.12, look)


func _play_flash(pos: Vector3, killed: bool) -> void:
	if star_scene == null or _star_root == null:
		return
	var size: float = (1.1 if killed else 0.7)
	var look: Dictionary = {
		"points": 14.0, "inner": 0.62, "energy": 1.45, "core_share": 0.78, "pixels": 16.0,
		"color_core": Color(1.0, 1.0, 1.0), "color_mid": Color(0.95, 0.98, 1.0),
		"color_edge": Color(0.7, 0.9, 1.0),
	}
	_spawn_star(pos, size, star_frames, 0.35, look)


func _spawn_star(pos: Vector3, size: float, frames: int, grow: float, look: Dictionary) -> void:
	_spawn_star_from(star_scene, pos, size, frames, grow, look)


func _spawn_star_from(scene: PackedScene, pos: Vector3, size: float, frames: int, grow: float,
		look: Dictionary) -> void:
	if scene == null or _star_root == null:
		return
	_serial += 1
	var star: SquadHitStar = scene.instantiate() as SquadHitStar
	if star == null:
		return
	_star_root.add_child(star)
	star.play(pos, size, frames, grow, look, _serial)
	star.tree_exited.connect(_on_star_gone.bind(star))
	_stars.append(star)
	_trim_stars()


func _scatter(pos: Vector3, dir: Vector3, blocks: int, glyphs: int, size: float, speed: float,
		life: float) -> void:
	if chunk_scene == null or _chunk_root == null:
		return
	var total: int = blocks + glyphs
	for i: int in total:
		if _chunks.size() >= _limit(max_chunks):
			break
		var is_glyph: bool = i >= blocks
		var color: Color = data_colors[_rng.randi() % data_colors.size()]
		var s: float = size * (1.15 if is_glyph else 1.0) * _rng.randf_range(0.75, 1.25)
		_serial += 1
		_spawn_chunk(SquadDataChunk.Kind.GLYPH if is_glyph else SquadDataChunk.Kind.BLOCK,
			color, s, pos, dir, speed, debris_spin, life, debris_fade, _serial)
	_trim_chunks()


func _coin_fountain(pos: Vector3) -> void:
	for i: int in colossus_coin_count:
		if _chunks.size() >= _limit(max_chunks):
			break
		var color: Color = data_colors[_serial % data_colors.size()].lerp(Color(1.0, 0.9, 0.35), 0.5)
		_serial += 1
		_spawn_chunk(SquadDataChunk.Kind.COIN, color, 0.36, pos + Vector3.UP * 0.6,
			Vector3.UP, 9.0, 16.0, debris_life * 1.2, debris_fade, _serial)
	_trim_chunks()


func _spawn_chunk(kind: int, color: Color, size: float, pos: Vector3, dir: Vector3, speed: float,
		spin: float, life: float, fade: float, seed: int) -> void:
	var chunk: SquadDataChunk = chunk_scene.instantiate() as SquadDataChunk
	if chunk == null:
		return
	_chunk_root.add_child(chunk)
	var spread := Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.25, 0.7),
		_rng.randf_range(-0.6, 0.6)) * size
	chunk.launch(kind, color, size, pos + spread, dir, speed, spin, life, fade, seed)
	chunk.tree_exited.connect(_on_chunk_gone.bind(chunk))
	_chunks.append(chunk)


func _spawn_number(info: HitInfo) -> void:
	if number_scene == null or _number_root == null or info.damage <= 0.0:
		return
	var value: int = int(round(info.damage))
	# D-35 §2.3: light = small white, heavy / weak point = large white, crit (meta set by
	# squad_combat) = yellow bounce, kill = yellow with an upward pop.
	var crit: bool = info.has_meta(&"crit") and bool(info.get_meta(&"crit"))
	var style: int = SquadDamageNumber.Style.LIGHT
	if info.killed:
		style = SquadDamageNumber.Style.KILL
	elif crit:
		style = SquadDamageNumber.Style.CRIT
	elif info.is_weakpoint or info.tier >= HitInfo.TIER_HEAVY:
		style = SquadDamageNumber.Style.HEAVY
	var frame: int = Engine.get_frames_drawn()
	if frame == _number_frame:
		_number_index += 1
	else:
		_number_frame = frame
		_number_index = 0
	var offset: Vector3 = _camera_right() * (0.30 * float(_number_index)) + Vector3.UP * (0.08 * float(_number_index))
	var number: SquadDamageNumber = number_scene.instantiate() as SquadDamageNumber
	if number == null:
		return
	_number_root.add_child(number)
	number.play(str(value), info.damage, info.position, offset, crit, 1.35, 0.85, style)
	number.tree_exited.connect(_on_number_gone.bind(number))
	_numbers.append(number)
	_trim_numbers()


func _spawn_ring(pos: Vector3, radius: float, duration: float, color: Color) -> void:
	if ring_scene == null or _ring_root == null:
		return
	_serial += 1
	var ring: SquadTelegraphRing = ring_scene.instantiate() as SquadTelegraphRing
	if ring == null:
		return
	_ring_root.add_child(ring)
	ring.show_ring(pos, radius, duration, color, _serial)
	ring.tree_exited.connect(_on_ring_gone.bind(ring))
	_rings.append(ring)
	_trim_rings()


func _spawn_line(enemy: Node3D, pos: Vector3, dir: Vector3, radius: float, duration: float) -> void:
	_serial += 1
	var line: SquadTelegraphLine = line_scene.instantiate() as SquadTelegraphLine
	if line == null:
		return
	_line_root.add_child(line)
	var origin: Vector3 = enemy.global_position if enemy != null and is_instance_valid(enemy) else pos
	line.show_line(origin, dir, line_length, maxf(radius, line_width), duration, telegraph_color)
	line.tree_exited.connect(_on_line_gone.bind(line))
	_lines.append(line)
	_trim_rings()


func _show_boss_bar(phase: int) -> void:
	if _bar != null:
		_bar.show_phase(phase)


# ------------------------------------------------------------------ overlays

func _highlight_enemy(enemy: Node3D, seconds: float) -> void:
	if highlight_material == null or enemy == null or not is_instance_valid(enemy):
		return
	# Toon bodies glow through windup_glow instead (an overlay on top would over-expose).
	if not SquadToonFx.toon_meshes(enemy).is_empty():
		return
	_set_body_overlay(enemy, highlight_material, false)
	_highlight_until[enemy.get_instance_id()] = _now() + seconds


# ------------------------------------------------------------------ SQ-VFX2 body / streaks / death

## Flash length (s) for a hit, from GameTuning `feel.flash_ms` (= heavy hit) and the §2.3 ratios.
func flash_seconds_for(info: HitInfo) -> float:
	var base_ms: float = flash_ms_default
	var tuning: Node = get_node_or_null(^"/root/GameTuning") if is_inside_tree() else null
	if tuning != null and tuning.has_method(&"number_value"):
		var v: float = float(tuning.call(&"number_value", &"feel.flash_ms"))
		var token: int = int(tuning.call(&"value_token", &"feel.flash_ms"))
		if token > 0:
			base_ms = v
			tuning.call(&"mark_applied", &"feel.flash_ms", token)
	var share: float = flash_light_share
	if _size_class_of(info.target, null) == &"boss":
		share = flash_boss_share
	elif info.killed:
		share = flash_kill_share
	elif info.is_weakpoint or info.tier >= HitInfo.TIER_HEAVY:
		share = 1.0
	return maxf(0.0, base_ms * share / 1000.0)


func _flash_body(info: HitInfo) -> void:
	var target: Node3D = info.target
	if target == null or not is_instance_valid(target) or not (target.get(&"model_root") is Node3D):
		return
	last_flash_seconds = flash_seconds_for(info)
	var body: SquadBodyFx = SquadBodyFx.of(target)
	if body != null:
		body.flash(last_flash_seconds, flash_color)


func _track_windup(enemy: Node3D, state: StringName) -> bool:
	if enemy.get(&"model_root") == null:
		return false
	if SquadToonFx.toon_meshes(enemy).is_empty():
		return false
	var body: SquadBodyFx = SquadBodyFx.of(enemy)
	if body == null:
		return false
	var color: Color = SquadHitPalette.BOSS_PHASE if state == &"phase_shift" else SquadHitPalette.WINDUP
	return body.track_windup(enemy, color)


func _boss_bar_hit(info: HitInfo) -> void:
	if _bar == null or _bar.health == null or info.target == null or not is_instance_valid(info.target):
		return
	if _size_class_of(info.target, null) == &"boss":
		_bar.health.on_boss_hit(info.target)


## 2–4 directional streaks along info.direction (heavier hits: more and longer).
func _play_streaks(info: HitInfo, color: Color) -> void:
	last_streak_dirs.clear()
	var dir: Vector3 = info.direction
	if dir.length() < 0.001:
		return
	dir = dir.normalized()
	var heavy: bool = info.tier >= HitInfo.TIER_HEAVY or info.is_weakpoint
	var count: int = streaks_kill if info.killed else (streaks_heavy if heavy else streaks_light)
	count = maxi(1, int(round(float(count) * budget_scale)))
	var length: float = streak_length_heavy if heavy or info.killed else streak_length_light
	var side: Vector3 = dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up: Vector3 = side.cross(dir).normalized()
	var root: Node3D = get_node_or_null(^"Streaks") as Node3D
	if root == null:
		root = self
	for i: int in count:
		_prune(_streaks)
		if _streaks.size() >= _limit(max_stars * 2):
			var old: Node3D = _streaks.pop_front()
			if is_instance_valid(old):
				old.queue_free()
		var a: float = TAU * float(i) / float(count) + _rng.randf_range(-0.4, 0.4)
		var spread: Vector3 = (side * cos(a) + up * sin(a)) * 0.12
		var d: Vector3 = (dir + spread * 0.6).normalized()
		var from: Vector3 = info.position + spread + d * 0.15
		var l: float = length * _rng.randf_range(0.7, 1.15)
		var beam: Node3D = SquadFxLib.beam(root, {
			"from": from, "to": from + d * l, "radius": 0.035 if not heavy else 0.05,
			"life": streak_life, "color": color, "color_tip": Color.WHITE, "head_pos": 0.85,
			"fade_pow": 1.0, "energy": 2.0, "soft_radius": 0.3,
		})
		_streaks.append(beam)
		last_streak_dirs.append(d)


func _play_weak_ring(pos: Vector3) -> void:
	if hit_ring_scene == null:
		return
	weak_rings_spawned += 1
	_spawn_star_from(hit_ring_scene, pos, weak_ring_size, 4, 0.35, {
		"color_core": Color.WHITE, "color_edge": SquadHitPalette.WEAK, "energy": 1.5,
		"inner": 0.7, "outer": 0.92,
	})


## Flat ground shock ring: expands and fades over shock_life.
func _ground_ring(pos: Vector3, radius: float, color: Color) -> void:
	var root: Node3D = get_node_or_null(^"Shock") as Node3D
	if root == null:
		root = self
	ground_rings_spawned += 1
	SquadFxLib.disc(root, {
		"pos": pos, "radius": radius * 0.45, "life": shock_life, "grow": 1.25, "hold": 0.15,
		"fade_in": 0.01, "color": color, "color2": Color.WHITE, "style": 0, "inner": 0.72,
		"outer": 1.0, "soft": 0.02, "energy": 2.2, "pixels": 40.0,
	})


func _death_stage(pos: Vector3, blocks: int, size: float, color: Color, ground: Vector3,
		ring_radius: float) -> void:
	_play_star(pos, 4, false, true, color)
	_scatter(pos, Vector3.UP, blocks, 1, size, debris_speed * 0.85, debris_life)
	if ring_radius > 0.0:
		_ground_ring(ground, ring_radius, color)
	last_death["stages_played"] = int(last_death.get("stages_played", 1)) + 1


func _play_screen_ring(world_pos: Vector3) -> void:
	if _screen_shock == null:
		return
	var uv: Vector2 = Vector2(0.5, 0.5)
	var camera: Camera3D = _camera()
	if camera != null and not camera.is_position_behind(world_pos):
		var px: Vector2 = camera.unproject_position(world_pos)
		var vp: Vector2 = camera.get_viewport().get_visible_rect().size
		uv = Vector2(clampf(px.x / maxf(vp.x, 1.0), 0.0, 1.0), clampf(px.y / maxf(vp.y, 1.0), 0.0, 1.0))
	_screen_shock.play(uv, boss_screen_ring_color)


func _enemy_height(enemy: Node3D, size_class: StringName) -> float:
	if enemy != null and is_instance_valid(enemy):
		var d: Variant = enemy.get(&"def")
		if d is Resource and (d as Resource).get(&"height") != null:
			return float((d as Resource).get(&"height"))
	match size_class:
		&"medium":
			return 1.8
		&"large":
			return 3.2
		&"boss":
			return 6.0
	return 1.0


func _scaled(count: int) -> int:
	return maxi(1, int(round(float(count) * budget_scale)))


## Run `fn` after `seconds` of real time (hit freeze / time scale do not delay it).
func _later(seconds: float, fn: Callable) -> void:
	if not is_inside_tree():
		return
	get_tree().create_timer(seconds, true, false, true).timeout.connect(fn)


func _expire_highlights() -> void:
	var now: float = _now()
	var done: Array[int] = []
	for id: int in _highlight_until.keys():
		if now >= float(_highlight_until[id]):
			done.append(id)
	for id: int in done:
		_highlight_until.erase(id)
		_restore_overlay(id)
	# Drop overlays whose owner (enemy / hero) was freed while lit.
	for id: int in _overlays.keys():
		var alive: bool = false
		for entry: Array in _overlays[id]:
			if is_instance_valid(entry[0]):
				alive = true
				break
		if not alive:
			_overlays.erase(id)
			_highlight_until.erase(id)


func _set_body_overlay(node: Node3D, material: Material, mark: bool) -> void:
	if node == null or not is_instance_valid(node) or material == null:
		return
	var id: int = node.get_instance_id()
	if not _overlays.has(id):
		var saved: Array = []
		for mesh: Node in node.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = mesh as MeshInstance3D
			saved.append([mi, mi.material_overlay])
			mi.material_overlay = material
		_overlays[id] = saved
	if not mark:
		_highlight_until.erase(id)


func _restore_overlay(id: int) -> void:
	if not _overlays.has(id):
		return
	for entry: Array in _overlays[id]:
		var mi: MeshInstance3D = entry[0]
		if is_instance_valid(mi):
			mi.material_overlay = entry[1]
	_overlays.erase(id)


# ------------------------------------------------------------------ helpers

func _star_size(tier: int) -> float:
	if tier_star_size.is_empty():
		return 0.8
	var index: int = clampi(tier - 1, 0, tier_star_size.size() - 1)
	return tier_star_size[index]


func _edge_color(tier: int, weak: bool) -> Color:
	if weak:
		return star_weak_edge
	if tier >= HitInfo.TIER_EXECUTION:
		return star_kill_edge
	return star_normal_edge


func _size_class_of(enemy: Node3D, info: HitInfo) -> StringName:
	if enemy != null and is_instance_valid(enemy):
		var sc: Variant = enemy.get(&"size_class")
		if sc is StringName and String(sc) != "":
			return sc as StringName
	if info != null and info.killed and info.overkill:
		return &"large"
	return &"small"


func _death_point(enemy: Node3D, info: HitInfo) -> Vector3:
	if info != null and info.killed and info.position != Vector3.ZERO:
		return info.position
	if enemy != null and is_instance_valid(enemy):
		return enemy.global_position + Vector3.UP * 0.8
	return Vector3.UP


func _telegraph_dir(enemy: Node3D, pos: Vector3) -> Vector3:
	if enemy != null and is_instance_valid(enemy):
		var d: Variant = enemy.get(&"telegraph_direction")
		if d is Vector3 and (d as Vector3).length() > 0.001:
			return d as Vector3
		var to: Vector3 = pos - enemy.global_position
		if to.length() > 0.001:
			return to
	return Vector3.FORWARD


func _call_camera_shake(amount: float, seconds: float) -> void:
	var camera: Camera3D = _camera()
	if camera == null:
		return
	for method: StringName in [&"add_shake", &"shake", &"request_shake"]:
		if camera.has_method(method):
			camera.call(method, amount, seconds)
			return
	var holder: Node = camera.get_parent()
	while holder != null:
		for method: StringName in [&"add_shake", &"shake", &"request_shake"]:
			if holder.has_method(method):
				holder.call(method, amount, seconds)
				return
		holder = holder.get_parent()


func _camera() -> Camera3D:
	if not is_inside_tree():
		return null
	var viewport: Viewport = get_viewport()
	return viewport.get_camera_3d() if viewport != null else null


func _camera_right() -> Vector3:
	var camera: Camera3D = _camera()
	if camera == null:
		return Vector3.RIGHT
	return camera.global_transform.basis.x.normalized()


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _limit(base: int) -> int:
	return clampi(int(round(float(base) * budget_scale)), 1, base)


func _trim_stars() -> void:
	_prune(_stars)
	while _stars.size() > _limit(max_stars):
		var star: SquadHitStar = _stars.pop_front()
		if is_instance_valid(star):
			star.kill()


func _trim_chunks() -> void:
	_prune(_chunks)
	while _chunks.size() > _limit(max_chunks):
		var chunk: SquadDataChunk = _chunks.pop_front()
		if is_instance_valid(chunk):
			chunk.kill()


func _trim_numbers() -> void:
	_prune(_numbers)
	while _numbers.size() > _limit(max_numbers):
		var number: SquadDamageNumber = _numbers.pop_front()
		if is_instance_valid(number):
			number.kill()


func _trim_rings() -> void:
	_prune(_rings)
	_prune(_lines)
	while _rings.size() + _lines.size() > _limit(max_rings):
		if _rings.size() >= _lines.size() and not _rings.is_empty():
			var ring: SquadTelegraphRing = _rings.pop_front()
			if is_instance_valid(ring):
				ring.kill()
		elif not _lines.is_empty():
			var line: SquadTelegraphLine = _lines.pop_front()
			if is_instance_valid(line):
				line.kill()
		else:
			break


func _trim_all() -> void:
	_trim_stars()
	_trim_chunks()
	_trim_numbers()
	_trim_rings()


func _prune(list: Array) -> void:
	for i: int in range(list.size() - 1, -1, -1):
		if not is_instance_valid(list[i]):
			list.remove_at(i)


func _prune_all() -> void:
	_prune(_stars)
	_prune(_chunks)
	_prune(_numbers)
	_prune(_rings)
	_prune(_lines)


func _on_star_gone(star: SquadHitStar) -> void:
	_stars.erase(star)


func _on_chunk_gone(chunk: SquadDataChunk) -> void:
	_chunks.erase(chunk)


func _on_number_gone(number: SquadDamageNumber) -> void:
	_numbers.erase(number)


func _on_ring_gone(ring: SquadTelegraphRing) -> void:
	_rings.erase(ring)


func _on_line_gone(line: SquadTelegraphLine) -> void:
	_lines.erase(line)
