class_name FxWeaponFX
extends Node3D
## FX-03 firearm presentation: muzzle flash + light, ejected casings, impact sparks/debris,
## bullet holes and barrel smoke. Driven only by CombatEvents through EffectsDirector:
##   weapon_fired(weapon_id, muzzle)                    -> flash, light, casing, smoke
##   surface_hit(position, normal, weapon_id, collider) -> sparks, debris, bullet hole
## Never writes gameplay state. Contract: docs/execution/FX-03.md "结果".

const FLASH_SCENE := preload("res://effects/weapons/MuzzleFlash.tscn")
const SHELL_SCENE := preload("res://effects/weapons/Shell.tscn")
const IMPACT_SCENE := preload("res://effects/weapons/ImpactBurst.tscn")
const SMOKE_SCENE := preload("res://effects/weapons/MuzzleSmoke.tscn")
## D54-VFX textured muzzle flash (four side + four front PNG silhouettes, random per shot) and
## textured surface impact (burst sprite, spark streaks, stone dust on impact_fx.png).
const D54_FLASH_SCENE := preload("res://effects/d54/MuzzleFlashD54.tscn")
const D54_IMPACT_SCENE := preload("res://effects/d54/SurfaceImpact.tscn")

## Per-weapon profiles (FxMuzzleProfile). Unknown weapon ids fire nothing.
@export var profiles: Array[Resource] = []

@export_group("Budgets")
## Casings lying around or flying; the oldest is recycled beyond this (times budget_scale).
@export_range(4, 80) var max_shells: int = 40
## Bullet holes; the oldest is recycled beyond this (times budget_scale).
@export_range(8, 240) var max_holes: int = 120
@export_range(4, 32) var impact_pool: int = 16
@export_range(1, 8) var flash_pool: int = 3
@export_range(1, 8) var smoke_pool: int = 4

@export_group("Casings")
## Seconds a resting casing keeps simulating before it is frozen in place.
@export_range(0.5, 10.0, 0.1) var shell_freeze_after: float = 2.5

@export_group("Bullet holes")
@export_range(0.01, 0.2, 0.005) var hole_size: float = 0.07
@export_range(0.01, 0.2, 0.005) var pellet_hole_size: float = 0.05
## Offset from the surface along the normal, metres (plus a tiny per-hole stagger).
@export_range(0.0, 0.02, 0.001) var hole_offset: float = 0.004
@export var hole_material: Material
@export var hole_mesh: Mesh

@export_group("Impacts")
## Spark colour for melee (axe) surface hits.
@export var melee_spark_color: Color = Color(1.0, 0.85, 0.5)
@export var debris_color_c1: Color = Color(0.1, 0.13, 0.2)
@export var debris_color_c2: Color = Color(0.22, 0.2, 0.13)
## Weapon ids handled by other modules for surface hits (laser axe has its own burst).
@export var ignored_surface_weapons: Array[StringName] = [&"laser_axe", &"chainsaw"]

@export_group("D54 textured look")
## Weapons fired with the D54 textured flash instead of the FX-03 procedural star.
@export var d54_flash_weapons: Array[StringName] = [&"bolter", &"heavy_minigun"]
## Chapters at or above this use the D54 textured surface impacts (V2 missions are chapter 4).
@export_range(1, 9) var d54_min_chapter: int = 4
@export_range(1, 8) var d54_flash_pool: int = 3
@export_range(4, 32) var d54_impact_pool: int = 12
## Surface kind for D54 impacts: &"stone" (the cathedral walls and floors) or &"metal".
@export var d54_default_surface: StringName = &"stone"

var _director: Node = null
var _field_settings: Node
var _profiles: Dictionary = {}
var _flashes: Array[Node3D] = []
var _flash_next: int = 0
var _d54_flashes: Array[Node3D] = []
var _d54_flash_next: int = 0
var _d54_impacts: Array[Node3D] = []
var _d54_impact_next: int = 0
var _serial_impacts: int = 0
var _shells: Array[RigidBody3D] = []
var _shell_next: int = 0
var _shell_rest: Array[float] = []
var _impacts: Array[Node3D] = []
var _impact_next: int = 0
var _smokes: Array[CPUParticles3D] = []
var _smoke_next: int = 0
var _holes: MultiMeshInstance3D = null
var _hole_next: int = 0
var _hole_count: int = 0
var _budget_scale: float = 1.0
var _chapter: int = 1
var _clock: float = 0.0
var _hold_until_msec: int = 0
var _rng := RandomNumberGenerator.new()
## weapon id -> {count, last}
var _bursts: Dictionary = {}
var _pending_shells: Array[Dictionary] = []
var _stats := {"fired": 0, "surface_hits": 0, "holes_spawned": 0, "holes_recycled": 0, "shells_spawned": 0, "shells_recycled": 0}


