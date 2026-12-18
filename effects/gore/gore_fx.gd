class_name GoreFX
extends Node3D
## FX-01 gore module: tiered blood, gibs, blood decals and pools, melee blood arc and
## the close-kill screen splash. Driven only by CombatEvents through EffectsDirector
## (hit_landed, enemy_killed, execution_started/finished, explosion). It never writes
## gameplay state: damage, health, healing and hit results come from gameplay code.
##
## Place GoreFX.tscn under EffectsDirector (EffectsDirector.tscn already contains it)
## or anywhere in the game tree. Public helpers (spawn_tier, blood_splat, ...) are for
## demos, checks and other effect modules.

## Emitted for every tiered effect this module played (checks, debug overlays).
signal gore_played(tier: int, position: Vector3)

const ATLAS_ROUND: Array[int] = [0, 1, 2, 3]
const CELL_SPRAY_A := 4
const CELL_SPRAY_B := 5
const CELL_DRIP := 6
## D54-VFX close-range contact (directional spray + droplets + mist on PNG atlases).
const CONTACT_SCENE := preload("res://effects/d54/BloodContact.tscn")

@export_group("Budgets (high quality; scaled by EffectsDirector.budget_scale)")
## Simultaneously active blood emitters (design: 24).
@export_range(1, 64) var max_emitters: int = 24
## Simultaneously simulated gib rigid bodies (design: 60); extras recycle the oldest.
@export_range(1, 200) var max_simulated_gibs: int = 60
## Gibs kept in total, including frozen residue on the floor.
@export_range(1, 400) var max_gib_pool: int = 96
## Blood decals and pools kept on surfaces (design: 160); extras recycle the oldest.
@export_range(1, 400) var max_decals: int = 160
## Melee blood arcs playing at once.
@export_range(1, 8) var max_arcs: int = 3

@export_group("Presets")
@export var mist_t1: GoreSprayPreset
@export var drops_t1: GoreSprayPreset
@export var mist_t2: GoreSprayPreset
@export var exit_spray_t2: GoreSprayPreset
@export var wound_spurt_t2: GoreSprayPreset
@export var kill_spray_t3: GoreSprayPreset
@export var kill_mist_t3: GoreSprayPreset
@export var burst_mist_t4: GoreSprayPreset
@export var burst_chunks_t4: GoreSprayPreset
@export var limb_spurt_t4: GoreSprayPreset
@export var glitch_bits_t4: GoreSprayPreset
## FXT-01: short dark red puff at the body on a T3 kill.
@export var kill_cloud_t3: GoreSprayPreset

@export_group("Look")
## Index 0 = chapter 1 (target image A), 1 = chapter 2 (target image B).
@export var chapter_palettes: Array[GorePalette]
@export var gib_set: GoreGibSet
## Faceted gore material; GoreFX makes per-palette copies.
@export var gib_material: ShaderMaterial
## Particle meshes per GoreSprayPreset.Shape (cube, streak, chip).
@export var particle_meshes: Array[Mesh]
## Particle material shared by all emitters (its tint follows the palette).
@export var particle_material: ShaderMaterial
## FXT-01: material for GoreSprayPreset.Shape.CONFETTI (camera-facing paper chunks).
@export var confetti_material: ShaderMaterial

@export_group("Hit stars and kill flash (FXT-01)")
## Hit starburst diameter (metres) for T1; T2 uses heavy_star_scale times this.
@export_range(0.05, 2.0, 0.01) var hit_star_size: float = 0.62
@export_range(1.0, 3.0, 0.05) var heavy_star_scale: float = 1.55
@export_range(1.0, 2.0, 0.05) var weakpoint_star_scale: float = 1.2
@export_range(1, 4) var hit_star_frames: int = 2
@export_range(3, 8) var hit_star_points: int = 5
## Gib-burst energy flash diameter (metres) and duration in rendered frames.
@export_range(0.5, 8.0, 0.1) var kill_flash_size: float = 2.6
@export_range(1, 20) var kill_flash_frames: int = 7
## Concurrent stars (hit stars and kill flashes share the pool; times budget_scale).
@export_range(1, 32) var max_stars: int = 10
## FXT-04 distance compensation: the star keeps its size up to this camera distance (metres),
## then grows linearly to star_distance_scale at star_distance_max and beyond.
@export var star_distance_min: float = 4.0
@export var star_distance_max: float = 12.0
@export_range(1.0, 2.0, 0.01) var star_distance_scale: float = 1.7
## Far hits also thicken the spikes and shrink the white core a little, so the star reads as a
## coloured shape instead of a white smudge over a bright enemy body. Near hits keep FXT-01.
@export_range(0.05, 0.6, 0.01) var star_inner: float = 0.3
@export_range(0.05, 0.6, 0.01) var star_inner_far: float = 0.36
@export_range(0.0, 0.3, 0.01) var star_core_shrink_far: float = 0.08
## A T4/T5 gib flash right in front of the camera would fill the screen. Below this camera
## distance it shrinks linearly, down to kill_flash_near_size_floor at the camera.
@export var kill_flash_near_distance: float = 3.0
@export_range(0.3, 1.0, 0.01) var kill_flash_near_size_floor: float = 0.72
## FXT-04 peak budget: while a full-screen white flash (ShotPunch / OverclockScreen) is at full
## strength, stars keep these shares of their energy and size, so both peaks never run at once.
@export_range(0.0, 1.0, 0.01) var flash_star_energy_floor: float = 0.45
@export_range(0.0, 1.0, 0.01) var flash_star_size_floor: float = 0.78

@export_group("Tier tuning")
## Overclock (T5) multiplier on gore particle amounts.
@export_range(1.0, 3.0, 0.05) var overclock_amount_scale: float = 1.4
## Overclock (T5) multiplier on gore particle and gib speeds.
@export_range(1.0, 3.0, 0.05) var overclock_speed_scale: float = 1.45
## Gib launch speed range at T4, metres per second.
@export var gib_speed_min: float = 3.5
@export var gib_speed_max: float = 8.5
## Upward bias added to gib launch directions (world up, before normalizing).
@export var gib_up_bias: float = 0.75
## Chunks thrown by a T4 burst (before quality scaling).
@export_range(0, 40) var burst_chunk_count: int = 12
## Height of the body centre above the enemy origin when the hit position is unknown.
@export var body_center_height: float = 1.0
## Height of the shoulders above the enemy origin.
@export var shoulder_height: float = 1.45
## Height of the hips above the enemy origin.
@export var hip_height: float = 0.92

@export_group("Surface splats")
## Physics layers that receive blood splats (layer 1 = world).
@export_flags_3d_physics var splat_mask: int = 1
## Ray length for wall splats behind the target (metres).
@export var splat_reach: float = 4.0
## FXT-01: size multiplier for wall/floor/ceiling sprays (bigger flat cartoon blots).
@export_range(0.5, 3.0, 0.05) var splat_scale: float = 1.4
## Wall and floor splat probes at T4 (before quality scaling).
@export_range(0, 40) var burst_splat_rays: int = 16
## Seconds a corpse pool takes to spread to full size.
@export var pool_grow_seconds: float = 3.0
## Corpse pool size in metres.
@export var pool_size: float = 1.5
## Delay after the kill before the pool starts (the body has fallen by then).
@export var pool_delay: float = 0.7

