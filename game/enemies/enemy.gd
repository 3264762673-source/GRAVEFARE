class_name Enemy
extends CharacterBody3D
## Melee enemy AI (M0: Scroller). Code drives movement (CharacterBody3D + navigation); the model's
## AnimationPlayer only presents. States: idle, chase, windup, attack, stagger, wounded, executed,
## dead. Presentation hears about state changes through CombatEvents.enemy_state_changed.

## Local handoff only. The body exists after damage and burst resolution.
signal corpse_launched(body: Node3D)

@export var data: EnemyData
@export var gravity: float = 24.0
## Seconds between path refreshes while chasing.
@export var repath_interval: float = 0.35
# Each enemy scene supplies its own body. The global type is used in the
# station too, and most enemies never use the original Scroller model.
@export var ragdoll_scene: PackedScene
## Kicked enemies slide about this far over `kick_time` and interrupt their attack.
@export var kick_distance: float = 3.0
@export var kick_time: float = 0.6
## True for enemies that always explode into gibs on death (traffic colossus).
@export var death_bursts: bool = false
## Chance that a player kill leaves an ammo pickup (design.md 弹药: 25%).
@export_range(0.0, 1.0, 0.01) var ammo_drop_chance: float = 0.25
## Optional salt for deterministic per-level drop rolls (tests override the chance instead).
@export var drop_seed_salt: int = 0
## A tiny light that only lights this enemy's own meshes, so dark clothing keeps a readable
## silhouette in the dark halls without changing the level's lighting preset.
@export var silhouette_fill: bool = true

const SILHOUETTE_LIGHT_LAYER: int = 1 << 9
## V2 telegraph light, vulnerability flicker and finisher marker (docs/design_v2.md §16.2, §17.1).
const TELEGRAPH_GLOW_PATH := "res://game/v2/combat/TelegraphGlow.tscn"

## Height of the telegraph glow ring and the finisher marker above the feet (bigger enemies raise them).
@export var glow_height: float = 1.0
@export var marker_height: float = 2.1

## Kind of the attack being wound up: &"normal", &"parry" (blue) or &"unblockable" (red).
## Passed to FpsPlayer.resolve_enemy_attack when the hit lands.
var attack_kind: StringName = &"normal"
## > 0 overrides data.attack_windup for the current windup (charged attacks).
var windup_time: float = -1.0

var health: float = 60.0
var state: StringName = &"idle"
var target: FpsPlayer
var close_kill_heal: float = 10.0
var _state_time: float = 0.0
var _attack_cooldown: float = 0.0
var _lunge_timer: float = 0.0
var _repath: float = 0.0
var _has_token: bool = false
var _hit_done: bool = false
var _lunge_dir: Vector3 = Vector3.ZERO
var _wounded_left: float = 0.0
var _executioner: Node3D
var _home: Transform3D
var _anim: AnimationPlayer
var _glitch_head: Node
var _rng := RandomNumberGenerator.new()
var _freeze_left: float = 0.0
var _flash_left: float = 0.0
var _flash_material: StandardMaterial3D
var _hit_flash_script: Script
var _kick_left: float = 0.0
var _kick_dir: Vector3 = Vector3.ZERO
var _kick_push_speed: float = 0.0
var _screen_glitch: Node
var _disarm_left: float = 0.0
var _telegraph_kind: StringName = &""
var _telegraph_left: float = 0.0
var _vulnerable_left: float = 0.0
var _finisher_left: float = 0.0
var _stagger_override: float = -1.0
var _glow_node: Node3D

@onready var agent: NavigationAgent3D = $NavigationAgent3D
@onready var model_root: Node3D = $Model


func _ready() -> void:
	add_to_group(&"enemy")
	if data == null:
		data = load("res://game/data/enemies/scroller.tres") as EnemyData
	health = data.max_health
	close_kill_heal = data.close_kill_heal
	_home = global_transform
	_rng.seed = hash(name)
	_lunge_timer = data.lunge_interval * _rng.randf_range(0.5, 1.0)
	# Prefer the wrapper's AnimationPlayer: imported GLB scenes can carry an empty nested one.
	_anim = model_root.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _anim == null:
		_anim = model_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_attach_glitch_head()
	_attach_screen_glitch()
	_apply_silhouette_fill()
	_play(&"idle")


