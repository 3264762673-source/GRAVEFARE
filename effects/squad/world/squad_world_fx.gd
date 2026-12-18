class_name SquadWorldFx
extends Node3D
## Squad world-object presentation (design §10 FX-SQ-04): teleporter pillar / charge circle and
## progress, chest-open light and upgrade fly-in, data-coin absorb trails, downed marker + revive
## ring, airdrop landing impact, and coloured squad explosions. Subscribes to SquadEvents and
## CombatEvents.explosion only; it never changes gameplay state.
##
## Ranges and progress always come from the running objects (teleporter charge_radius and its
## ratio, hero revive_range / revive_progress, explosion radius); the effect never invents them.

@export var budget_scale: float = 1.0
@export var autoconnect: bool = true

var spawned_total: int = 0
## Radius (metres) of the most recent ground disc; read by checks.
var last_disc_radius: float = 0.0
## Live teleporter charge arcs (created on teleporter_activated); read by checks.
var teleporter_arcs: int = 0
## Last teleporter charge ratio received; read by checks.
var last_progress: float = -1.0
## Idle teleporter beacons created; read by checks.
var site_pillars: int = 0
## Length (metres) of the most recent beam; read by checks.
var last_beam_length: float = 0.0
## Record of the last spawn (carrier, pos, radius, color, life) for checks and debugging.
var last: Dictionary = {}

var _world: Node3D
var _ui: CanvasLayer
var _tps: Dictionary = {}
var _site_pillars: Dictionary = {}
var _downed: Dictionary = {}
var _airdrop: Array = []
var _timers: Array = []


func _ready() -> void:
	_world = get_node_or_null(^"World") as Node3D
	if _world == null:
		_world = self
	_ui = get_node_or_null(^"FlyLayer") as CanvasLayer
	if autoconnect:
		_connect_bus()


func _exit_tree() -> void:
	unbind()


func _connect_bus() -> void:
	var bus: Node = get_node_or_null(^"/root/SquadEvents")
	if bus != null:
		bus.connect(&"teleporter_activated", teleporter_activated)
		bus.connect(&"teleporter_progress", teleporter_progress)
		bus.connect(&"teleporter_charged", teleporter_charged)
		bus.connect(&"chest_opened", chest_opened)
		bus.connect(&"upgrade_gained", upgrade_gained)
		bus.connect(&"coins_changed", coins_changed)
		bus.connect(&"objective_changed", objective_changed)
		bus.connect(&"hero_downed", hero_downed)
		bus.connect(&"hero_revived", hero_revived)
		bus.connect(&"map_started", map_started)
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if combat != null:
		combat.connect(&"explosion", explosion)


func unbind() -> void:
	var bus: Node = get_node_or_null(^"/root/SquadEvents")
	if bus != null:
		for sig in [&"teleporter_activated", &"teleporter_progress", &"teleporter_charged",
				&"chest_opened", &"upgrade_gained", &"coins_changed", &"objective_changed",
				&"hero_downed", &"hero_revived", &"map_started"]:
			if bus.is_connected(sig, _handler_for(sig)):
				bus.disconnect(sig, _handler_for(sig))
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if combat != null and combat.is_connected(&"explosion", explosion):
		combat.disconnect(&"explosion", explosion)


func _handler_for(sig: StringName) -> Callable:
	match sig:
		&"teleporter_activated":
			return teleporter_activated
		&"teleporter_progress":
			return teleporter_progress
		&"teleporter_charged":
			return teleporter_charged
		&"chest_opened":
			return chest_opened
		&"upgrade_gained":
			return upgrade_gained
		&"coins_changed":
			return coins_changed
		&"objective_changed":
			return objective_changed
		&"hero_downed":
			return hero_downed
		&"hero_revived":
			return hero_revived
		&"map_started":
			return map_started
	return Callable()


func set_quality(level: StringName) -> void:
	match level:
		&"low":
			budget_scale = 0.5
		&"medium":
			budget_scale = 0.75
		_:
			budget_scale = 1.0


func clear() -> void:
	for child in _world.get_children():
		child.queue_free()
	_tps.clear()
	_site_pillars.clear()
	_downed.clear()
	_airdrop.clear()
	_timers.clear()


# --- Teleporter --------------------------------------------------------------------------------

