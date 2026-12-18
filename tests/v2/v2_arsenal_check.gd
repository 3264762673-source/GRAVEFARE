extends SceneTree
## D-39 arsenal check (docs/design_v2.md §14) from the real entry scene, rendered:
## - the V2 hall holds 12 weapon pickup pads covering the design list, each on the navigation mesh,
##   walk-through (no blocking collision), outside the relay's 6 m hold circle and off the main and
##   flank paths; spawn -> relay and spawn -> evac paths stay complete;
## - walking into each pad adds the weapon to `owned` and shows "获得新武器 · <name>";
## - number keys (real key events) reach every weapon and the mouse wheel cycles through all owned;
## - every weapon fired at a xeno raises hit_landed + enemy_killed and the original v0.1.1 effects
##   (WeaponFX muzzle, ArsenalFX beams / rings / sparks, GoreFX blood / star / gibs, ExplosionFX,
##   FeedbackDirector hit feel, AudioDirector cues);
## - F (real key event) still swings the chainsword after the axe and chainsaw are owned;
## - the V2 HUD WeaponList lists the owned weapons and highlights the held one.
## Screenshots right after the first hit of each weapon (hit stars last two frames): hit_<id>.png.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_arsenal_check.gd --resolution 1280x720 --label D39-ARSENAL-x

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const DESIGN_IDS: Array[String] = ["revolver", "dbs", "chaingun", "plasma", "rail", "rocket", "grenade", "chainsaw", "glock17", "ak74n", "mp133", "axe"]
## Pickup walk order (entrance -> relay) and firing distance per weapon.
const FIRE_DIST: Dictionary = {
	"glock17": 6.0, "axe": 1.6, "ak74n": 7.0, "mp133": 3.5, "revolver": 7.0, "dbs": 3.5,
	"chainsaw": 1.5, "chaingun": 7.0, "plasma": 7.0, "rail": 8.0, "rocket": 9.0, "grenade": 8.0,
	"bolter": 7.0, "chainsword": 1.6,
}
## Weapons whose shot should show two xenos in line (pierce).
const PIERCE: Array[String] = ["revolver", "rail"]
const KEYS: Array[int] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6]

var u: Object
var game: Node
var player: CharacterBody3D
var weapons: Node
var intent: Object
var level: Node3D
var fx: Node
var notices: Array[String] = []
var hits: Array = []
var kills: Array = []
var swings: Array[String] = []
var cues: int = 0
var explosions: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set("v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	await u.frames(20)
	level = game.get("level")
	player = game.get("player")
	weapons = player.get("weapons")
	intent = player.get("intent")
	fx = game.get_node("EffectsDirector")
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	u.check(String(level.get("level_id")) == "v2_hall", "V2 hall loaded")
	player.set(&"invulnerable", true)
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"hit_landed", func(info: Object) -> void: hits.append([String(info.get(&"weapon_id")), info.get(&"target"), Engine.get_physics_frames()]))
	bus.connect(&"enemy_killed", func(e: Node3D, info: Object) -> void: kills.append([String(info.get(&"weapon_id")) if info != null else "", e]))
	bus.connect(&"melee_swung", func(id: StringName) -> void: swings.append(String(id)))
	bus.connect(&"explosion", func(_p: Vector3, _r: float) -> void: explosions += 1)
	root.get_node("/root/GameState").connect(&"notice", func(_k: StringName, text: String) -> void: notices.append(text))
	var audio: Node = game.get_node_or_null("AudioDirector")
	if audio != null and audio.has_signal(&"cue_played"):
		audio.connect(&"cue_played", func(_id: StringName, _p: Vector3, _pos: bool) -> void: cues += 1)
	_park_opening_pack()
	await _check_layout()
	await _collect_all()
	await _check_switching()
	await _check_quick_melee()
	await _fire_all()
	await _check_hud()
	u.finish("V2_ARSENAL_RESULT")