@export_group("Close kill splash")
## Kills within this distance splash blood toward the camera (design: 5 m). Presentation
## only: healing is decided by gameplay code.
@export var close_kill_distance: float = 5.0
## Seconds before the screen splash appears (the blood flies toward the camera first).
@export var splash_delay: float = 0.12

@export_group("D54 contact blood")
## Textured close-range contact (effects/d54/BloodContact.tscn) instead of the old faceted puffs.
@export var use_contact_blood: bool = true
## Pooled contact effects (times budget_scale, at least 3).
@export_range(3, 24) var contact_pool: int = 10
## Same-region stacking limit: at most this many contacts alive within contact_region_radius.
@export_range(1, 8) var contact_region_limit: int = 3
@export_range(0.1, 2.0, 0.05) var contact_region_radius: float = 0.6
## Seconds a contact counts against the region limit.
@export_range(0.05, 1.0, 0.01) var contact_region_seconds: float = 0.3
## Residue lifetime on walls and floors (seconds; high quality). Low quality uses half.
@export_range(5.0, 300.0, 1.0) var decal_lifetime: float = 40.0
## Close kill splash on the screen (the old full-screen smear hid the next target; D54 keeps it off).
@export var close_kill_screen_splash: bool = false
## Melee blood arc ribbon (procedural crescent; D54 replaces it with the textured contact spray).
@export var melee_blood_arc: bool = false
## Procedural starburst at enemy hits and the gib-burst energy flash (FXT-01). D54 replaces both
## with the textured contact burst; set true to bring the old stars back.
@export var procedural_hit_star: bool = false
## Chapters at or above this use the D54 look (V2 missions are chapter 4). Classic chapters 1-3
## keep the FXT-01 look so their art direction and checks do not change.
@export_range(1, 9) var d54_min_chapter: int = 4
## Textured particle meshes per GoreSprayPreset.Shape for the D54 look (mist sprite, droplet
## streak, chunk, splash); replace the faceted cube/streak/chip meshes in D54 chapters.
@export var d54_particle_meshes: Array[Mesh] = []
## D54 sprite for the gib-burst chunk spray (burst_chunks_t4): splash silhouettes, not mist.
@export var d54_chunk_mesh: Mesh
## D54: textured mist / chunk sprites are larger and alpha blended (overdraw), so D54 chapters emit
## this share of the preset amount for mist-type (CONFETTI) and chunk sprays.
@export_range(0.1, 1.0, 0.05) var d54_sprite_amount_scale: float = 0.45
## Lit, glossy residue material on the generated PNG atlas (effects/d54/materials/blood_decal.tres),
## swapped onto the decal MultiMesh in D54 chapters. Same 4 x 2 cell layout as the old atlas.
@export var d54_decal_material: ShaderMaterial

var _classic_decal_material: Material = null
var _d54_warmed: bool = false

@onready var _emitter_root: Node3D = $Emitters
@onready var _gib_root: Node3D = $Gibs
@onready var _arc_root: Node3D = $Arcs
@onready var _decals: GoreDecals = $Decals
@onready var _splash: GoreScreenSplash = $ScreenSplash
@onready var _star_root: Node3D = $Stars

var _director: EffectsDirector = null
var _emitters: Array[GoreBloodEmitter] = []
var _gibs: Array[GoreGib] = []
var _arcs: Array[GoreBloodArc] = []
var _stars: Array[GoreHitStar] = []
var _serial: int = 0
var _budget_scale: float = 1.0
var _chapter: int = 1
var _overclock_manual: bool = false
## Overclock look for the effect being played right now (set per event).
var _oc_now: bool = false
var _gib_materials: Array[ShaderMaterial] = []
var _gib_materials_bright: Array[ShaderMaterial] = []
var _executing: Dictionary = {} ## enemy instance id -> true
var _hold_left: float = 0.0
var _clear_gen: int = 0 ## bumps on clear(); delayed pools/splashes from before are dropped
var _rng := RandomNumberGenerator.new()
var _stats: Dictionary = {"emitters_recycled": 0, "gibs_recycled": 0, "gibs_frozen_by_budget": 0,
	"contacts_played": 0, "contacts_suppressed": 0}
var _contacts: Array[D54BloodContact] = []
var _contact_root: Node3D = null
## Recent contacts for the region limit: [{"p": Vector3, "t": msec}].
var _recent_contacts: Array[Dictionary] = []


func _ready() -> void:
	_rng.randomize()
	for child: Node in _emitter_root.get_children():
		if child is GoreBloodEmitter:
			_emitters.append(child as GoreBloodEmitter)
	for child: Node in _gib_root.get_children():
		if child is GoreGib:
			var gib: GoreGib = child as GoreGib
			gib.landed.connect(_on_gib_landed)
			_gibs.append(gib)
	for child: Node in _arc_root.get_children():
		if child is GoreBloodArc:
			_arcs.append(child as GoreBloodArc)
	for child: Node in _star_root.get_children():
		if child is GoreHitStar:
			_stars.append(child as GoreHitStar)
	_build_contacts()
	_build_gib_materials()
	_apply_budget()
	add_to_group(EffectsDirector.MODULE_GROUP)
	var director: EffectsDirector = EffectsDirector.find(self)
	if director != null:
		effects_director_ready(director)


## Called by EffectsDirector (directly or through the effects_module group).
func effects_director_ready(director: EffectsDirector) -> void:
	if _director == director:
		return
	_director = director
	director.register_handler(&"hit_landed", _on_hit_landed)
	director.register_handler(&"enemy_killed", _on_enemy_killed)
	director.register_handler(&"execution_started", _on_execution_started)
	director.register_handler(&"execution_finished", _on_execution_finished)
	director.register_handler(&"explosion", _on_explosion)
	director.register_provider(&"blood_splat", blood_splat)
	director.chapter_changed.connect(_on_chapter_changed)
	director.quality_changed.connect(_on_quality_changed)
	director.cleared.connect(clear)
	director.hold_requested.connect(hold)
	_chapter = director.chapter
	_budget_scale = director.budget_scale
	_apply_budget()
	_apply_palette()


# ------------------------------------------------------------------ public API

## Shared rule for integrators: true when GoreFX turns this kill into a full-body gib
## burst (T4/T5, overkill, or any kill during overclock). The enemy should then hide its
## body and skip its ragdoll/corpse, because the gibs replace it.
static func will_burst(info: HitInfo, overclock_active: bool) -> bool:
	if info == null or not info.killed:
		return false
	return info.overkill or info.tier >= HitInfo.TIER_EXECUTION or overclock_active