func _ready() -> void:
	_rng.randomize()
	for p: Resource in profiles:
		var prof := p as FxMuzzleProfile
		if prof != null:
			_profiles[prof.weapon_id] = prof
	_build_pools()
	add_to_group(&"effects_module")
	var director: Node = _find_director()
	if director != null:
		effects_director_ready(director)


## Called by EffectsDirector (directly or through the effects_module group).
func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	var host: Node = director.get_parent()
	if host != null and host.has_method(&"is_field_level"):
		_field_settings = host.get_node_or_null(^"GameSettings")
		if _field_settings != null and not _field_settings.changed.is_connected(_surface_settings):
			_field_settings.changed.connect(_surface_settings)
	director.call(&"register_handler", &"weapon_fired", _on_weapon_fired)
	director.call(&"register_handler", &"surface_hit", _on_surface_hit)
	director.connect(&"chapter_changed", _on_chapter_changed)
	director.connect(&"quality_changed", _on_quality_changed)
	director.connect(&"cleared", clear)
	director.connect(&"hold_requested", hold)
	_chapter = int(director.get(&"chapter"))
	_budget_scale = float(director.get(&"budget_scale"))


# ------------------------------------------------------------------ public API

## Plays the firing presentation. `muzzle` is the world muzzle transform (-Z = barrel).
func play_fire(weapon_id: StringName, muzzle: Transform3D) -> void:
	var prof: FxMuzzleProfile = _profiles.get(weapon_id) as FxMuzzleProfile
	if prof == null:
		return
	_stats["fired"] = int(_stats["fired"]) + 1
	var view := _view_weapon_nodes(muzzle)
	var follow: Node3D = view.get("muzzle") as Node3D
	# Only replace the local stamp. Keep the same variation draw for the
	# rest of the presentation and leave all world and campaign slots alone.
	var variation: float = _rng.randf()
	var edge: Node3D
	var field_amount: float = -1.0
	if follow != null and _director != null:
		var game: Node = _director.get_parent()
		if game != null and game.has_method(&"is_field_level") and game.is_field_level():
			edge = game.get_node_or_null(^"FieldEdge")
			field_amount = game.settings.flash_strength
	if edge != null and weapon_id in [&"bolter", &"heavy_minigun"]:
		edge.discharge(weapon_id, follow)
	elif weapon_id in d54_flash_weapons and not _d54_flashes.is_empty():
		var card: Node3D = _d54_flashes[_d54_flash_next]
		_d54_flash_next = (_d54_flash_next + 1) % _d54_flashes.size()
		card.call(&"fire", prof, muzzle, follow, variation)
	else:
		var flash: Node3D = _flashes[_flash_next]
		_flash_next = (_flash_next + 1) % _flashes.size()
		if weapon_id == &"rail" and field_amount >= 0.0:
			flash.call(&"fire", prof, muzzle, follow, variation, field_amount)
			if edge != null:
				edge.watch_glint(flash)
		else:
			flash.call(&"fire", prof, muzzle, follow, variation)
	if prof.shell_mesh != null:
		var eject: Node3D = view.get("eject") as Node3D
		var item := {"prof": prof, "at": _clock + prof.shell_delay, "eject": eject, "muzzle": muzzle}
		if prof.shell_delay <= 0.0:
			_eject_shell(item)
		else:
			_pending_shells.append(item)
	if prof.smoke_per_shot > 0.0:
		_puff(muzzle, follow, prof.smoke_per_shot)
	if prof.smoke_burst_min > 0:
		var b: Dictionary = _bursts.get(weapon_id, {"count": 0, "last": 0.0, "muzzle": muzzle})
		b["count"] = int(b["count"]) + 1
		b["last"] = _clock
		b["muzzle"] = muzzle
		b["follow"] = follow
		if edge != null and weapon_id == &"bolter":
			b["edge"] = edge
			b["limit"] = minf(float(b.get("limit", 1.0)), edge.wake_strength())
		else:
			b.erase("edge")
			b.erase("limit")
		_bursts[weapon_id] = b