## The feeding pack would wake and swarm the pads; park it in the closed evac alcove.
func _park_opening_pack() -> void:
	var i := 0
	for node in level.get_node("Enemies").get_children():
		if node is Node3D:
			(node as Node3D).global_position = Vector3(28.0 + float(i % 4) * 1.2, 0.05, 3.5 + float(i / 4) * 1.0)
			node.set_physics_process(false)
			node.set_process(false)
			i += 1


func _pads() -> Array[Node]:
	var result: Array[Node] = []
	var holder := level.get_node_or_null("Arsenal")
	if holder != null:
		for child in holder.get_children():
			if child.is_in_group(&"weapon_pickup"):
				result.append(child)
	return result


func _check_layout() -> void:
	var pads := _pads()
	u.data["pads"] = pads.size()
	u.check(pads.size() == 12, "12 weapon pickup pads in the hall")
	var ids: Array[String] = []
	for pad in pads:
		ids.append(String(pad.get(&"weapon_id")))
	var missing: Array[String] = []
	for id in DESIGN_IDS:
		if not ids.has(id):
			missing.append(id)
	u.data["pad_ids"] = ids
	u.check(missing.is_empty(), "pad ids cover the design list (missing %s)" % str(missing))
	var region := level.get_node("Generated/Navigation") as NavigationRegion3D
	var map: RID = region.get_navigation_map()
	# The map syncs on the physics step after the level enters the tree.
	await u.frames(2)
	var relay: Node3D = level.get_node("Mission").get("relay")
	var evac: Node3D = level.get_node("Evac")
	var spawn: Vector3 = (level.call(&"spawn_transform") as Transform3D).origin
	var relay_front: Vector3 = relay.global_position + Vector3(0, 0, 2.6)
	var evac_front: Vector3 = evac.global_position + Vector3(0, 0, 1.5)
	var to_relay := NavigationServer3D.map_get_path(map, spawn, relay_front, true)
	var to_evac := NavigationServer3D.map_get_path(map, spawn, evac_front, true)
	var flank_l := NavigationServer3D.map_get_path(map, (level.get_node("FlankLeft") as Node3D).global_position, relay_front, true)
	var flank_r := NavigationServer3D.map_get_path(map, (level.get_node("FlankRight") as Node3D).global_position, relay_front, true)
	var lengths := {}
	for entry in [["spawn_relay", to_relay, relay_front], ["spawn_evac", to_evac, evac_front], ["flank_left", flank_l, relay_front], ["flank_right", flank_r, relay_front]]:
		var path: PackedVector3Array = entry[1]
		var length := 0.0
		for k in range(1, path.size()):
			length += path[k].distance_to(path[k - 1])
		lengths[entry[0]] = snappedf(length, 0.01)
		var end_ok: bool = path.size() >= 2 and _flat(path[path.size() - 1]).distance_to(_flat(entry[2])) < 1.0
		u.check(end_ok, "navigation path %s is complete" % entry[0])
	u.data["nav_path_lengths"] = lengths
	var worst_path := INF
	var worst_relay := INF
	for pad in pads:
		var p: Vector3 = (pad as Node3D).global_position
		var closest := NavigationServer3D.map_get_closest_point(map, p)
		u.check(_flat(closest).distance_to(_flat(p)) < 0.6, "pad %s stands on the navigation mesh" % pad.get(&"weapon_id"))
		u.check(pad.find_children("*", "StaticBody3D", true, false).is_empty() and pad.find_children("*", "CharacterBody3D", true, false).is_empty(), "pad %s has no blocking body" % pad.get(&"weapon_id"))
		u.check(((pad as Area3D).collision_layer & 1) == 0 and ((pad as Area3D).collision_layer & 4) == 0, "pad %s trigger is not on the world / enemy layers" % pad.get(&"weapon_id"))
		worst_relay = minf(worst_relay, _flat(p).distance_to(_flat(relay.global_position)))
		for path: PackedVector3Array in [to_relay, to_evac, flank_l, flank_r]:
			worst_path = minf(worst_path, _distance_to_path(p, path))
	u.data["pad_min_relay_distance"] = snappedf(worst_relay, 0.01)
	u.data["pad_min_path_distance"] = snappedf(worst_path, 0.01)
	u.check(worst_relay > 6.5, "no pad inside the relay 6 m hold circle")
	u.check(worst_path > 1.2, "no pad on the spawn / evac / flank navigation paths")


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _distance_to_path(p: Vector3, path: PackedVector3Array) -> float:
	var best := INF
	for k in range(1, path.size()):
		var a := _flat(path[k - 1])
		var b := _flat(path[k])
		var q := _flat(p)
		var ab := b - a
		var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		best = minf(best, q.distance_to(a + ab * t))
	return best