## Throws one severed limb with a blood spurt (for limb loss on a living enemy; the
## integrator hides the limb on the model). region: &"arm_l", &"arm_r", &"leg_l", &"leg_r".
func throw_limb(region: StringName, at: Vector3, direction: Vector3) -> void:
	if gib_set == null:
		return
	_oc_now = _is_overclock()
	var is_leg: bool = region == &"leg_l" or region == &"leg_r"
	var dir: Vector3 = _safe(direction, Vector3.FORWARD)
	_launch_part(gib_set.leg_mesh if is_leg else gib_set.arm_mesh, gib_set.leg_shape if is_leg else gib_set.arm_shape,
		at, dir, 0.9, null, 0.32)
	_fire(limb_spurt_t4, at, dir, -dir, null, 1.0)
	_freeze_oldest_simulated()


## Plays the gore for one resolved hit (what hit_landed does). For demos and checks.
func play_hit(info: HitInfo) -> void:
	_on_hit_landed(info)


## Plays the gore for one resolved kill (what enemy_killed does). For demos and checks.
func play_kill(enemy: Node3D, info: HitInfo) -> void:
	_on_enemy_killed(enemy, info)


## Leaves one blood splat on a surface (provider "blood_splat").
func blood_splat(position: Vector3, normal: Vector3, size_m: float) -> void:
	_decals.add_splat(position, normal, size_m, ATLAS_ROUND[_rng.randi() % ATLAS_ROUND.size()])


## Sets the chapter look (1 or 2) without a director.
func set_chapter(chapter: int) -> void:
	_chapter = maxi(1, chapter)
	_apply_palette()


## Overclock (T5) look without a director.
func set_overclock(active: bool) -> void:
	_overclock_manual = active


## Drops decals, pools, gibs and running emitters (level restart).
func clear() -> void:
	_clear_gen += 1
	for emitter: GoreBloodEmitter in _emitters:
		emitter.kill()
	for contact: D54BloodContact in _contacts:
		contact.kill()
	_recent_contacts.clear()
	for gib: GoreGib in _gibs:
		gib.recycle()
	for arc: GoreBloodArc in _arcs:
		arc.kill()
	for star: GoreHitStar in _stars:
		star.kill()
	_decals.clear()
	_splash.clear()
	_executing.clear()


## Presentation hold (T2 "effects freeze"): stops particle and arc motion for real seconds.
func hold(seconds: float) -> void:
	_hold_left = maxf(_hold_left, seconds)
	_set_held(true)


## Counts for checks and debug overlays.
func stats() -> Dictionary:
	var active_emitters: int = 0
	for emitter: GoreBloodEmitter in _emitters:
		if emitter.is_active():
			active_emitters += 1
	var simulated: int = 0
	var in_use: int = 0
	for gib: GoreGib in _gibs:
		if gib.is_in_use():
			in_use += 1
			if gib.is_simulating():
				simulated += 1
	var data: Dictionary = _stats.duplicate()
	data["active_emitters"] = active_emitters
	data["emitter_limit"] = _emitter_limit()
	data["simulated_gibs"] = simulated
	data["gib_limit"] = _gib_limit()
	data["gibs_in_use"] = in_use
	data["decals"] = _decals.count()
	data["decal_limit"] = _decals.capacity()
	data["screen_splash_sprites"] = _splash.active_count()
	var stars_active: int = 0
	for star: GoreHitStar in _stars:
		if star.is_active():
			stars_active += 1
	data["stars_active"] = stars_active
	data["star_limit"] = clampi(int(round(float(max_stars) * _budget_scale)), 1, maxi(_stars.size(), 1))
	var contacts_active: int = 0
	for c: D54BloodContact in _contacts:
		if c.is_active():
			contacts_active += 1
	data["contacts_active"] = contacts_active
	data["contact_limit"] = _contact_limit()
	data["decal_lifetime"] = _decals.lifetime if _decals != null else 0.0
	return data


# ------------------------------------------------------------------ event handlers

## Payloads are validated immediately (the objects are alive while the signal runs), then
## playback is deferred to the end of the frame: a kill can be resolved inside a physics
## callback (explosions, body signals) where gib bodies must not change state.
func _on_hit_landed(info: HitInfo) -> void:
	if info == null or info.killed or not _bleeds(info.target):
		# Kill gore is played by enemy_killed, which follows in the same frame.
		return
	_handle_hit.call_deferred(info, info.target.get_instance_id())


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if info == null:
		return
	var target: Node3D = enemy if enemy != null else info.target
	if not _bleeds(target):
		return
	_handle_kill.call_deferred(info, target.get_instance_id(), target.global_position)


func _handle_hit(info: HitInfo, target_id: int) -> void:
	var target: Node3D = instance_from_id(target_id) as Node3D
	_oc_now = _is_overclock()
	if info.tier >= HitInfo.TIER_HEAVY:
		_play_heavy_hit(info, target)
	else:
		_play_light_hit(info)


func _handle_kill(info: HitInfo, target_id: int, base: Vector3) -> void:
	_oc_now = _is_overclock() or info.tier >= HitInfo.TIER_OVERCLOCK
	if will_burst(info, _oc_now):
		_play_burst(base, info)
	else:
		_play_kill(base, info)
	_executing.erase(target_id)
	if info.distance >= 0.0 and info.distance <= close_kill_distance:
		_play_close_kill_splash(info)


func _on_execution_started(enemy: Node3D) -> void:
	if enemy == null or not _bleeds(enemy):
		return
	_executing[enemy.get_instance_id()] = true
	# Anticipation: a wound opens where the axe goes in.
	_oc_now = _is_overclock()
	var center: Vector3 = enemy.global_position + Vector3.UP * shoulder_height * 0.95
	_fire(wound_spurt_t2, center, Vector3.UP, Vector3.UP, enemy, 1.0)


func _on_execution_finished(enemy: Node3D) -> void:
	if enemy != null:
		_executing.erase(enemy.get_instance_id())


func _on_explosion(position: Vector3, radius: float) -> void:
	_handle_explosion.call_deferred(position, radius)


func _handle_explosion(position: Vector3, radius: float) -> void:
	# Throw nearby gibs and residue around; the explosion visuals belong to FX-03.
	for gib: GoreGib in _gibs:
		if not gib.is_in_use():
			continue
		var offset: Vector3 = gib.global_position - position
		var dist: float = offset.length()
		if dist > radius:
			continue
		var strength: float = 1.0 - dist / maxf(radius, 0.01)
		var dir: Vector3 = (offset.normalized() if dist > 0.01 else Vector3.UP) + Vector3.UP * 0.6
		gib.push(dir.normalized() * gib.mass * lerpf(2.0, 9.0, strength), _random_spin(10.0))
	_freeze_oldest_simulated()


func _on_chapter_changed(chapter: int) -> void:
	set_chapter(chapter)


func _on_quality_changed(_level: StringName, budget_scale: float) -> void:
	_budget_scale = budget_scale
	_apply_budget()


# ------------------------------------------------------------------ tiers