## Plays the surface impact presentation for one bullet/pellet/melee hit.
func play_surface_hit(pos: Vector3, normal: Vector3, weapon_id: StringName, collider: Object) -> void:
	if weapon_id in ignored_surface_weapons:
		return
	_stats["surface_hits"] = int(_stats["surface_hits"]) + 1
	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var melee := weapon_id == &"axe" or weapon_id == &"kick"
	var pellet := weapon_id == &"mp133" or weapon_id == &"dbs"
	if _chapter >= d54_min_chapter and not _d54_impacts.is_empty():
		var d54: Node3D = _d54_impacts[_d54_impact_next]
		_d54_impact_next = (_d54_impact_next + 1) % _d54_impacts.size()
		var kind: StringName = _surface_kind(collider)
		_serial_impacts += 1
		d54.call(&"play", pos, n, kind, 0.3 if pellet else (0.8 if melee else 1.0), _budget_scale, _serial_impacts)
		if _field_settings != null and _director.get_parent().is_field_level():
			d54.limit_flash(_field_settings.flash_strength if _field_settings.impact_detail else 0.0)
		if not melee and _accepts_hole(collider):
			_add_hole(pos, n, pellet_hole_size if pellet else hole_size, 1.0 if pellet else 0.0)
		return
	var impact: Node3D = _impacts[_impact_next]
	_impact_next = (_impact_next + 1) % _impacts.size()
	var debris_color := debris_color_c2 if _chapter >= 2 else debris_color_c1
	impact.call(&"play", pos, n, 0.3 if pellet else (0.8 if melee else 1.0), melee, melee_spark_color if melee else Color(), debris_color)
	if not melee and _accepts_hole(collider):
		_add_hole(pos, n, pellet_hole_size if pellet else hole_size, 1.0 if pellet else 0.0)


## Drops casings, holes, smoke and sparks (level restart / director clear).
func clear() -> void:
	_hole_count = 0
	_hole_next = 0
	if _holes != null:
		_holes.multimesh.visible_instance_count = 0
	for s: RigidBody3D in _shells:
		_park_shell(s)
	_pending_shells.clear()
	_bursts.clear()
	for f: Node3D in _flashes:
		f.call(&"stop")
	for f: Node3D in _d54_flashes:
		f.call(&"stop")
	for i: Node3D in _d54_impacts:
		i.call(&"stop")
	for i: Node3D in _impacts:
		i.call(&"stop")
	for sm: CPUParticles3D in _smokes:
		sm.emitting = false
		sm.restart()
		sm.emitting = false


## Freezes sparks and smoke for real-time seconds (EffectsDirector.hold).
func hold(seconds: float) -> void:
	_hold_until_msec = maxi(_hold_until_msec, Time.get_ticks_msec() + int(seconds * 1000.0))
	_set_particle_speed(0.0)


## Counters and live counts for checks.
func stats() -> Dictionary:
	var d := _stats.duplicate()
	d["holes_visible"] = _hole_count
	d["holes_limit"] = _hole_limit()
	var live := 0
	for s: RigidBody3D in _shells:
		if s.visible:
			live += 1
	d["shells_visible"] = live
	d["shells_limit"] = _shell_limit()
	return d


# ------------------------------------------------------------------ handlers

func _on_weapon_fired(weapon_id: StringName, muzzle: Transform3D) -> void:
	play_fire(weapon_id, muzzle)


func _on_surface_hit(pos: Vector3, normal: Vector3, weapon_id: StringName, collider: Object) -> void:
	play_surface_hit(pos, normal, weapon_id, collider)


func _surface_settings(key: StringName) -> void:
	if key not in [&"flash_strength", &"impact_detail"] or not _director.get_parent().is_field_level():
		return
	var strength: float = _field_settings.flash_strength if _field_settings.impact_detail else 0.0
	for slot: Node3D in _d54_impacts:
		slot.limit_flash(strength)


func _on_chapter_changed(chapter: int) -> void:
	_chapter = chapter


func _on_quality_changed(_level: StringName, budget_scale: float) -> void:
	_budget_scale = budget_scale


# ------------------------------------------------------------------ frame