func teleporter_activated(tp: Node3D) -> void:
	if tp == null or not is_instance_valid(tp):
		return
	var radius: float = float(tp.get("charge_radius"))
	if radius <= 0.0:
		radius = 18.0
	var ring: Node3D = _disc({
		"pos": tp.global_position, "radius": radius, "life": 3600.0, "hold": 1.0, "fade_in": 0.2,
		"color": SquadFxLib.BLUE, "color2": SquadFxLib.WHITE, "inner": 0.93, "outer": 1.0,
		"energy": 1.6, "follow": tp,
	})
	var arc: Node3D = _disc({
		"pos": tp.global_position, "radius": radius, "life": 3600.0, "hold": 1.0, "fade_in": 0.2,
		"color": SquadFxLib.BLUE, "color2": SquadFxLib.CYAN, "style": 2, "inner": 0.0, "outer": 1.0,
		"soft": 0.03, "angle_a": -PI, "angle_b": -PI, "energy": 1.4, "follow": tp,
	})
	_tps[tp] = {"ring": ring, "arc": arc}
	teleporter_arcs += 1
	_beam({
		"from": tp.global_position, "to": tp.global_position + Vector3.UP * 30.0, "radius": radius * 0.25,
		"life": 0.5, "color": SquadFxLib.BLUE, "color_tip": SquadFxLib.WHITE, "head_pos": 0.0,
		"fade_pow": 1.4, "energy": 1.3, "soft_radius": 0.8,
	})
	_flash({
		"pos": tp.global_position + Vector3.UP * 1.5, "size": radius * 0.5, "life": 0.4,
		"color_core": SquadFxLib.WHITE, "color_edge": SquadFxLib.BLUE, "energy": 2.0,
		"light": true, "light_color": SquadFxLib.BLUE, "light_range": 12.0,
	})


func teleporter_progress(ratio: float, inside: bool) -> void:
	last_progress = ratio
	for tp in _tps.keys():
		if not is_instance_valid(tp):
			_tps.erase(tp)
			continue
		var entry: Dictionary = _tps[tp]
		var arc: Node3D = entry.get("arc")
		if arc != null and is_instance_valid(arc):
			arc.call(&"set_param", &"angle_b", -PI + TAU * clampf(ratio, 0.0, 1.0))
			arc.call(&"set_param", &"energy", 1.4 + (0.8 if inside else 0.0))


func teleporter_charged(tp: Node3D) -> void:
	if tp == null or not is_instance_valid(tp):
		return
	var radius: float = float(tp.get("charge_radius"))
	if radius <= 0.0:
		radius = 18.0
	if _tps.has(tp):
		var e: Dictionary = _tps[tp]
		var ring: Node3D = e.get("ring")
		var arc: Node3D = e.get("arc")
		if ring != null and is_instance_valid(ring):
			ring.call(&"set_param", &"color", SquadFxLib.GOLD)
		if arc != null and is_instance_valid(arc):
			arc.call(&"set_param", &"color", SquadFxLib.GOLD)
	if _site_pillars.has(tp) and is_instance_valid(_site_pillars[tp]):
		_site_pillars[tp].call(&"set_param", &"color", SquadFxLib.GOLD)
	_disc({
		"pos": tp.global_position, "radius": radius, "life": 0.9, "grow": 0.35, "hold": 0.4,
		"color": SquadFxLib.GOLD, "color2": SquadFxLib.WHITE, "inner": 0.8, "outer": 1.0,
		"energy": 2.4,
	})
	_beam({
		"from": tp.global_position, "to": tp.global_position + Vector3.UP * 40.0, "radius": radius * 0.3,
		"life": 0.9, "color": SquadFxLib.GOLD, "color_tip": SquadFxLib.WHITE, "head_pos": 0.0,
		"fade_pow": 1.3, "energy": 1.8, "soft_radius": 0.8,
	})
	_flash({
		"pos": tp.global_position + Vector3.UP * 2.0, "size": radius * 0.7, "life": 0.5,
		"color_core": SquadFxLib.WHITE, "color_edge": SquadFxLib.GOLD, "energy": 2.6,
		"light": true, "light_color": SquadFxLib.GOLD, "light_range": 16.0,
	})


# --- Chest, upgrades, coins ---------------------------------------------------------------------