## Optional presentation component (FX-02). Attached when its scene exists; otherwise the
## placeholder head block in the scene stays visible.
func _attach_glitch_head() -> void:
	var path := "res://effects/glitch_head/GlitchHead.tscn"
	var anchor := model_root.find_child("HeadAnchor", true, false) as Node3D
	if anchor == null or not ResourceLoader.exists(path):
		return
	_glitch_head = (load(path) as PackedScene).instantiate()
	anchor.add_child(_glitch_head)
	var placeholder := get_node_or_null("HeadPlaceholder") as Node3D
	if placeholder != null:
		placeholder.visible = false
	if _glitch_head.has_method(&"set_chapter"):
		_glitch_head.call(&"set_chapter", GameState.chapter)


## Optional CRT face for the keyboard warrior and the colossus (FX-02). The component fits itself
## to the sibling `Screen` quad and hides it.
func _attach_screen_glitch() -> void:
	var path := "res://effects/glitch_head/ScreenGlitch.tscn"
	var anchor := model_root.find_child("ScreenAnchor", true, false) as Node3D
	if anchor == null or not ResourceLoader.exists(path):
		return
	_screen_glitch = (load(path) as PackedScene).instantiate()
	anchor.add_child(_screen_glitch)
	if _screen_glitch.has_method(&"set_chapter"):
		_screen_glitch.call(&"set_chapter", _chapter())


## Put the model on a dedicated light layer and let the scene's small fill light see only that
## layer. Level lights still reach it (layer 1 stays set), but the fill never brightens the room.
func _apply_silhouette_fill() -> void:
	if not silhouette_fill:
		return
	for node in model_root.find_children("*", "GeometryInstance3D", true, false):
		var mesh := node as GeometryInstance3D
		if mesh != null:
			mesh.layers = mesh.layers | SILHOUETTE_LIGHT_LAYER
	var fill := get_node_or_null("SilhouetteFill") as OmniLight3D
	if fill != null:
		fill.light_cull_mask = SILHOUETTE_LIGHT_LAYER


# ---------- Queries used by the player and other systems ----------

func is_alive() -> bool:
	return state != &"dead"


func is_hittable() -> bool:
	# During an execution only the executioner's finishing blow lands.
	return is_alive() and state != &"executed"


func is_executable() -> bool:
	if not can_be_executed():
		return false
	return state == &"wounded" or (is_alive() and health <= data.max_health * data.wounded_fraction and state != &"executed")


## Gate for execution rules that need extra state (colossus: server pack destroyed first).
func can_be_executed() -> bool:
	return true


## Point a melee swing or execution aims at (chest height).
func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.25, 0)


func can_hold_token() -> bool:
	return is_alive() and (state == &"windup" or state == &"attack" or state == &"chase")


func is_on_screen() -> bool:
	var cam := get_viewport().get_camera_3d()
	return cam != null and cam.is_position_in_frustum(aim_point())


func token_revoked() -> void:
	_has_token = false
	if state == &"windup":
		_set_state(&"chase")


# ---------- Damage ----------

## Presentation hooks used by FeedbackDirector (target-only hit freeze) and placeholder hit FX.
func hit_freeze(seconds: float) -> void:
	_freeze_left = maxf(_freeze_left, seconds)
	if _anim != null:
		_anim.speed_scale = 0.0


func flash(seconds: float) -> void:
	_flash_left = maxf(_flash_left, seconds)
	if DisplayServer.get_name() == "headless":
		return
	if _hit_flash_script == null and ResourceLoader.exists("res://effects/glitch_head/hit_flash.gd"):
		_hit_flash_script = load("res://effects/glitch_head/hit_flash.gd") as Script
	if _hit_flash_script != null:
		# FX-02 overlay: skips the glitch head / screen face (they flash through their own shader).
		_hit_flash_script.call(&"apply", model_root, _chapter())
		return
	if _flash_material == null:
		_flash_material = StandardMaterial3D.new()
		_flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_material.albedo_color = Color(1, 1, 1, 0.55)
		_flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_overlay = _flash_material