func _process(delta: float) -> void:
	_clock += delta
	if _hold_until_msec > 0 and Time.get_ticks_msec() >= _hold_until_msec:
		_hold_until_msec = 0
		_set_particle_speed(1.0)
	if _holes != null and hole_material is ShaderMaterial:
		(hole_material as ShaderMaterial).set_shader_parameter(&"now", _clock)
	var i := 0
	while i < _pending_shells.size():
		if _clock >= float(_pending_shells[i]["at"]):
			_eject_shell(_pending_shells[i])
			_pending_shells.remove_at(i)
		else:
			i += 1
	for id: StringName in _bursts.keys():
		var b: Dictionary = _bursts[id]
		var prof: FxMuzzleProfile = _profiles.get(id) as FxMuzzleProfile
		if prof != null and _clock - float(b["last"]) >= prof.burst_gap:
			if int(b["count"]) >= prof.smoke_burst_min:
				var follow_ref: Variant = b.get("follow")
				var follow: Node3D = follow_ref as Node3D if is_instance_valid(follow_ref) else null
				var amount: float = minf(1.0, prof.smoke_burst_per_shot * int(b["count"]))
				if not b.has("edge"):
					_puff(b["muzzle"], follow, amount)
				elif follow != null and is_instance_valid(b["edge"]):
					var edge: Node3D = b["edge"]
					var gain: float = minf(b["limit"], edge.wake_strength())
					if gain > 0.0 and edge.burst_vapour != null:
						_puff(b["muzzle"], follow, amount, edge.burst_vapour, gain)
			_bursts.erase(id)
	for k in _shells.size():
		var s := _shells[k]
		if not s.visible or s.freeze:
			continue
		if s.linear_velocity.length_squared() < 0.01:
			_shell_rest[k] += delta
			if _shell_rest[k] >= shell_freeze_after:
				s.freeze = true
		else:
			_shell_rest[k] = 0.0


# ------------------------------------------------------------------ internals

func _find_director() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(&"effects_director")


func _build_pools() -> void:
	for k in flash_pool:
		var f := FLASH_SCENE.instantiate() as Node3D
		f.name = "Flash%d" % k
		add_child(f)
		_flashes.append(f)
	for k in d54_flash_pool:
		var f := D54_FLASH_SCENE.instantiate() as Node3D
		f.name = "D54Flash%d" % k
		add_child(f)
		_d54_flashes.append(f)
	for k in d54_impact_pool:
		var imp := D54_IMPACT_SCENE.instantiate() as Node3D
		imp.name = "D54Impact%02d" % k
		add_child(imp)
		_d54_impacts.append(imp)
	for k in max_shells:
		var s := SHELL_SCENE.instantiate() as RigidBody3D
		s.name = "Shell%02d" % k
		add_child(s)
		_park_shell(s)
		_shells.append(s)
		_shell_rest.append(0.0)
	for k in impact_pool:
		var imp := IMPACT_SCENE.instantiate() as Node3D
		imp.name = "Impact%02d" % k
		add_child(imp)
		_impacts.append(imp)
	for k in smoke_pool:
		var sm := SMOKE_SCENE.instantiate() as CPUParticles3D
		sm.name = "Smoke%d" % k
		add_child(sm)
		_smokes.append(sm)
	_holes = MultiMeshInstance3D.new()
	_holes.name = "BulletHoles"
	_holes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = hole_mesh
	mm.instance_count = max_holes
	mm.visible_instance_count = 0
	_holes.multimesh = mm
	_holes.material_override = hole_material
	add_child(_holes)
	_holes.top_level = true
	_holes.global_transform = Transform3D.IDENTITY


func _shell_limit() -> int:
	return clampi(int(round(max_shells * _budget_scale)), 1, _shells.size())


func _hole_limit() -> int:
	return clampi(int(round(max_holes * _budget_scale)), 1, max_holes)


## Finds the first-person weapon's Muzzle / ShellEject nodes when the shot came from it.
func _view_weapon_nodes(muzzle: Transform3D) -> Dictionary:
	var out := {}
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return out
	var vm: Node = cam.get_node_or_null(^"ViewModel")
	if vm == null:
		return out
	# The view model may still point at a weapon instance that was just freed (weapon switch):
	# check validity before casting, a cast on a freed object is itself an error.
	var raw: Variant = vm.get(&"weapon_model")
	if raw == null or not is_instance_valid(raw):
		return out
	var model := raw as Node3D
	if model == null:
		return out
	var m := model.get_node_or_null(^"Muzzle") as Node3D
	if m != null and m.global_position.distance_to(muzzle.origin) < 0.25:
		out["muzzle"] = m
		out["eject"] = model.get_node_or_null(^"ShellEject") as Node3D
	return out