func _collect_all() -> void:
	var order: Array[String] = ["glock17", "axe", "ak74n", "mp133", "revolver", "dbs", "chainsaw", "chaingun", "plasma", "rail", "rocket", "grenade"]
	var by_id := {}
	for pad in _pads():
		by_id[String(pad.get(&"weapon_id"))] = pad
	for id in order:
		var pad: Node3D = by_id.get(id)
		if pad == null:
			u.check(false, "pad %s exists" % id)
			continue
		var before: int = (weapons.get("owned") as Array).size()
		notices.clear()
		player.global_position = pad.global_position + Vector3(0, 0.05, 0)
		player.set(&"velocity", Vector3.ZERO)
		await u.frames(6)
		var after: int = (weapons.get("owned") as Array).size()
		u.check(after == before + 1 and bool(weapons.call(&"has_weapon", StringName(id))), "walking into the %s pad adds it to owned" % id)
		var shown := false
		for text in notices:
			if text.begins_with("获得新武器") or text.to_lower().contains("new weapon"):
				shown = true
		u.check(shown, "pickup notice shown for %s (%s)" % [id, str(notices)])
		u.check(not is_instance_valid(pad) or pad.is_queued_for_deletion(), "the %s pad is consumed" % id)
		if id == "glock17":
			await u.screenshot("pickup_glock17")
	var owned_ids: Array[String] = []
	for data in weapons.get("owned"):
		owned_ids.append(String(data.get("id")))
	u.data["owned"] = owned_ids
	u.check(owned_ids.size() == 14, "14 weapons owned (2 starting + 12 picked up)")
	u.data["reserve_after_pickups"] = str(weapons.get("reserve"))