func _update_presentation_timers(delta: float) -> void:
	if _freeze_left > 0.0:
		_freeze_left -= delta
		if _freeze_left <= 0.0 and _anim != null:
			_anim.speed_scale = 1.0
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			if _hit_flash_script != null:
				_hit_flash_script.call(&"clear", model_root)
			else:
				for mi in model_root.find_children("*", "MeshInstance3D", true, false):
					(mi as MeshInstance3D).material_overlay = null


## Apply a resolved hit (called by CombatRules). Sets info.killed / info.overkill.
func receive_hit(info: HitInfo) -> void:
	if not is_alive():
		return
	if state == &"executed" and info.attacker != _executioner:
		return
	# Vulnerability (blocked / parried, §16.3) scales the damage taken; HitInfo stays unchanged.
	health -= info.damage * damage_taken_multiplier()
	if target == null:
		_notice(info.attacker as FpsPlayer)
	if health <= 0.0:
		info.killed = true
		if death_bursts:
			info.overkill = true
		# Preset overkill (point-blank shotgun) may only be raised here, never cleared.
		info.overkill = info.overkill or info.damage >= data.max_health * 1.5
		_die(info)
		return
	if health <= data.max_health * data.wounded_fraction and state != &"wounded":
		_release_token()
		_wounded_left = data.wounded_time
		_set_state(&"wounded")
		return
	if state == &"wounded":
		return
	# Hits interrupt windups and briefly stagger.
	_release_token()
	_set_state(&"stagger")
	_face_away_kick(info.direction)


func begin_execution(executioner: Node3D) -> void:
	_executioner = executioner
	_release_token()
	_set_state(&"executed")
	velocity = Vector3.ZERO


func _die(info: HitInfo) -> void:
	_clear_kicked_meta()
	_release_token()
	_clear_defence_state()
	_set_state(&"dead")
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 0
	for hitbox in find_children("*", "Area3D", true, false):
		(hitbox as Area3D).set_deferred(&"monitorable", false)
		(hitbox as Area3D).collision_layer = 0
	visible = false
	set_physics_process(false)
	process_mode = Node.PROCESS_MODE_DISABLED
	# CombatRules.resolve() fills info.tier after receive_hit() returns, so the corpse/burst
	# decision must wait for the end of the frame (design.md 结算时序).
	_resolve_death.call_deferred(info)


## Deferred end-of-frame death presentation: gibs are FX-01's job, corpses are ours.
func _resolve_death(info: HitInfo) -> void:
	if info == null or not is_inside_tree():
		return
	_maybe_drop_ammo(info)
	if _will_burst(info):
		return
	_spawn_corpse(info)


## Deterministic 25% ammo drop keyed by level + enemy name, so a restart repeats the same drops.
## Firearm kills drop half a magazine of that calibre; melee, kick or explosion kills drop 9x19.
func _maybe_drop_ammo(info: HitInfo) -> void:
	if info.attacker == null or not info.attacker.is_in_group(&"player"):
		return
	var state_node := get_node_or_null(^"/root/GameState")
	var level_key: String = String(state_node.get(&"level_id")) if state_node != null else name
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s|%d" % [level_key, name, drop_seed_salt])
	if rng.randf() > ammo_drop_chance:
		return
	var caliber := &"9x19"
	var rounds := 8
	var weapon_id := String(info.weapon_id)
	if weapon_id in ["glock17", "ak74n", "mp133", "revolver", "dbs", "chaingun", "plasma", "rail", "rocket", "grenade"]:
		var path := "res://game/data/weapons/%s.tres" % weapon_id
		if ResourceLoader.exists(path):
			var data: WeaponData = load(path) as WeaponData
			if data != null:
				caliber = data.caliber
				var box: int = data.ammo_box if data.ammo_box > 0 else data.magazine_size
				rounds = maxi(1, int(round(box * 0.5)))
	var scene_path := ""
	match caliber:
		&"5.45x39":
			scene_path = "res://game/level/PickupAmmo545.tscn"
		&"12x70":
			scene_path = "res://game/level/PickupAmmo12.tscn"
		_:
			scene_path = "res://game/level/PickupAmmo9.tscn"
	var scene := load(scene_path) as PackedScene
	if scene == null:
		return
	var pickup := scene.instantiate() as Node3D
	pickup.set(&"kind", 1)
	pickup.set(&"caliber", caliber)
	pickup.set(&"amount", rounds)
	var parent := get_parent()
	if parent == null:
		pickup.free()
		return
	parent.add_child(pickup)
	pickup.global_position = global_position + Vector3(0, 0.05, 0)
	pickup.rotation.y = rng.randf_range(0.0, TAU)