func _play_light_hit(info: HitInfo) -> void:
	var into: Vector3 = _safe(info.direction, Vector3.FORWARD)
	var normal: Vector3 = _safe(info.normal, -into)
	if _old_look(procedural_hit_star):
		_play_hit_star(info.position, normal, 1.0 * (weakpoint_star_scale if info.is_weakpoint else 1.0), info.is_weakpoint)
	if _d54():
		_play_contact(info.position, into, normal, 0.55 if info.is_weakpoint else 0.45)
	else:
		_fire(mist_t1, info.position, into, normal, null, 1.0)
		_fire(drops_t1, info.position, into, normal, null, 1.0)
	# Small dots on the floor below and, if close, the wall behind.
	if _rng.randf() < 0.6:
		_splat_ray(info.position, Vector3.DOWN, 2.5, 0.18, 0.12)
	if _rng.randf() < 0.4:
		_splat_ray(info.position, into, 2.5, 0.22, 0.08)
	gore_played.emit(HitInfo.TIER_LIGHT, info.position)


func _play_heavy_hit(info: HitInfo, target: Node3D) -> void:
	var into: Vector3 = _safe(info.direction, Vector3.FORWARD)
	var normal: Vector3 = _safe(info.normal, -into)
	var scale: float = 1.25 if info.is_weakpoint else 1.0
	if _old_look(procedural_hit_star):
		_play_hit_star(info.position, normal, heavy_star_scale * (weakpoint_star_scale if info.is_weakpoint else 1.0), info.is_weakpoint)
	if _d54():
		_play_contact(info.position, into, normal, 0.8 * scale)
		# Exit drops keep flying away from the attacker (toward the wall behind the target).
		_fire(exit_spray_t2, info.position, into, normal, null, 0.5 * scale)
	else:
		_fire(mist_t2, info.position, into, normal, null, scale)
		_fire(exit_spray_t2, info.position, into, normal, null, scale)
		_fire(wound_spurt_t2, info.position, into, normal, target, 1.0)
	if info.is_melee and _old_look(melee_blood_arc):
		_play_arc(info)
	# Spray marks on the wall behind the target and drops on the floor.
	_splat_ray(info.position, into, splat_reach, 0.5, 0.1, CELL_SPRAY_A)
	_splat_ray(info.position, (into + Vector3.DOWN * 0.6).normalized(), splat_reach, 0.38, 0.12, CELL_SPRAY_B)
	_splat_ray(info.position, Vector3.DOWN, 3.0, 0.32, 0.18)
	gore_played.emit(HitInfo.TIER_HEAVY, info.position)


func _play_kill(base: Vector3, info: HitInfo) -> void:
	var into: Vector3 = _safe(info.direction, Vector3.FORWARD)
	var normal: Vector3 = _safe(info.normal, -into)
	var at: Vector3 = info.position
	if _old_look(procedural_hit_star):
		_play_hit_star(at, normal, heavy_star_scale, info.is_weakpoint)
	if _d54():
		_play_contact(at, into, normal, 1.0, true)
	_fire(kill_cloud_t3, base + Vector3.UP * body_center_height, into, normal, null, 1.0)
	_fire(kill_mist_t3, at, into, normal, null, 1.0)
	_fire(kill_spray_t3, at, into, normal, null, 1.0)
	if info.is_melee and _old_look(melee_blood_arc):
		_play_arc(info)
	_splat_ray(at, into, splat_reach, 0.62, 0.1, CELL_SPRAY_A)
	_splat_ray(at, (into + Vector3.DOWN * 0.8).normalized(), splat_reach, 0.5, 0.14, CELL_SPRAY_B)
	_splat_ray(at + into * 0.4, Vector3.DOWN, 3.0, 0.45, 0.2)
	# Pool under the fallen body: the body falls along the attack direction.
	var flat: Vector3 = Vector3(into.x, 0.0, into.z)
	flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.ZERO
	_schedule_pool(base + flat * 0.8 + Vector3.UP * 0.5, pool_size, pool_delay)
	gore_played.emit(HitInfo.TIER_KILL, at)


func _play_burst(base: Vector3, info: HitInfo) -> void:
	var tier: int = HitInfo.TIER_OVERCLOCK if _oc_now else HitInfo.TIER_EXECUTION
	var into: Vector3 = _safe(info.direction, Vector3.FORWARD)
	var center: Vector3 = base + Vector3.UP * body_center_height
	var frame: Basis = Basis.IDENTITY
	var contact: Vector3 = _safe_pos(info.position, center)
	# The same pool serves upright deaths and the field guard, whose
	# authored fall has already landed before the helmet comes back.
	if _director != null and _director.has_provider(&"fragment_frame"):
		var pose: Variant = _director.call_provider(&"fragment_frame", [info])
		if pose is Transform3D:
			center = pose.origin
			frame = pose.basis
			contact = center
	var speed: float = overclock_speed_scale if _oc_now else 1.0
	if _old_look(procedural_hit_star):
		_play_hit_star(contact, -into, heavy_star_scale, info.is_weakpoint)
		_play_kill_flash(center)
	if _d54():
		_play_contact(contact, into, -into, 1.2, true)
	_fire(burst_mist_t4, center, into, -into, null, 1.0)
	_fire(burst_chunks_t4, center, into, -into, null, 1.0)
	# A level skin supplies physical chips in place of the old CRT glyphs.
	if _director == null or not _director.has_provider(&"fragment_skin"):
		_play_glitch_bits(center, into)
	if info.is_melee and _old_look(melee_blood_arc):
		_play_arc(info)
	# Body parts: torso, limbs (region decides which limb flies hardest), chunks.
	var side: Vector3 = Vector3.UP.cross(into)
	side = side.normalized() if side.length_squared() > 0.0001 else Vector3.RIGHT
	var region: StringName = info.region
	_launch_part(gib_set.torso_mesh, gib_set.torso_shape, center, into, 0.55 * speed, info, 0.35)
	var shoulder: Vector3 = center + frame.y * (shoulder_height - body_center_height)
	var hip: Vector3 = center + frame.y * (hip_height * 0.55 - body_center_height)
	if frame != Basis.IDENTITY:
		side = frame.x
	var limbs: Array[Dictionary] = [
		{"r": &"arm_l", "m": gib_set.arm_mesh, "s": gib_set.arm_shape, "p": shoulder - side * 0.3},
		{"r": &"arm_r", "m": gib_set.arm_mesh, "s": gib_set.arm_shape, "p": shoulder + side * 0.3},
		{"r": &"leg_l", "m": gib_set.leg_mesh, "s": gib_set.leg_shape, "p": hip - side * 0.12},
		{"r": &"leg_r", "m": gib_set.leg_mesh, "s": gib_set.leg_shape, "p": hip + side * 0.12},
	]
	for limb: Dictionary in limbs:
		var hard: bool = region == limb["r"]
		var pos: Vector3 = limb["p"]
		var outward: Vector3 = (pos - center)
		outward.y = maxf(outward.y, 0.0)
		var dir: Vector3 = (into * 0.8 + outward.normalized() * 0.9).normalized()
		_launch_part(limb["m"], limb["s"], pos, dir, (1.35 if hard else 0.85) * speed, info, 0.32)
		if hard:
			_fire(limb_spurt_t4, pos, dir, -dir, null, 1.0)
	var chunks: int = maxi(1, int(round(float(burst_chunk_count) * _budget_scale)))
	for i: int in chunks:
		var idx: int = _rng.randi() % maxi(gib_set.chunk_count(), 1)
		var offset: Vector3 = Vector3(_rng.randf_range(-0.25, 0.25), _rng.randf_range(-0.55, 0.45), _rng.randf_range(-0.2, 0.2))
		offset = frame * offset
		var dir: Vector3 = (into * 0.7 + (offset + Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.2, 1), _rng.randf_range(-1, 1))).normalized()).normalized()
		_launch_part(gib_set.chunk_meshes[idx], gib_set.chunk_shapes[idx], center + offset, dir, _rng.randf_range(0.85, 1.25) * speed, info, 0.22)
	_freeze_oldest_simulated()
	# Large spray on walls and floor around the body.
	var rays: int = maxi(4, int(round(float(burst_splat_rays) * _budget_scale)))
	for i: int in rays:
		var dir: Vector3 = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.9, 0.35), _rng.randf_range(-1, 1))
		dir = (dir.normalized() + into * 0.55).normalized()
		var size_m: float = _rng.randf_range(0.5, 1.05) * (1.15 if _oc_now else 1.0)
		var cell: int = CELL_SPRAY_A if i % 3 == 0 else (CELL_SPRAY_B if i % 3 == 1 else ATLAS_ROUND[_rng.randi() % 4])
		_splat_ray(center, dir, splat_reach * 1.6, size_m, _rng.randf_range(0.06, 0.25), cell)
	_schedule_pool(base + Vector3.UP * 0.5, pool_size * 1.25, pool_delay * 0.6)
	gore_played.emit(tier, center)