func _eject_shell(item: Dictionary) -> void:
	var prof: FxMuzzleProfile = item["prof"]
	# The view-model gun may have been swapped (and freed) during the shell delay.
	var eject_raw: Variant = item.get("eject")
	var eject: Node3D = eject_raw as Node3D if eject_raw != null and is_instance_valid(eject_raw) else null
	var basis: Basis
	var origin: Vector3
	if eject != null and is_instance_valid(eject):
		basis = eject.global_transform.basis.orthonormalized()
		origin = eject.global_position
	else:
		var m: Transform3D = item["muzzle"]
		basis = m.basis.orthonormalized()
		origin = m.origin + basis.z * 0.35
	var limit := _shell_limit()
	var live := 0
	for s: RigidBody3D in _shells:
		if s.visible:
			live += 1
	var shell := _shells[_shell_next]
	if shell.visible:
		_stats["shells_recycled"] = int(_stats["shells_recycled"]) + 1
	elif live >= limit:
		# Over the (quality-scaled) budget: recycle the oldest visible casing instead.
		var oldest := (_shell_next + 1) % _shells.size()
		for step in _shells.size():
			var idx := (_shell_next + 1 + step) % _shells.size()
			if _shells[idx].visible:
				oldest = idx
				break
		_park_shell(_shells[oldest])
		_stats["shells_recycled"] = int(_stats["shells_recycled"]) + 1
	_shell_rest[_shell_next] = 0.0
	_shell_next = (_shell_next + 1) % _shells.size()
	var mesh_node := shell.get_node(^"Mesh") as MeshInstance3D
	mesh_node.mesh = prof.shell_mesh
	if prof.shell_material != null:
		mesh_node.material_override = prof.shell_material
	var spin := Basis(Vector3.UP, PI * 0.5)
	shell.global_transform = Transform3D(basis * spin, origin)
	shell.visible = true
	shell.freeze = false
	shell.process_mode = Node.PROCESS_MODE_INHERIT
	var speed := _rng.randf_range(prof.shell_speed.x, prof.shell_speed.y)
	var dir := (basis.x * 1.0 + basis.y * 0.55 + basis.z * 0.25 + Vector3(_rng.randf_range(-0.1, 0.1), _rng.randf_range(-0.1, 0.1), 0.0)).normalized()
	var carrier := Vector3.ZERO
	shell.linear_velocity = dir * speed + carrier
	shell.angular_velocity = Vector3(_rng.randf_range(-25, 25), _rng.randf_range(-8, 8), _rng.randf_range(-25, 25))
	_stats["shells_spawned"] = int(_stats["shells_spawned"]) + 1


func _park_shell(s: RigidBody3D) -> void:
	s.visible = false
	s.freeze = true
	s.linear_velocity = Vector3.ZERO
	s.angular_velocity = Vector3.ZERO
	s.global_position = Vector3(0, -1000, 0)


func _accepts_hole(collider: Object) -> bool:
	if collider == null or not (collider is StaticBody3D):
		return false
	var node := collider as Node
	return not node.is_in_group(&"damageable") and not node.is_in_group(&"enemy")


func _add_hole(pos: Vector3, n: Vector3, size: float, style: float) -> void:
	var mm := _holes.multimesh
	var limit := _hole_limit()
	if _hole_count >= limit:
		_stats["holes_recycled"] = int(_stats["holes_recycled"]) + 1
	var idx := _hole_next
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.FORWARD
	var b := Basis.looking_at(-n, up)
	b = b.rotated(n, _rng.randf_range(0.0, TAU))
	var s := size * _rng.randf_range(0.85, 1.15)
	var stagger := hole_offset + float(idx % 7) * 0.0006
	mm.set_instance_transform(idx, Transform3D(b.scaled(Vector3(s, s, s)), pos + n * stagger))
	mm.set_instance_custom_data(idx, Color(_rng.randf(), _clock, 1.0, style))
	_hole_next = (_hole_next + 1) % limit
	_hole_count = mini(_hole_count + 1, limit)
	mm.visible_instance_count = _hole_count
	_stats["holes_spawned"] = int(_stats["holes_spawned"]) + 1


func _puff(
		muzzle: Transform3D, follow: Node3D, strength: float,
		veil: Material = null, gain: float = 1.0
) -> void:
	var sm := _smokes[_smoke_next]
	_smoke_next = (_smoke_next + 1) % _smokes.size()
	# Override only this pooled draw. A classic puff restores the mesh material.
	sm.material_override = veil
	sm.call(&"puff", muzzle, follow, strength, gain)


func _set_particle_speed(value: float) -> void:
	for i: Node3D in _impacts:
		i.call(&"set_speed", value)
	for i: Node3D in _d54_impacts:
		i.call(&"set_speed", value)
	for sm: CPUParticles3D in _smokes:
		sm.speed_scale = value


## D54 surface kind of a hit collider: a node or ancestor in group &"surface_metal" (or with
## meta "surface" = "metal") reads as metal; everything else uses d54_default_surface.
func _surface_kind(collider: Object) -> StringName:
	var node := collider as Node
	var depth: int = 0
	while node != null and depth < 4:
		if node.is_in_group(&"surface_metal") or String(node.get_meta(&"surface", "")) == "metal":
			return &"metal"
		if node.is_in_group(&"surface_stone") or String(node.get_meta(&"surface", "")) == "stone":
			return &"stone"
		node = node.get_parent()
		depth += 1
	return d54_default_surface