## Same rule as GoreFX.will_burst (loaded at call time so this script has no FX dependency).
func _will_burst(info: HitInfo) -> bool:
	var script: Script = null
	if ResourceLoader.exists("res://effects/gore/gore_fx.gd"):
		script = load("res://effects/gore/gore_fx.gd") as Script
	if script != null:
		return bool(script.call(&"will_burst", info, _overclock_active()))
	return info.overkill or info.tier >= HitInfo.TIER_EXECUTION or _overclock_active()


func _overclock_active() -> bool:
	var player := get_tree().get_first_node_in_group(&"player")
	return player != null and player.has_method(&"overclock_active") and bool(player.call(&"overclock_active"))


func _chapter() -> int:
	var state_node := get_node_or_null(^"/root/GameState")
	return int(state_node.get(&"chapter")) if state_node != null else 1


# ---------- Kick and knockback (player side calls these through has_method guards) ----------

## Player kick: interrupt the current attack and slide about `kick_distance` over `kick_time`.
## The `kicked` meta stays set until the slide ends so a power cabinet can notice the impact.
func on_kicked(direction: Vector3, kicker: Node3D) -> void:
	if not is_alive():
		return
	_interrupt_attack()
	set_meta(&"kicked", true)
	if kicker != null:
		set_meta(&"kicked_by", kicker)
	var dir := Vector3(direction.x, 0.0, direction.z)
	if dir.length() < 0.01:
		dir = -global_basis.z
	_kick_dir = dir.normalized()
	_kick_left = kick_time
	_kick_push_speed = kick_distance / maxf(kick_time, 0.01)
	velocity = _kick_dir * _kick_push_speed
	_set_state(&"stagger")


## Overclock shove: `impulse` is a horizontal velocity in m/s. No `kicked` meta.
func apply_knockback(impulse: Vector3) -> void:
	if not is_alive():
		return
	_interrupt_attack()
	var flat := Vector3(impulse.x, 0.0, impulse.z)
	if flat.length() < 0.01:
		return
	_kick_dir = flat.normalized()
	_kick_push_speed = flat.length()
	_kick_left = 0.35
	velocity = flat
	_set_state(&"stagger")


func _interrupt_attack() -> void:
	_release_token()
	_attack_cooldown = maxf(_attack_cooldown, 0.4)


## Garlic pulse: interrupt an attack and postpone the next one without rooting the enemy.
func apply_disarm(seconds: float) -> void:
	if not is_alive():
		return
	_disarm_left = maxf(_disarm_left, seconds * (0.4 if data.id == &"colossus" else 1.0))
	_interrupt_attack()
	if state in [&"windup", &"attack", &"lunge"]:
		_set_state(&"stagger")


func _update_disarm(delta: float) -> void:
	_disarm_left = maxf(0.0, _disarm_left - delta)
	if _disarm_left > 0.0:
		_attack_cooldown = maxf(_attack_cooldown, _disarm_left + 0.08)


func _clear_kicked_meta() -> void:
	if has_meta(&"kicked"):
		remove_meta(&"kicked")
	if has_meta(&"kicked_by"):
		remove_meta(&"kicked_by")


# ---------- V2 defence hooks (docs/design_v2.md §16; FpsPlayer.resolve_enemy_attack calls them) ----------

## Announce the current windup's attack kind: `parry` shows a blue glow, `unblockable` a red one.
## Broadcasts enemy_cue telegraph_parry / telegraph_unblockable; telegraph_end when it is over.
func telegraph(kind: StringName, seconds: float) -> void:
	if not is_alive():
		return
	attack_kind = kind
	if kind != &"parry" and kind != &"unblockable":
		return
	_telegraph_kind = kind
	# Covers the windup plus a short grace through the hit frame.
	_telegraph_left = seconds + 0.2
	_glow().call(&"show_telegraph", kind)
	CombatEvents.enemy_cue.emit(self, StringName("telegraph_" + String(kind)))