func _play_glitch_bits(center: Vector3, into: Vector3) -> void:
	var intensity: float = 1.0 if _oc_now else 0.75
	if _director != null and _director.has_provider(&"glitch_shards"):
		_director.call_provider(&"glitch_shards", [center, into, intensity])
		return
	_fire(glitch_bits_t4, center, into, -into, null, intensity)


func _play_close_kill_splash(info: HitInfo) -> void:
	if not _old_look(close_kill_screen_splash):
		return
	var cam: Camera3D = _camera()
	if cam == null:
		return
	var from: Vector3 = info.position
	var to_cam: Vector3 = cam.global_position - from
	if to_cam.length_squared() < 0.0001:
		return
	# A stream of blood flies from the body toward the camera (counts against the emitter budget)...
	var stream: GoreBloodEmitter = _take_emitter()
	if stream != null and kill_spray_t3 != null:
		stream.global_transform = Transform3D(Basis.IDENTITY, from)
		stream.follow = null
		_configure(stream, kill_spray_t3, to_cam.normalized(), 0.6)
		stream.spread = 9.0
		stream.initial_velocity_min = to_cam.length() / 0.22
		stream.initial_velocity_max = to_cam.length() / 0.16
		stream.gravity = Vector3.ZERO
		stream.lifetime = 0.25
		_serial += 1
		stream.fire(0.3, _serial)
	# ...and lands on the screen edge on the enemy's side.
	var local: Vector3 = cam.global_transform.basis.inverse() * (from - cam.global_position)
	var side: float = clampf(local.x / maxf(absf(local.z), 0.5), -1.0, 1.0)
	var strength: float = clampf(1.0 - info.distance / maxf(close_kill_distance, 0.1), 0.35, 1.0)
	get_tree().create_timer(splash_delay, true, false, true).timeout.connect(_delayed_splash.bind(_clear_gen, side, strength))


func _delayed_splash(gen: int, side: float, strength: float) -> void:
	if gen == _clear_gen:
		_splash.splash(side, strength)


## Seconds between two blood arcs of the same continuous weapon (chainsaw ticks every 0.1 s; a
## fresh arc per tick would just recycle the pool and smear the screen).
@export_range(0.0, 1.0, 0.01) var continuous_arc_gap: float = 0.28
var _last_arc_by_weapon: Dictionary = {}


func _play_arc(info: HitInfo) -> void:
	if info.weapon_id == &"chainsaw":
		var now: float = float(Time.get_ticks_msec()) / 1000.0
		if now - float(_last_arc_by_weapon.get(info.weapon_id, -10.0)) < continuous_arc_gap:
			return
		_last_arc_by_weapon[info.weapon_id] = now
	var arc: GoreBloodArc = _take_arc()
	if arc == null:
		return
	var into: Vector3 = _safe(info.direction, Vector3.FORWARD)
	var flat: Vector3 = Vector3(into.x, 0.0, into.z)
	flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
	# Arc centre sits 0.85 m before the impact so the band passes through it.
	var origin: Vector3 = info.position - flat * 0.85
	var basis: Basis = Basis.looking_at(flat, Vector3.UP)
	basis = basis.rotated(flat, _rng.randf_range(-0.45, 0.45))
	var scale_v: float = 1.25 if _oc_now else 1.0
	_serial += 1
	arc.play(Transform3D(basis.scaled(Vector3.ONE * scale_v), origin), -1.0 if _rng.randf() < 0.5 else 1.0,
		1.25 if _oc_now else 1.0, _serial)


# ------------------------------------------------------------------ stars (FXT-01)

## White-core starburst at a hit point, 1-2 frames, chapter rim colour.
func _play_hit_star(at: Vector3, normal: Vector3, scale_mult: float, bright: bool) -> void:
	var palette: GorePalette = _palette()
	var star: GoreHitStar = _take_star()
	if star == null or palette == null:
		return
	# Nudge toward the camera side of the surface so the star is not buried in the body.
	var pos: Vector3 = at + _safe(normal, Vector3.ZERO) * 0.08
	var mid: Color = palette.star_mid
	var edge: Color = palette.star_edge
	if _oc_now:
		edge = palette.flash_edge
	var flash: float = _screen_flash_level()
	var dk: float = _distance_k(at)
	var size_m: float = hit_star_size * scale_mult * lerpf(1.0, star_distance_scale, dk) \
			* lerpf(1.0, flash_star_size_floor, flash)
	var energy: float = (3.0 if bright else 2.4) * palette.star_energy_scale \
			* lerpf(1.0, flash_star_energy_floor, flash)
	var core: float = (0.4 if bright else 0.3) - star_core_shrink_far * dk
	_serial += 1
	star.play(pos, size_m, hit_star_frames, -0.15, {
		"points": float(hit_star_points + (_rng.randi() % 2)),
		"color_mid": mid, "color_edge": edge,
		"color_outline": palette.star_outline, "outline_share": palette.star_outline_share,
		"color_accent": palette.star_accent, "accent_share": palette.star_accent_share,
		"energy": energy, "inner": lerpf(star_inner, star_inner_far, dk), "spike_jitter": 0.45,
		"pixels": 18.0, "core_share": core}, _serial)