func _key(keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode as Key
	ev.keycode = keycode as Key
	ev.pressed = true
	Input.parse_input_event(ev)
	await u.frames(1)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await u.frames(1)


func _wheel(button: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button as MouseButton
	ev.pressed = true
	ev.position = Vector2(640, 360)
	Input.parse_input_event(ev)
	await u.frames(1)
	var up := ev.duplicate() as InputEventMouseButton
	up.pressed = false
	Input.parse_input_event(up)
	await u.frames(1)


func _current_id() -> String:
	var c: Resource = weapons.get("current")
	return String(c.get("id")) if c != null else ""


## Number key path: press the weapon's slot key until it is held (Doom-style shared slots).
func _select_by_key(id: String) -> bool:
	var data: Resource = weapons.call(&"_owned_by_id", StringName(id))
	if data == null:
		return false
	var slot: int = int(data.get("slot"))
	for attempt in 4:
		if _current_id() == id:
			return true
		await _key(KEYS[slot - 1])
		await u.frames(16)
	return _current_id() == id


func _check_switching() -> void:
	player.call(&"set_input_owner", &"desktop")
	player.global_position = Vector3(30, 0.05, 30)
	await u.frames(4)
	var reached: Array[String] = []
	for data in weapons.get("owned"):
		var id := String(data.get("id"))
		if await _select_by_key(id):
			reached.append(id)
	u.data["key_reached"] = reached
	u.check(reached.size() == 14, "number keys reach every owned weapon (%d/14)" % reached.size())
	# Mouse wheel: the first click may only capture the pointer; then one notch per weapon.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var start := _current_id()
	await _wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await u.frames(16)
	if _current_id() == start:
		await _wheel(MOUSE_BUTTON_WHEEL_DOWN)
		await u.frames(16)
	var visited := {}
	visited[_current_id()] = true
	for i in 16:
		await _wheel(MOUSE_BUTTON_WHEEL_DOWN)
		await u.frames(16)
		visited[_current_id()] = true
	u.data["wheel_visited"] = visited.size()
	u.data["mouse_mode"] = Input.mouse_mode
	u.check(visited.size() == 14, "mouse wheel cycles through all 14 owned weapons (%d)" % visited.size())
	var before_up := _current_id()
	await _wheel(MOUSE_BUTTON_WHEEL_UP)
	await u.frames(16)
	u.check(_current_id() != before_up, "wheel up switches back")


func _check_quick_melee() -> void:
	await _select_by_key("glock17")
	swings.clear()
	await _key(KEY_F)
	await u.frames(50)
	u.data["f_swings"] = swings.duplicate()
	u.check(swings.size() >= 1 and swings[0] == "chainsword", "F swings the chainsword with the axe and chainsaw owned (%s)" % str(swings))
	u.check(_current_id() == "glock17", "after the F swing the held gun comes back")
	u.check(String((weapons.call(&"quick_melee_weapon") as Resource).get("id")) == "chainsword", "quick_melee_weapon() is the chainsword in V2")
	# Slot 1 by key still reaches the axe and the chainsaw (checked in _check_switching).
	player.call(&"set_input_owner", &"script")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _spawn_target(pos: Vector3) -> Node3D:
	var xeno := (load(XENO) as PackedScene).instantiate() as Node3D
	level.get_node("Enemies").add_child(xeno)
	xeno.global_position = pos
	xeno.set_physics_process(false)
	xeno.set_process(false)
	return xeno


func _aim_at(point: Vector3) -> void:
	var camera: Camera3D = player.get("camera")
	var dir: Vector3 = (point - camera.global_position).normalized()
	player.rotation.y = atan2(-dir.x, -dir.z)
	var pitch := clampf(asin(clampf(dir.y, -1.0, 1.0)), -1.4, 1.4)
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _fx_stats(path: String) -> Dictionary:
	var node: Node = fx.get_node_or_null(path)
	return node.call(&"stats") if node != null and node.has_method(&"stats") else {}


func _fire_all() -> void:
	var feedback: Node = game.get_node_or_null("FeedbackDirector")
	var results := {}
	var order: Array[String] = ["glock17", "axe", "ak74n", "mp133", "revolver", "dbs", "chainsaw", "chaingun", "plasma", "rail", "rocket", "grenade", "bolter"]
	for id in order:
		var origin := Vector3(30, 0.05, 33.0)
		player.global_position = origin
		player.set(&"velocity", Vector3.ZERO)
		player.rotation.y = 0.0
		await u.frames(2)
		var selected: bool = bool(weapons.call(&"select_weapon_id", StringName(id))) or _current_id() == id
		await u.frames(20)
		u.check(selected and _current_id() == id, "%s drawn" % id)
		var data: Resource = weapons.get("current")
		# Full magazine so every weapon gets a fair kill attempt (fixture; ammo rules are not tested here).
		if int(data.get("kind")) == 0:
			(weapons.get("magazine") as Dictionary)[StringName(id)] = int(data.get("magazine_size")) + (1 if bool(data.get("chamber")) else 0)
		var dist: float = float(FIRE_DIST.get(id, 6.0))
		var target := _spawn_target(origin + Vector3(0, -0.05, -dist))
		var second: Node3D = null
		if PIERCE.has(id):
			second = _spawn_target(origin + Vector3(0, -0.05, -dist - 2.0))
		await u.frames(3)
		var wfx0: Dictionary = _fx_stats("WeaponFX")
		var afx0: Dictionary = _fx_stats("ArsenalFX")
		var efx0: Dictionary = _fx_stats("ExplosionFX")
		var gfx0: Dictionary = _fx_stats("Gore")
		if feedback != null:
			feedback.set("last_hit_feel", {})
		var cues0 := cues
		var expl0 := explosions
		hits.clear()
		kills.clear()
		var gore_peak := 0
		var star_peak := 0
		var gib_peak := 0
		var shot_taken := false
		var killed := false
		var frames := 0
		var automatic: bool = bool(data.get("automatic")) or int(data.get("fire_mode")) == 2 or bool(data.get("continuous"))
		while frames < 360:
			_aim_at(target.call(&"aim_point") as Vector3 if is_instance_valid(target) else origin + Vector3(0, 1.2, -dist))
			var phase := frames % 8
			if automatic:
				intent.set(&"fire", true)
				if frames == 0:
					intent.set(&"fire_pressed", true)
			else:
				intent.set(&"fire", phase < 3)
				if phase == 0:
					intent.set(&"fire_pressed", true)
			await u.frames(1)
			frames += 1
			var g: Dictionary = _fx_stats("Gore")
			gore_peak = maxi(gore_peak, int(g.get("active_emitters", 0)))
			star_peak = maxi(star_peak, int(g.get("stars_active", 0)))
			gib_peak = maxi(gib_peak, int(g.get("gibs_in_use", 0)))
			if not shot_taken and not hits.is_empty():
				shot_taken = true
				await u.screenshot("hit_%s" % id)
				g = _fx_stats("Gore")
				star_peak = maxi(star_peak, int(g.get("stars_active", 0)))
			for k in kills:
				if k[1] == target:
					killed = true
			if killed and (second == null or not is_instance_valid(second) or not bool(second.call(&"is_alive")) or frames > 200):
				break
		intent.set(&"fire", false)
		if id in ["rocket", "grenade", "rail"]:
			await u.frames(3)
			await u.screenshot("after_%s" % id)
		for i in 40:
			await u.frames(1)
			var g2: Dictionary = _fx_stats("Gore")
			gore_peak = maxi(gore_peak, int(g2.get("active_emitters", 0)))
			gib_peak = maxi(gib_peak, int(g2.get("gibs_in_use", 0)))
		var wfx1: Dictionary = _fx_stats("WeaponFX")
		var afx1: Dictionary = _fx_stats("ArsenalFX")
		var efx1: Dictionary = _fx_stats("ExplosionFX")
		var hit_ids := {}
		var hit_targets := {}
		for h in hits:
			hit_ids[h[0]] = true
			hit_targets[h[1]] = true
		var feel: Dictionary = feedback.get("last_hit_feel") if feedback != null else {}
		var r := {
			"frames": frames, "hits": hits.size(), "hit_ids": hit_ids.keys(), "targets_hit": hit_targets.size(),
			"killed": killed, "fired_fx": int(wfx1.get("fired", 0)) - int(wfx0.get("fired", 0)),
			"surface_fx": int(wfx1.get("surface_hits", 0)) - int(wfx0.get("surface_hits", 0)),
			"beams": int(afx1.get("beams", 0)) - int(afx0.get("beams", 0)),
			"rings": int(afx1.get("rings", 0)) - int(afx0.get("rings", 0)),
			"sparks": int(afx1.get("sparks", 0)) - int(afx0.get("sparks", 0)),
			"explosion_fx": int(efx1.get("played", 0)) - int(efx0.get("played", 0)),
			"explosions": explosions - expl0, "gore_emitters_peak": gore_peak - int(gfx0.get("active_emitters", 0)),
			"stars_peak": star_peak, "gibs_peak": gib_peak, "feel": String(feel.get("weapon", "")), "cues": cues - cues0,
		}
		results[id] = r
		var expected_hit_id := "explosion" if id in ["rocket", "grenade"] else id
		u.check(hit_ids.has(expected_hit_id) or (id in ["rocket", "grenade"] and hit_ids.size() > 0), "%s: hit_landed on a xeno (%s)" % [id, str(hit_ids.keys())])
		u.check(killed, "%s: enemy_killed for the xeno" % id)
		u.check(r["cues"] > 0, "%s: audio cues played" % id)
		u.check(r["feel"] != "", "%s: feedback hit feel (hit-stop / kick) applied" % id)
		u.check(r["gore_emitters_peak"] > 0 or r["stars_peak"] > 0 or r["gibs_peak"] > 0, "%s: gore (blood / star / gibs) played" % id)
		if int(data.get("kind")) == 0:
			u.check(r["fired_fx"] > 0, "%s: WeaponFX muzzle effect played" % id)
		match id:
			"revolver", "rail", "glock17", "ak74n", "chaingun":
				u.check(r["beams"] > 0, "%s: ArsenalFX tracer / beam drawn" % id)
			"plasma":
				u.check(r["sparks"] > 0 and r["rings"] > 0, "plasma: ArsenalFX impact sparks + ring")
			"rocket", "grenade":
				u.check(r["explosion_fx"] > 0 and r["explosions"] > 0 and r["rings"] > 0, "%s: ExplosionFX fireball + ArsenalFX blast ring" % id)
			"chainsaw":
				u.check(r["sparks"] > 0, "chainsaw: ArsenalFX saw sparks")
		if PIERCE.has(id):
			u.check(int(r["targets_hit"]) >= 2, "%s: the shot pierces two xenos in line" % id)
		for node in [target, second]:
			if node != null and is_instance_valid(node) and bool(node.call(&"is_alive")):
				node.queue_free()
		await u.frames(50)
	u.data["fire_results"] = results


func _check_hud() -> void:
	var hud: Control = game.get_node("HudLayer/V2Hud")
	await _select_by_key_script("plasma")
	await u.frames(3)
	var entries: Array = hud.call(&"weapon_list_entries")
	var owned_ids: Array[String] = []
	for data in weapons.get("owned"):
		owned_ids.append(String(data.get("id")))
	u.data["hud_list"] = entries
	u.check(entries.size() == owned_ids.size() and str(entries) == str(owned_ids), "HUD WeaponList lists every owned weapon in slot order")
	u.check(String(hud.call(&"weapon_list_selected")) == "plasma", "HUD WeaponList highlights the held weapon")
	var rect: Rect2 = hud.call(&"region_rect", &"weapons")
	u.data["weapons_rect"] = str(rect)
	var ammo_rect: Rect2 = hud.call(&"region_rect", &"ammo")
	u.check(rect.size.x > 10.0 and rect.size.y > 10.0, "region_rect(&\"weapons\") is visible")
	u.check(rect.end.y <= ammo_rect.position.y + 1.0, "WeaponList sits above the ammo block")
	u.check(rect.end.y <= float(root.size.y) and rect.position.y >= 0.0, "WeaponList fits the screen")
	u.check(String(hud.call(&"ammo_text")).contains("/"), "ammo shows magazine / reserve of the held gun")
	await u.screenshot("hud_weapon_list")
	weapons.call(&"select_weapon_id", &"axe")
	await u.frames(20)
	var caption := String(hud.call(&"weapon_text"))
	u.data["axe_caption"] = caption
	var catalog: Script = load("res://addons/gamewave_sdk/platform/ui/localization/i18n.gd")
	var axe_name: String = catalog.text("weapon.axe.name", "Tactical Axe", {})
	u.check(caption.begins_with(axe_name), "a held melee weapon shows its own name (%s)" % caption)


func _select_by_key_script(id: String) -> void:
	weapons.call(&"select_weapon_id", StringName(id))
	await u.frames(20)