func end_telegraph() -> void:
	if _telegraph_kind == &"":
		return
	_telegraph_kind = &""
	_telegraph_left = 0.0
	if _glow_node != null:
		_glow_node.call(&"hide_telegraph")
	CombatEvents.enemy_cue.emit(self, &"telegraph_end")


## Current telegraph kind (&"" when none). Checks and HUD hints read it.
func telegraph_kind() -> StringName:
	return _telegraph_kind


## Parried: swarm enemies die on the spot (HitInfo weapon_id parry, melee, through CombatRules).
## Elites override this (stagger + finisher window).
func on_parried(player: Node3D) -> void:
	if not is_alive():
		return
	var info := HitInfo.new()
	info.attacker = player
	info.target = self
	info.position = aim_point()
	var from: Vector3 = player.global_position if player != null else global_position + global_basis.z
	info.direction = (global_position - from).normalized() if global_position.distance_to(from) > 0.01 else -global_basis.z
	info.normal = -info.direction
	info.weapon_id = &"parry"
	info.is_melee = true
	info.distance = global_position.distance_to(from)
	info.region = &"torso"
	info.damage = maxf(health, data.max_health) + 1.0
	CombatRules.resolve(info, false, false)


## Blocked: a short stagger (0.3 s) and the vulnerability window.
func on_blocked(_player: Node3D) -> void:
	if not is_alive():
		return
	_interrupt_attack()
	make_vulnerable(_defence_number(&"v2.defence.vulnerable_time", 2.2))
	stagger_for(_defence_number(&"v2.defence.block_stagger", 0.3))


## Perfect dodge: the attacker opens a finisher window (F executes it).
func on_perfect_dodged(_player: Node3D) -> void:
	if not is_alive():
		return
	open_finisher_window(_defence_number(&"v2.defence.perfect_dodge_finisher", 1.2))


## Enter stagger for `seconds` (overrides data.stagger_time for this stagger only).
func stagger_for(seconds: float) -> void:
	if not is_alive() or state == &"executed":
		return
	_release_token()
	_set_state(&"stagger")
	_stagger_override = seconds


## Slide `velocity_xz` (m/s, horizontal) for `seconds` and stagger the whole time (parry shockwave,
## glory-kill shove).
func shove(velocity_xz: Vector3, seconds: float) -> void:
	if not is_alive() or state == &"executed":
		return
	_interrupt_attack()
	var flat := Vector3(velocity_xz.x, 0.0, velocity_xz.z)
	if flat.length() > 0.01:
		_kick_dir = flat.normalized()
		_kick_push_speed = flat.length()
		_kick_left = seconds
		velocity = flat
	stagger_for(seconds)


## Take `damage_taken_multiplier()` (1.5) damage for `seconds`. Yellow flicker; cues
## vulnerable_start / vulnerable_end.
func make_vulnerable(seconds: float) -> void:
	if not is_alive() or seconds <= 0.0:
		return
	var was := _vulnerable_left > 0.0
	_vulnerable_left = maxf(_vulnerable_left, seconds)
	if not was:
		_glow().call(&"set_vulnerable", true)
		CombatEvents.enemy_cue.emit(self, &"vulnerable_start")
		_refresh_finisher_marker()


func is_vulnerable() -> bool:
	return _vulnerable_left > 0.0


## Damage scale applied in receive_hit before health drops (1.5 while vulnerable).
func damage_taken_multiplier() -> float:
	return _defence_number(&"v2.defence.vulnerable_multiplier", 1.5) if _vulnerable_left > 0.0 else 1.0


## Open a finisher window for `seconds` (perfect dodge, elite parry). Cue finisher_ready.
func open_finisher_window(seconds: float) -> void:
	if not is_alive() or seconds <= 0.0:
		return
	_finisher_left = maxf(_finisher_left, seconds)
	_refresh_finisher_marker()


func finisher_window_open() -> bool:
	return _finisher_left > 0.0


## &"none" (classic execution), &"glory" (first-person, swarm) or &"cinematic" (elite stage).
func finisher_kind() -> StringName:
	return &"none"