## Chapter-coloured energy flash at the body on a gib burst (T4/T5): thin long rays.
func _play_kill_flash(center: Vector3) -> void:
	var palette: GorePalette = _palette()
	var star: GoreHitStar = _take_star()
	if star == null or palette == null:
		return
	_serial += 1
	var flash: float = _screen_flash_level()
	var dist: float = _camera_distance(center)
	var near_k: float = 1.0
	if dist >= 0.0:
		near_k = clampf(dist / maxf(kill_flash_near_distance, 0.5), kill_flash_near_size_floor, 1.0)
	var size_m: float = kill_flash_size * (1.3 if _oc_now else 1.0) * near_k \
			* lerpf(1.0, flash_star_size_floor, flash)
	star.play(center, size_m, kill_flash_frames, 0.45, {
		"points": 11.0, "color_mid": palette.flash_mid, "color_edge": palette.flash_edge,
		"color_outline": palette.flash_outline, "outline_share": palette.flash_outline_share,
		"color_accent": palette.flash_accent, "accent_share": palette.flash_accent_share,
		"energy": (2.8 if _oc_now else 2.2) * palette.flash_energy_scale \
				* lerpf(1.0, flash_star_energy_floor, flash),
		"inner": 0.1, "spike_jitter": 0.7,
		"pixels": 40.0, "core_share": 0.2}, _serial)


## FXT-04: 0 within star_distance_min of the camera, 1 at star_distance_max and beyond.
func _distance_k(at: Vector3) -> float:
	var dist: float = _camera_distance(at)
	if dist < 0.0:
		return 0.0
	var span: float = maxf(star_distance_max - star_distance_min, 0.01)
	return clampf((dist - star_distance_min) / span, 0.0, 1.0)


## Camera distance in metres, or -1 when there is no active camera.
func _camera_distance(at: Vector3) -> float:
	var cam: Camera3D = _camera()
	if cam == null or not is_instance_valid(cam):
		return -1.0
	return cam.global_position.distance_to(at)


## Peak budget: highest white-flash level of the screen layers (0 = no flash). Those layers
## register in the "screen_flash" group and expose flash_level().
func _screen_flash_level() -> float:
	var level: float = 0.0
	for node: Node in get_tree().get_nodes_in_group(&"screen_flash"):
		if node.is_queued_for_deletion() or not node.has_method(&"flash_level"):
			continue
		level = maxf(level, float(node.call(&"flash_level")))
	return clampf(level, 0.0, 1.0)


func _take_star() -> GoreHitStar:
	if _stars.is_empty():
		return null
	var limit: int = clampi(int(round(float(max_stars) * _budget_scale)), 1, _stars.size())
	var oldest: GoreHitStar = null
	for i: int in limit:
		var star: GoreHitStar = _stars[i]
		if not star.is_active():
			return star
		if oldest == null or star.serial < oldest.serial:
			oldest = star
	if oldest != null:
		oldest.kill()
	return oldest


static func _safe_pos(p: Vector3, fallback: Vector3) -> Vector3:
	return fallback if p == Vector3.ZERO else p


# ------------------------------------------------------------------ D54 contact blood

## True when the D54 textured look plays (V2 chapters).
func _d54() -> bool:
	return use_contact_blood and _chapter >= d54_min_chapter


## For a layer D54 switches off by default: plays in classic chapters, or in D54 chapters when
## its export is turned back on.
func _old_look(enabled_in_d54: bool) -> bool:
	return enabled_in_d54 or not _d54()


func _build_contacts() -> void:
	_contact_root = Node3D.new()
	_contact_root.name = "Contacts"
	add_child(_contact_root)
	for i: int in contact_pool:
		var c: D54BloodContact = CONTACT_SCENE.instantiate() as D54BloodContact
		c.name = "Contact%02d" % i
		_contact_root.add_child(c)
		_contacts.append(c)


func _contact_limit() -> int:
	return clampi(int(round(float(contact_pool) * _budget_scale)), mini(3, _contacts.size()), maxi(_contacts.size(), 1))


## One textured contact at a resolved hit point. The spray leaves the wound back toward the
## attacker side (surface normal, lifted a little) and the droplets follow the force direction.
## Within contact_region_radius at most contact_region_limit contacts play per
## contact_region_seconds; extra hits in the same place only refresh nothing (no stacking).
func _play_contact(at: Vector3, into: Vector3, normal: Vector3, strength: float, force: bool = false) -> void:
	if _contacts.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	var window: int = int(contact_region_seconds * 1000.0)
	var near: int = 0
	var i: int = 0
	while i < _recent_contacts.size():
		var r: Dictionary = _recent_contacts[i]
		if now - int(r["t"]) > window:
			_recent_contacts.remove_at(i)
			continue
		if (r["p"] as Vector3).distance_to(at) <= contact_region_radius:
			near += 1
		i += 1
	if near >= contact_region_limit and not force:
		_stats["contacts_suppressed"] = int(_stats["contacts_suppressed"]) + 1
		return
	var slot: D54BloodContact = _take_contact()
	if slot == null:
		return
	var spray_dir: Vector3 = (_safe(normal, -into) + Vector3.UP * 0.25 + into * 0.15).normalized()
	var drop_dir: Vector3 = (into + Vector3.UP * 0.35).normalized()
	_serial += 1
	slot.play(at, spray_dir, drop_dir, strength * (1.2 if _oc_now else 1.0), _budget_scale, _serial)
	if _hold_left > 0.0:
		slot.set_held(true)
	_recent_contacts.append({"p": at, "t": now})
	_stats["contacts_played"] = int(_stats["contacts_played"]) + 1


func _take_contact() -> D54BloodContact:
	var limit: int = _contact_limit()
	var oldest: D54BloodContact = null
	for i: int in mini(limit, _contacts.size()):
		var c: D54BloodContact = _contacts[i]
		if not c.is_active():
			return c
		if oldest == null or c.serial < oldest.serial:
			oldest = c
	if oldest != null:
		oldest.kill()
	return oldest


# ------------------------------------------------------------------ emitters

func _fire(preset: GoreSprayPreset, at: Vector3, into: Vector3, normal: Vector3, follow: Node3D,
		amount_scale: float) -> void:
	if preset == null:
		return
	var emitter: GoreBloodEmitter = _take_emitter()
	if emitter == null:
		return
	var aim: Vector3 = _aim_for(preset, into, normal)
	emitter.global_transform = Transform3D(Basis.IDENTITY, at)
	_configure(emitter, preset, aim, amount_scale)
	if preset.follow_target and follow != null:
		emitter.follow = follow
		emitter.follow_offset = at - follow.global_position
	else:
		emitter.follow = null
	_serial += 1
	emitter.fire(preset.busy_seconds(), _serial)