func chest_opened(chest: Node3D, upgrade_id: StringName) -> void:
	if chest == null or not is_instance_valid(chest):
		return
	var p: Vector3 = chest.global_position
	_beam({
		"from": p, "to": p + Vector3.UP * 5.0, "radius": 0.4, "life": 0.6, "color": SquadFxLib.GOLD,
		"color_tip": SquadFxLib.WHITE, "head_pos": 0.0, "fade_pow": 1.4, "energy": 1.8, "soft_radius": 0.8,
	})
	_disc({
		"pos": p, "radius": 1.4, "life": 0.5, "grow": 0.6, "hold": 0.3, "color": SquadFxLib.GOLD,
		"color2": SquadFxLib.WHITE, "inner": 0.8, "outer": 1.0, "energy": 2.2,
	})
	_flash({
		"pos": p + Vector3.UP * 0.8, "size": 1.4, "life": 0.4, "color_core": SquadFxLib.WHITE,
		"color_edge": SquadFxLib.GOLD, "shape": 1.0, "points": 6.0, "energy": 2.4,
		"light": true, "light_color": SquadFxLib.GOLD, "light_range": 6.0,
	})
	_fly_in(p, upgrade_id)


func upgrade_gained(_id: StringName, _stacks: int) -> void:
	_slot_flash()


func coins_changed(_total: int, delta: int) -> void:
	if delta <= 0:
		return
	var hero: Node3D = _player_hero()
	if hero == null:
		return
	var target: Vector3 = hero.global_position + Vector3.UP * 1.0
	var n: int = 0
	for node in get_tree().get_nodes_in_group(&"data_coin"):
		if n >= SquadFxLib.budget(6, budget_scale):
			break
		var coin: Node3D = node as Node3D
		if coin == null or not is_instance_valid(coin):
			continue
		_beam({
			"from": coin.global_position, "to": target, "radius": 0.05, "life": 0.18,
			"color": SquadFxLib.GOLD, "color_tip": SquadFxLib.WHITE, "head_pos": 0.6,
			"fade_pow": 1.4, "energy": 1.5,
		})
		n += 1
	_flash({
		"pos": target, "size": 0.6, "life": 0.2, "color_core": SquadFxLib.WHITE,
		"color_edge": SquadFxLib.GOLD, "energy": 1.6,
	})


# --- Objective, downed, airdrop, explosion -------------------------------------------------------

func objective_changed(step: StringName, target: Node3D) -> void:
	if target == null or not is_instance_valid(target):
		return
	var c: Color = SquadFxLib.BLUE
	match step:
		&"defeat_guardian":
			c = SquadFxLib.RED
		&"enter_teleporter":
			c = SquadFxLib.GOLD
		&"charge_teleporter":
			c = SquadFxLib.CYAN
	_disc({
		"pos": target.global_position, "radius": 3.0, "life": 1.0, "grow": 0.4, "hold": 0.5,
		"color": c, "color2": SquadFxLib.WHITE, "inner": 0.85, "outer": 1.0, "energy": 1.8,
		"follow": target,
	})
	_beam({
		"from": target.global_position, "to": target.global_position + Vector3.UP * 6.0,
		"radius": 0.5, "life": 1.0, "color": c, "color_tip": SquadFxLib.WHITE, "head_pos": 0.3,
		"fade_pow": 1.0, "energy": 1.3,
	})
	# The idle teleporter keeps a tall beacon so it is visible from 200 m (large geometry, no fog).
	if target.get("charge_radius") != null:
		_ensure_site_pillar(target)


func hero_downed(hero: Node3D) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var ring: Node3D = _disc({
		"pos": hero.global_position, "radius": 1.2, "life": 3600.0, "hold": 1.0, "fade_in": 0.2,
		"color": SquadFxLib.RED, "color2": SquadFxLib.WHITE, "inner": 0.8, "outer": 1.0,
		"energy": 1.8, "follow": hero,
	})
	var beam: Node3D = _beam({
		"from": hero.global_position, "to": hero.global_position + Vector3.UP * 3.0,
		"radius": 0.25, "life": 3600.0, "color": SquadFxLib.RED, "color_tip": SquadFxLib.WHITE,
		"head_pos": 0.2, "fade_pow": 1.0, "energy": 1.0,
	})
	var rev: Node3D = _disc({
		"pos": hero.global_position, "radius": 1.6, "life": 3600.0, "hold": 1.0, "fade_in": 0.1,
		"color": Color(0.6, 1.0, 0.7), "color2": SquadFxLib.WHITE, "style": 2, "inner": 0.0,
		"outer": 1.0, "soft": 0.04, "angle_a": -PI, "angle_b": -PI, "energy": 1.6, "follow": hero,
	})
	_downed[hero] = {"ring": ring, "beam": beam, "rev": rev}