func _update_defence_timers(delta: float) -> void:
	if _telegraph_left > 0.0:
		_telegraph_left -= delta
		if _telegraph_left <= 0.0:
			end_telegraph()
	if _vulnerable_left > 0.0:
		_vulnerable_left -= delta
		if _vulnerable_left <= 0.0:
			_vulnerable_left = 0.0
			if _glow_node != null:
				_glow_node.call(&"set_vulnerable", false)
			CombatEvents.enemy_cue.emit(self, &"vulnerable_end")
	if _finisher_left > 0.0:
		_finisher_left = maxf(0.0, _finisher_left - delta)
	_refresh_finisher_marker()


## Finisher marker above the head while is_executable() holds for a glory/cinematic finisher;
## finisher_ready is announced once each time the marker appears.
func _refresh_finisher_marker() -> void:
	if finisher_kind() == &"none":
		return
	var show := is_executable()
	var shown := _glow_node != null and bool(_glow_node.call(&"marker_visible"))
	if show == shown:
		return
	_glow().call(&"set_marker", show)
	if show:
		CombatEvents.enemy_cue.emit(self, &"finisher_ready")


func _clear_defence_state() -> void:
	if _telegraph_kind != &"":
		end_telegraph()
	if _vulnerable_left > 0.0:
		_vulnerable_left = 0.0
		CombatEvents.enemy_cue.emit(self, &"vulnerable_end")
	_finisher_left = 0.0
	_stagger_override = -1.0
	attack_kind = &"normal"
	windup_time = -1.0
	if _glow_node != null:
		_glow_node.call(&"clear_all")


## The telegraph glow / vulnerability flicker / finisher marker component (instanced on demand).
func _glow() -> Node3D:
	if _glow_node == null or not is_instance_valid(_glow_node):
		_glow_node = (load(TELEGRAPH_GLOW_PATH) as PackedScene).instantiate() as Node3D
		_glow_node.name = "TelegraphGlow"
		add_child(_glow_node)
		_glow_node.call(&"configure", glow_height, marker_height)
	return _glow_node


func _defence_number(key: StringName, fallback: float) -> float:
	var script: Script = load("res://game/v2/v2_tuning.gd") as Script
	return float(script.call(&"number", self, key, fallback))


## Shared slide for kicked / shoved enemies. Returns the horizontal velocity for this frame.
func _update_kick_motion(delta: float) -> Vector3:
	if _kick_left <= 0.0:
		return Vector3.ZERO
	_kick_left = maxf(0.0, _kick_left - delta)
	var move := _kick_dir * _kick_push_speed
	if _kick_left <= 0.0:
		_clear_kicked_meta()
		_attack_cooldown = maxf(_attack_cooldown, 0.3)
		_set_state(&"chase" if target != null else &"idle")
	return move


func _spawn_corpse(info: HitInfo) -> void:
	if ragdoll_scene == null:
		return
	var corpse := ragdoll_scene.instantiate() as Node3D
	get_parent().add_child(corpse)
	corpse.global_transform = global_transform
	if corpse.has_method(&"launch"):
		corpse.call(&"launch", info.direction, info.tier >= HitInfo.TIER_EXECUTION, info.position)
	corpse_launched.emit(corpse)


## Level restart: back to the spawn point, full health, idle.
func reset_enemy() -> void:
	process_mode = Node.PROCESS_MODE_INHERIT
	visible = true
	global_transform = _home
	health = data.max_health
	target = null
	velocity = Vector3.ZERO
	collision_layer = 4
	collision_mask = 7
	for hitbox in find_children("*", "Area3D", true, false):
		(hitbox as Area3D).monitorable = true
		(hitbox as Area3D).collision_layer = 8
	_has_token = false
	_attack_cooldown = 0.0
	_disarm_left = 0.0
	_kick_left = 0.0
	_clear_kicked_meta()
	_flash_left = 0.0
	if _hit_flash_script != null:
		_hit_flash_script.call(&"clear", model_root)
	_clear_defence_state()
	set_physics_process(true)
	_set_state(&"idle")


# ---------- State machine ----------