func _configure(emitter: GoreBloodEmitter, preset: GoreSprayPreset, aim: Vector3, amount_scale: float) -> void:
	var oc: bool = _oc_now and preset.overclock_scales
	var amount_mult: float = amount_scale * (overclock_amount_scale if oc else 1.0) * lerpf(0.6, 1.0, _budget_scale)
	if _d54() and (preset.shape == GoreSprayPreset.Shape.CONFETTI or preset == burst_chunks_t4):
		amount_mult *= d54_sprite_amount_scale
	var speed_mult: float = overclock_speed_scale if oc else 1.0
	emitter.amount = maxi(1, int(round(float(preset.amount) * amount_mult)))
	emitter.lifetime = preset.lifetime
	emitter.explosiveness = preset.explosiveness
	emitter.lifetime_randomness = preset.lifetime_randomness
	emitter.direction = aim
	emitter.spread = preset.spread_degrees
	emitter.flatness = 0.0
	emitter.initial_velocity_min = preset.velocity_min * speed_mult
	emitter.initial_velocity_max = preset.velocity_max * speed_mult
	emitter.gravity = Vector3(0.0, -9.8 * preset.gravity_scale, 0.0)
	emitter.damping_min = preset.damping_min
	emitter.damping_max = preset.damping_max
	emitter.scale_amount_min = preset.size_min
	emitter.scale_amount_max = preset.size_max
	emitter.scale_amount_curve = preset.scale_curve
	if preset.emission_radius > 0.0:
		emitter.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		emitter.emission_sphere_radius = preset.emission_radius
	else:
		emitter.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINT
	var shape_index: int = clampi(int(preset.shape), 0, maxi(particle_meshes.size() - 1, 0))
	var d54_choice: Mesh = null
	if _d54():
		if preset == burst_chunks_t4 and d54_chunk_mesh != null:
			d54_choice = d54_chunk_mesh
		elif shape_index < d54_particle_meshes.size():
			d54_choice = d54_particle_meshes[shape_index]
	var d54_mesh: bool = d54_choice != null
	if d54_mesh:
		emitter.mesh = d54_choice
	elif not particle_meshes.is_empty():
		emitter.mesh = particle_meshes[shape_index]
	emitter.particle_flag_align_y = preset.shape == GoreSprayPreset.Shape.STREAK
	emitter.angle_min = 0.0
	emitter.angle_max = 360.0 if preset.rotate_randomly and preset.shape != GoreSprayPreset.Shape.STREAK else 0.0
	var confetti: bool = preset.shape == GoreSprayPreset.Shape.CONFETTI and confetti_material != null
	if d54_mesh:
		# The textured quad carries its own material (effects/d54/materials/); sprites spin freely.
		emitter.material_override = null
		emitter.angle_max = 0.0 if preset.shape == GoreSprayPreset.Shape.STREAK else 360.0
	else:
		emitter.material_override = confetti_material if confetti else particle_material
	if confetti and not d54_mesh:
		emitter.angle_max = 0.0
	var palette: GorePalette = _palette()
	if palette != null:
		if preset.color_role == GoreSprayPreset.ColorRole.GLITCH:
			emitter.color_initial_ramp = palette.glitch_variation
		elif preset.color_role == GoreSprayPreset.ColorRole.CLOUD and palette.cloud_variation != null:
			emitter.color_initial_ramp = palette.cloud_variation
		else:
			emitter.color_initial_ramp = palette.blood_variation_bright if oc and palette.blood_variation_bright != null else palette.blood_variation
	emitter.color = Color.WHITE


func _aim_for(preset: GoreSprayPreset, into: Vector3, normal: Vector3) -> Vector3:
	var base: Vector3
	match preset.aim:
		GoreSprayPreset.Aim.ATTACK_DIRECTION:
			base = into
		GoreSprayPreset.Aim.SURFACE_NORMAL:
			base = normal
		GoreSprayPreset.Aim.UP:
			base = Vector3.UP
		_:
			base = Vector3.UP
	var biased: Vector3 = base + Vector3.UP * preset.aim_up_bias
	return biased.normalized() if biased.length_squared() > 0.0001 else Vector3.UP


func _take_emitter() -> GoreBloodEmitter:
	var limit: int = _emitter_limit()
	var active: int = 0
	var oldest: GoreBloodEmitter = null
	var free_slot: GoreBloodEmitter = null
	for i: int in mini(limit, _emitters.size()):
		var emitter: GoreBloodEmitter = _emitters[i]
		if emitter.is_active():
			active += 1
			if oldest == null or emitter.serial < oldest.serial:
				oldest = emitter
		elif free_slot == null:
			free_slot = emitter
	if free_slot != null:
		return free_slot
	if oldest != null:
		oldest.kill()
		_stats["emitters_recycled"] = int(_stats["emitters_recycled"]) + 1
	return oldest


func _emitter_limit() -> int:
	return clampi(int(round(float(max_emitters) * _budget_scale)), 1, _emitters.size())


# ------------------------------------------------------------------ gibs

func _launch_part(mesh: Mesh, shape: Shape3D, at: Vector3, dir: Vector3, speed_scale: float,
		source: HitInfo, splat_m: float) -> void:
	if mesh == null or shape == null:
		return
	var gib: GoreGib = _take_gib()
	if gib == null:
		return
	var speed: float = _rng.randf_range(gib_speed_min, gib_speed_max) * speed_scale
	var launch_dir: Vector3 = (dir + Vector3.UP * gib_up_bias * _rng.randf_range(0.6, 1.2)).normalized()
	var basis: Basis = Basis.from_euler(Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU))
	_serial += 1
	gib.launch(mesh, shape, _gib_material_for_now(), Transform3D(basis, at), launch_dir * speed,
		_random_spin(14.0), _serial, splat_m * (1.2 if _oc_now else 1.0), true)
	if _director != null and _director.has_provider(&"fragment_skin"):
		_director.call_provider(&"fragment_skin", [gib.mesh_instance, source])


func _take_gib() -> GoreGib:
	var pool_limit: int = clampi(int(round(float(max_gib_pool) * _budget_scale)), 1, _gibs.size())
	var oldest: GoreGib = null
	for i: int in pool_limit:
		var gib: GoreGib = _gibs[i]
		if not gib.is_in_use():
			return gib
		if oldest == null or gib.serial < oldest.serial:
			oldest = gib
	if oldest != null:
		oldest.recycle()
		_stats["gibs_recycled"] = int(_stats["gibs_recycled"]) + 1
	return oldest


## Keeps simulated gibs within budget: the oldest ones freeze where they rest, or are
## recycled when still flying (a frozen gib must never hang in the air).
func _freeze_oldest_simulated() -> void:
	var limit: int = _gib_limit()
	var simulated: Array[GoreGib] = []
	for gib: GoreGib in _gibs:
		if gib.is_simulating():
			simulated.append(gib)
	if simulated.size() <= limit:
		return
	simulated.sort_custom(func(a: GoreGib, b: GoreGib) -> bool: return a.serial < b.serial)
	for i: int in simulated.size() - limit:
		var gib: GoreGib = simulated[i]
		if gib.linear_velocity.length() < 1.0:
			gib.freeze_in_place()
			_stats["gibs_frozen_by_budget"] = int(_stats["gibs_frozen_by_budget"]) + 1
		else:
			gib.recycle()
			_stats["gibs_recycled"] = int(_stats["gibs_recycled"]) + 1


func _gib_limit() -> int:
	return clampi(int(round(float(max_simulated_gibs) * _budget_scale)), 1, _gibs.size())


func _on_gib_landed(gib: GoreGib, position: Vector3, normal: Vector3, size_m: float) -> void:
	if not gib.is_in_use():
		return
	_decals.add_splat(position, normal, size_m, ATLAS_ROUND[_rng.randi() % ATLAS_ROUND.size()])


func _random_spin(max_speed: float) -> Vector3:
	return Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * max_speed


# ------------------------------------------------------------------ arcs