func hero_revived(hero: Node3D, _by: Node3D) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	if _downed.has(hero):
		var e: Dictionary = _downed[hero]
		for key in ["ring", "beam", "rev"]:
			var n: Node = e.get(key)
			if n != null and is_instance_valid(n):
				n.queue_free()
		_downed.erase(hero)
	_disc({
		"pos": hero.global_position, "radius": 2.4, "life": 0.7, "grow": 0.4, "hold": 0.4,
		"color": Color(0.6, 1.0, 0.7), "color2": SquadFxLib.WHITE, "inner": 0.8, "outer": 1.0,
		"energy": 2.2,
	})
	_flash({
		"pos": hero.global_position + Vector3.UP * 1.0, "size": 1.4, "life": 0.5,
		"color_core": SquadFxLib.WHITE, "color_edge": Color(0.6, 1.0, 0.7), "energy": 2.2,
		"light": true, "light_color": Color(0.6, 1.0, 0.7), "light_range": 6.0,
	})


func map_started(_index: int, _map_id: StringName) -> void:
	_airdrop.clear()
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		_airdrop.append({"hero": node, "done": false, "t": 0.0})


func explosion(position: Vector3, radius: float) -> void:
	var big: bool = radius >= 5.0
	_disc({
		"pos": position, "radius": radius, "life": 0.5, "grow": 0.5, "hold": 0.25,
		"color": SquadFxLib.ORANGE, "color2": Color(1.0, 0.95, 0.7), "inner": 0.6, "outer": 1.0,
		"energy": 2.4, "pixels": 40.0,
	})
	_flash({
		"pos": position + Vector3.UP * 0.6, "size": radius * 0.8, "life": 0.28,
		"color_core": SquadFxLib.WHITE, "color_edge": SquadFxLib.ORANGE, "shape": 1.0,
		"points": 8.0 if big else 6.0, "energy": 2.8, "light": true,
		"light_color": SquadFxLib.ORANGE, "light_range": radius * 2.0,
	})
	_beam({
		"from": position, "to": position + Vector3.UP * (radius * 1.6), "radius": radius * 0.35,
		"life": 0.4, "color": SquadFxLib.ORANGE, "color_tip": Color(1.0, 0.95, 0.7),
		"head_pos": 0.0, "fade_pow": 1.5, "energy": 1.6, "soft_radius": 0.85,
	})


## The idle teleporter beacon: a tall blue light shaft with large geometry so it stays visible at
## 200 m without relying on fog. Spawned from objective_changed("find", tp) and recoloured gold when
## the teleporter charges.
func _ensure_site_pillar(target: Node3D) -> void:
	if _site_pillars.has(target) and is_instance_valid(_site_pillars[target]):
		return
	var pillar: Node3D = _beam({
		"from": target.global_position, "to": target.global_position + Vector3.UP * 200.0,
		"radius": 1.1, "life": 3600.0, "color": SquadFxLib.BLUE, "color_tip": SquadFxLib.WHITE,
		"head_pos": 0.35, "fade_pow": 1.1, "energy": 1.5, "soft_radius": 0.85, "follow": target,
	})
	_site_pillars[target] = pillar
	site_pillars += 1


func _process(delta: float) -> void:
	if not _airdrop.is_empty():
		var i: int = 0
		while i < _airdrop.size():
			var e: Dictionary = _airdrop[i]
			e["t"] = float(e["t"]) + delta
			var hero: Node3D = e.get("hero")
			if hero == null or not is_instance_valid(hero):
				_airdrop.remove_at(i)
				continue
			var landed: bool = hero.has_method(&"is_on_floor") and bool(hero.call(&"is_on_floor"))
			if not bool(e.get("done")) and (landed or float(e["t"]) > 6.0):
				e["done"] = true
				_airdrop_impact(hero.global_position)
				_airdrop.remove_at(i)
				continue
			i += 1
	for hero in _downed.keys():
		if not is_instance_valid(hero):
			_downed.erase(hero)
			continue
		var entry: Dictionary = _downed[hero]
		var rev: Node3D = entry.get("rev")
		if rev == null or not is_instance_valid(rev):
			continue
		var total: float = float(hero.get("revive_time"))
		if total <= 0.0:
			total = 3.0
		var prog: float = clampf(float(hero.get("revive_progress")) / total, 0.0, 1.0)
		rev.call(&"set_param", &"angle_b", -PI + TAU * prog)