func _set_state(next: StringName) -> void:
	if state == next and next != &"stagger":
		return
	state = next
	_state_time = 0.0
	_hit_done = false
	if next != &"windup" and next != &"attack" and next != &"lunge":
		# The wound-up attack is over (landed, interrupted or abandoned).
		attack_kind = &"normal"
		windup_time = -1.0
		if _telegraph_kind != &"":
			end_telegraph()
	if next != &"stagger":
		_stagger_override = -1.0
	var cue := next
	if next == &"wounded":
		cue = &"executable"
	CombatEvents.enemy_state_changed.emit(self, cue)
	if _glitch_head != null and _glitch_head.has_method(&"set_state"):
		var head_state := &"normal"
		match next:
			&"windup":
				head_state = &"alert"
			&"wounded":
				head_state = &"executable"
		_glitch_head.call(&"set_state", head_state)
	_update_head_placeholder()
	_play_state_anim(next)


## Clip mapping. Specialised enemies override this with their own animation library.
func _play_state_anim(next: StringName) -> void:
	match next:
		&"idle":
			_play(&"idle")
		&"chase":
			_play(&"chase", 1.15)
		&"windup", &"attack":
			if state == &"windup":
				_play(&"slap", 0.9)
		&"stagger":
			_play(&"hit_front", 1.6)
		&"wounded":
			_play(&"wounded")
		&"lunge":
			_play(&"lunge", 1.4)
		&"executed":
			_play(&"hit_slap", 1.5)


func _physics_process(delta: float) -> void:
	_update_presentation_timers(delta)
	_update_disarm(delta)
	_update_defence_timers(delta)
	if _freeze_left > 0.0 and state != &"dead":
		# Target-only hit freeze: the enemy holds still for a few frames (research.md T1/T2).
		velocity = Vector3.ZERO
		return
	_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_lunge_timer = maxf(0.0, _lunge_timer - delta)
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0
	var desired := Vector3.ZERO
	if _kick_left > 0.0:
		desired = _update_kick_motion(delta)
	else:
		if target != null and not target.alive and state != &"idle":
			_release_token()
			_set_state(&"idle")
		match state:
			&"idle":
				_look_for_player()
			&"chase":
				desired = _chase(delta)
			&"windup":
				_windup_tick(delta)
				if _state_time >= (windup_time if windup_time > 0.0 else data.attack_windup):
					_set_state(&"attack")
			&"attack":
				desired = _attack_tick(delta)
				if _state_time >= _attack_recover_time():
					_attack_cooldown = data.attack_cooldown
					_release_token()
					_set_state(&"chase")
			&"lunge":
				desired = _lunge_dir * data.lunge_speed
				if not _hit_done and _target_distance() < data.attack_range:
					_hit_done = true
					_try_hit(data.lunge_damage, data.attack_range + 0.4)
				if _state_time >= 0.4:
					_release_token()
					_attack_cooldown = data.attack_cooldown
					_set_state(&"stagger")
			&"stagger":
				if _state_time >= (_stagger_override if _stagger_override > 0.0 else data.stagger_time):
					_set_state(&"chase" if target != null else &"idle")
			&"wounded":
				_wounded_left -= delta
				desired = _chase(delta) * 0.35 if _wounded_left <= 0.0 else Vector3.ZERO
			&"executed":
				pass
	if not is_alive():
		# Killed during its own tick (a parried bite): _die already removed the body from physics.
		return
	velocity.x = desired.x
	velocity.z = desired.z
	move_and_slide()


## Windup facing (D54-FEEL hook). XenoEnemy limits the turn rate once its strike direction locks.
func _windup_tick(delta: float) -> void:
	_face_target(delta)


## One attack-state tick; returns the desired horizontal velocity. The default resolves the hit on
## the first attack frame (classic behaviour); XenoEnemy sweeps a strike window instead.
func _attack_tick(delta: float) -> Vector3:
	_face_target(delta)
	if not _hit_done:
		_hit_done = true
		_try_hit(data.attack_damage, data.attack_range + 0.3)
		if _telegraph_kind != &"":
			end_telegraph()
	return Vector3.ZERO


## Seconds the attack state lasts before the enemy returns to the chase.
func _attack_recover_time() -> float:
	return data.attack_recover


func _look_for_player() -> void:
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player == null or not player.alive:
		return
	var to := player.global_position - global_position
	if to.length() > data.sight_range:
		return
	var facing := -global_basis.z
	var flat := Vector3(to.x, 0, to.z).normalized()
	var in_fov := rad_to_deg(facing.angle_to(flat)) <= data.sight_fov_degrees * 0.5
	if (in_fov or to.length() < 3.0) and _can_see(player):
		_notice(player)