func _take_arc() -> GoreBloodArc:
	var limit: int = clampi(max_arcs, 1, _arcs.size())
	var oldest: GoreBloodArc = null
	for i: int in limit:
		var arc: GoreBloodArc = _arcs[i]
		if not arc.is_active():
			return arc
		if oldest == null or arc.serial < oldest.serial:
			oldest = arc
	if oldest != null:
		oldest.kill()
	return oldest


# ------------------------------------------------------------------ decals

## Casts a ray and leaves a splat where it hits world geometry. Static surfaces only:
## moving bodies (doors) would leave the splat floating.
func _splat_ray(from: Vector3, dir: Vector3, reach: float, size_m: float, delay: float,
		cell: int = -1) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null or dir.length_squared() < 0.0001:
		return
	var query := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * reach, splat_mask)
	query.collide_with_areas = false
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	if collider is RigidBody3D or collider is AnimatableBody3D or collider is CharacterBody3D:
		return
	if GoreDecals.is_protected_surface(collider):
		return
	var pos: Vector3 = hit["position"]
	var n: Vector3 = hit["normal"]
	var c: int = cell if cell >= 0 else ATLAS_ROUND[_rng.randi() % ATLAS_ROUND.size()]
	var along: Vector3 = dir if c == CELL_SPRAY_A or c == CELL_SPRAY_B else Vector3.ZERO
	if c != CELL_SPRAY_A and c != CELL_SPRAY_B and absf(n.y) < 0.5 and _rng.randf() < 0.45:
		c = CELL_DRIP
		along = Vector3.DOWN
	var dist: float = from.distance_to(pos)
	var shade: float = _rng.randf_range(0.85, 1.12) * (1.15 if _oc_now else 1.0)
	_decals.add_splat(pos, n, size_m * splat_scale * lerpf(0.8, 1.2, clampf(dist / reach, 0.0, 1.0)), c, along,
		delay + dist * 0.025, shade)


func _schedule_pool(probe_from: Vector3, size_m: float, delay: float) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return
	var query := PhysicsRayQueryParameters3D.create(probe_from, probe_from + Vector3.DOWN * 3.0, splat_mask)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	if collider is RigidBody3D or collider is AnimatableBody3D:
		return
	if GoreDecals.is_protected_surface(collider):
		return
	var pos: Vector3 = hit["position"]
	var n: Vector3 = hit["normal"]
	get_tree().create_timer(delay, false).timeout.connect(_delayed_pool.bind(_clear_gen, pos, n, size_m))


func _delayed_pool(gen: int, pos: Vector3, n: Vector3, size_m: float) -> void:
	if gen == _clear_gen:
		var palette: GorePalette = _palette()
		var shade: float = palette.pool_brightness if palette != null else 1.0
		_decals.add_pool(pos, n, size_m, pool_grow_seconds, shade)


# ------------------------------------------------------------------ helpers

func _bleeds(target: Object) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	# Only enemies bleed; props such as power boxes (group "damageable") do not.
	var node: Node = target as Node
	return node != null and node.is_in_group(&"enemy")


func _is_overclock() -> bool:
	if _director != null:
		return _director.overclock_active
	return _overclock_manual


func _camera() -> Camera3D:
	if _director != null:
		return _director.get_camera()
	var viewport: Viewport = get_viewport()
	return viewport.get_camera_3d() if viewport != null else null


func _palette() -> GorePalette:
	if chapter_palettes.is_empty():
		return null
	return chapter_palettes[clampi(_chapter - 1, 0, chapter_palettes.size() - 1)]


func _apply_palette() -> void:
	var palette: GorePalette = _palette()
	if palette == null:
		return
	if _classic_decal_material == null:
		_classic_decal_material = _decals.material_override
	var want: Material = d54_decal_material if _d54() and d54_decal_material != null else _classic_decal_material
	if _decals.material_override != want:
		_decals.material_override = want
		_apply_budget()
	if _d54() and not _d54_warmed and is_inside_tree():
		_d54_warmed = true
		var warm := D54Prewarm.new()
		warm.name = "D54Prewarm"
		add_child(warm)
		warm.run.call_deferred(self)
	var decal_material: ShaderMaterial = _decals.material_override as ShaderMaterial
	if decal_material != null:
		decal_material.set_shader_parameter(&"tint", palette.decal_tint)
	if confetti_material != null:
		confetti_material.set_shader_parameter(&"glitch_a", palette.confetti_glitch_a)
		confetti_material.set_shader_parameter(&"glitch_b", palette.confetti_glitch_b)
		confetti_material.set_shader_parameter(&"rim_color", palette.confetti_rim)
	_splash.tint = palette.screen_tint


func _build_gib_materials() -> void:
	_gib_materials.clear()
	_gib_materials_bright.clear()
	if gib_material == null:
		return
	for palette: GorePalette in chapter_palettes:
		var normal: ShaderMaterial = gib_material.duplicate() as ShaderMaterial
		normal.set_shader_parameter(&"cloth_top", palette.cloth_top)
		normal.set_shader_parameter(&"cloth_bottom", palette.cloth_bottom)
		normal.set_shader_parameter(&"tint", palette.gib_tint)
		_gib_materials.append(normal)
		var bright: ShaderMaterial = normal.duplicate() as ShaderMaterial
		bright.set_shader_parameter(&"brightness", palette.overclock_brightness)
		_gib_materials_bright.append(bright)


func _gib_material_for_now() -> Material:
	if _gib_materials.is_empty():
		return gib_material
	var idx: int = clampi(_chapter - 1, 0, _gib_materials.size() - 1)
	return _gib_materials_bright[idx] if _oc_now else _gib_materials[idx]


func _apply_budget() -> void:
	if _decals == null:
		return
	_decals.set_capacity(clampi(int(round(float(max_decals) * _budget_scale)), 1, 2000))
	# Low quality keeps residue for half as long (budget 0.5 -> 0.5 x lifetime).
	_decals.set_lifetime(decal_lifetime * clampf(_budget_scale, 0.25, 1.0) if _d54() else 0.0)
	var contact_limit: int = _contact_limit()
	for i: int in _contacts.size():
		if i >= contact_limit and _contacts[i].is_active():
			_contacts[i].kill()
	for i: int in _emitters.size():
		if i >= _emitter_limit() and _emitters[i].is_active():
			_emitters[i].kill()
	var pool_limit: int = clampi(int(round(float(max_gib_pool) * _budget_scale)), 1, _gibs.size())
	for i: int in range(pool_limit, _gibs.size()):
		_gibs[i].recycle()
	_freeze_oldest_simulated()


func _set_held(value: bool) -> void:
	for emitter: GoreBloodEmitter in _emitters:
		emitter.set_held(value)
	for contact: D54BloodContact in _contacts:
		contact.set_held(value)
	for arc: GoreBloodArc in _arcs:
		arc.set_held(value)


func _process(delta: float) -> void:
	if _hold_left > 0.0:
		_hold_left -= delta / maxf(Engine.time_scale, 0.001)
		if _hold_left <= 0.0:
			_set_held(false)


static func _safe(v: Vector3, fallback: Vector3) -> Vector3:
	return v.normalized() if v.length_squared() > 0.0001 else fallback