func _airdrop_impact(pos: Vector3) -> void:
	_disc({
		"pos": pos, "radius": 3.2, "life": 0.55, "grow": 1.1, "hold": 0.2,
		"color": Color(0.9, 0.9, 0.95), "color2": SquadFxLib.WHITE, "inner": 0.55, "outer": 1.0,
		"energy": 2.0, "pixels": 36.0,
	})
	var puffs: int = SquadFxLib.budget(6, budget_scale)
	for i in puffs:
		var a: float = TAU * float(i) / float(maxi(puffs, 1))
		_flash({
			"pos": pos + Vector3(cos(a), 0.4, sin(a)) * 1.2, "size": 1.0, "life": 0.4,
			"color_core": Color(0.95, 0.95, 1.0, 0.5), "color_edge": Color(0.8, 0.8, 0.9, 0.3),
			"energy": 1.3, "soft": 0.6,
		})
	_flash({
		"pos": pos + Vector3.UP * 0.5, "size": 1.6, "life": 0.3, "color_core": SquadFxLib.WHITE,
		"color_edge": Color(0.85, 0.9, 1.0), "energy": 2.2, "light": true,
		"light_color": Color(0.85, 0.9, 1.0), "light_range": 8.0,
	})


# --- Instantiation and UI fly-in -----------------------------------------------------------------

func _disc(cfg: Dictionary) -> Node3D:
	spawned_total += 1
	last_disc_radius = float(cfg.get("radius", 0.0))
	last = cfg.duplicate()
	last["carrier"] = "disc"
	return SquadFxLib.disc(_world, cfg)


func _flash(cfg: Dictionary) -> Node3D:
	spawned_total += 1
	last = cfg.duplicate()
	last["carrier"] = "flash"
	return SquadFxLib.flash(_world, cfg)


func _beam(cfg: Dictionary) -> Node3D:
	spawned_total += 1
	var bf: Vector3 = cfg.get("from", Vector3.ZERO)
	var bt: Vector3 = cfg.get("to", bf)
	last_beam_length = bf.distance_to(bt)
	last = cfg.duplicate()
	last["carrier"] = "beam"
	return SquadFxLib.beam(_world, cfg)


func _player_hero() -> Node3D:
	var fallback: Node3D = null
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var h: Node3D = node as Node3D
		if h == null:
			continue
		if fallback == null:
			fallback = h
		if not bool(h.get("is_bot")):
			return h
	return fallback


## Upgrade fly-in: a small mote travels from the chest's screen position to the HUD upgrade slot,
## matching the HUD's upgrade-bar direction. The slot position is read (never written).
func _fly_in(world_pos: Vector3, upgrade_id: StringName) -> void:
	if _ui == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var from: Vector2 = cam.unproject_position(world_pos + Vector3.UP * 1.2)
	var to: Vector2 = _upgrade_slot_center()
	# A shape (not a text glyph) so the fly-in never depends on a font/glyph being present.
	var mote: ColorRect = ColorRect.new()
	mote.color = SquadFxLib.GOLD
	mote.size = Vector2(18, 18)
	mote.pivot_offset = Vector2(9, 9)
	mote.rotation = deg_to_rad(45.0)
	mote.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mote.modulate.a = 0.0
	mote.position = from - Vector2(9, 9)
	_ui.add_child(mote)
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(mote, "modulate:a", 1.0, 0.12)
	tw.tween_property(mote, "position", to - Vector2(9, 9), 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_property(mote, "modulate:a", 0.0, 0.15)
	tw.chain().tween_callback(mote.queue_free)


func _slot_flash() -> void:
	if _ui == null:
		return
	var c: Vector2 = _upgrade_slot_center()
	var dot: ColorRect = ColorRect.new()
	dot.color = SquadFxLib.GOLD
	dot.size = Vector2(28, 28)
	dot.position = c - Vector2(14, 14)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(dot)
	var tw: Tween = create_tween()
	tw.tween_property(dot, "scale", Vector2(1.8, 1.8), 0.2)
	tw.parallel().tween_property(dot, "modulate:a", 0.0, 0.3)
	tw.tween_callback(dot.queue_free)


func _hud_layer() -> Node:
	var tree: SceneTree = get_tree()
	if tree.current_scene != null:
		var n: Node = tree.current_scene.find_child("HudLayer", true, false)
		if n != null:
			return n
	return tree.root.find_child("HudLayer", true, false)


func _upgrade_slot_center() -> Vector2:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var layer: Node = _hud_layer()
	if layer != null:
		for child in layer.get_children():
			if child.has_method(&"slot"):
				for id in [&"upgrades", &"resources", &"skills"]:
					var c: Control = child.call(&"slot", id) as Control
					if c != null and c.is_visible_in_tree():
						return c.get_global_rect().get_center()
	return Vector2(vp.x * 0.5, 64.0)