## Gunshots and nearby fights alert idle enemies (called by the game root on weapon_fired).
func hear_noise(at: Vector3, player: FpsPlayer) -> void:
	if state == &"idle" and at.distance_to(global_position) <= data.hearing_range:
		_notice(player)


func _notice(player: FpsPlayer) -> void:
	if player == null or not is_alive():
		return
	target = player
	if state == &"idle":
		_set_state(&"chase")


func _can_see(player: FpsPlayer) -> bool:
	var query := PhysicsRayQueryParameters3D.create(aim_point() + Vector3(0, 0.3, 0), player.eye_position(), 1)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _target_distance() -> float:
	if target == null:
		return INF
	var to := target.global_position - global_position
	to.y = 0.0
	return to.length()


func _chase(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var dist := _target_distance()
	var tokens := AttackTokens.find(self)
	if dist <= data.attack_range and _attack_cooldown <= 0.0 and state == &"chase":
		if tokens == null or tokens.acquire(self, data.token_kind, is_on_screen()):
			_has_token = true
			_set_state(&"windup")
			return Vector3.ZERO
	if data.lunge_enabled and state == &"chase" and _lunge_timer <= 0.0 and dist >= data.lunge_min_range \
			and dist <= data.lunge_max_range and _attack_cooldown <= 0.0 and _can_see(target):
		if tokens == null or tokens.acquire(self, data.token_kind, is_on_screen()):
			_has_token = true
			_lunge_timer = data.lunge_interval
			var to := target.global_position - global_position
			_lunge_dir = Vector3(to.x, 0, to.z).normalized()
			_set_state(&"lunge")
			return Vector3.ZERO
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
	if dist <= data.attack_range * 0.8:
		_face_target(delta)
		return Vector3.ZERO
	dir = dir.normalized()
	_face_dir(dir, delta)
	return dir * data.move_speed


func _try_hit(damage: float, reach: float) -> void:
	if target == null or not target.alive:
		return
	var in_reach := _target_distance() <= reach
	if not in_reach and target.defence_enabled and target.is_dodging():
		# The marine dodged out of reach: still an evaded attack (dodge / perfect dodge cues).
		var from_start := target.dodge_start_position - global_position
		from_start.y = 0.0
		in_reach = from_start.length() <= reach and target.dodge_invulnerable()
	if in_reach:
		if target.defence_enabled:
			target.resolve_enemy_attack(self, damage, attack_kind, data.id)
		else:
			target.take_damage(damage, global_position, data.id)
		CombatEvents.enemy_attack.emit(self, data.attack_id)


func _face_target(delta: float) -> void:
	if target != null:
		var to := target.global_position - global_position
		to.y = 0.0
		if to.length() > 0.01:
			_face_dir(to.normalized(), delta)


func _face_dir(dir: Vector3, delta: float) -> void:
	var yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(data.turn_speed * delta, 0.0, 1.0))


func _face_away_kick(direction: Vector3) -> void:
	# Small shove away from the hit so impacts read; movement code takes over next tick.
	var push := Vector3(direction.x, 0, direction.z).normalized() * 0.15
	move_and_collide(push)


func _release_token() -> void:
	if not _has_token:
		return
	_has_token = false
	var tokens := AttackTokens.find(self)
	if tokens != null:
		tokens.release(self, data.token_kind)


## A live enemy freed while holding an attack token (restart, scripted despawn) gives it back,
## so the pool never keeps a freed holder.
func _exit_tree() -> void:
	if _has_token and is_inside_tree():
		_release_token()


func _play(clip: StringName, speed: float = 1.0) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	_anim.play(clip, 0.12, speed)


## Placeholder head block colours mirror the state until the FX-02 glitch head arrives.
func _update_head_placeholder() -> void:
	var block := get_node_or_null("HeadPlaceholder") as MeshInstance3D
	if block == null or not block.visible:
		return
	var mat := block.get_surface_override_material(0) as StandardMaterial3D
	if mat == null:
		return
	var color := Color("#35e8ff")
	match state:
		&"windup", &"attack", &"lunge":
			color = Color("#ff2a3a")
		&"wounded", &"executed":
			color = Color("#3dff6a")
	mat.emission = color
	mat.albedo_color = color
