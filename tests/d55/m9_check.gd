extends SceneTree
## Fixture uses synthetic CombatRules hits and explicit death/retry; movement uses
## the real player and level collision. The independent pilot uses only PlayerIntent.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d55/m9_broodheart/D55Broodheart.tscn"
var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var mission: Node
var intent: Object
var points: Array[String] = []
var completion: Array[Dictionary] = []
var route: Array[String] = []
var pilot: bool = false
var view_light_bound: int = 0
var node_hits: Dictionary = {}
var hits_by_weapon: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	pilot = "mode=pilot" in OS.get_cmdline_user_args() or "--mode=pilot" in OS.get_cmdline_user_args()
	print("D55_M9_MODE ", "pilot" if pilot else "fixture")
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var t := Time.get_ticks_usec()
	var scene := load(SCENE) as PackedScene
	var loaded := Time.get_ticks_usec()
	game.call(&"start_level", scene, false)
	var entered := Time.get_ticks_usec()
	level = game.get("level")
	player = game.get("player")
	mission = level.get_node("Mission")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	mission.connect("completed", func(s: Dictionary) -> void: completion.append(s.duplicate()))
	mission.connect("checkpoint_reached", func(id: StringName) -> void: points.append(String(id)))
	root.get_node("CombatEvents").connect("hit_landed", _record_hit)
	root.get_node("CombatEvents").connect("surface_hit", _record_surface)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		u.data["load_to_first_draw_ms"] = snappedf((Time.get_ticks_usec() - t) / 1000.0, 0.1)
		u.data["packed_scene_load_ms"] = snappedf((loaded-t)/1000.0, 0.1)
		u.data["start_level_sync_ms"] = snappedf((entered-loaded)/1000.0, 0.1)
	await u.frames(24)
	u.check(level.get("chapter") == 4 and level.get("level_id") == &"d55_broodheart", "GameRoot M9 entry")
	u.check(_phase() == "outer" and _target() == level.get_node("Markers/Outer"), "outer objective targets west lane")
	await u.screenshot("entry")
	await _course()
	u.data["checkpoints"] = points
	u.data["completion"] = completion
	u.data["route"] = route
	u.data["positional_lights_upper_bound_samples"] = view_light_bound
	u.data["mode"] = "pilot" if pilot else "fixture"
	u.data["enemy_hits_by_weapon"] = hits_by_weapon
	u.data["organ_hits_by_weapon"] = node_hits
	u.data["last_phase"] = _phase()
	u.data["last_position"] = str(player.global_position)
	u.data["player_health"] = player.get("health")
	u.finish("D55_M9_PILOT" if pilot else "D55_M9_FIXTURE")


func _course() -> void:
	if not pilot:
		# Negative case: even entering the physical trigger early cannot finish the mission.
		var spawn := player.global_transform
		player.global_position = level.get_node("Markers/Evac").global_position
		await u.frames(4)
		u.check(completion.is_empty() and not _open("Evac"), "early trigger entry and physical gate sealed")
		player.global_transform = spawn
		await u.frames(4)
	if not await _path([Vector2(-4,16), Vector2(-10,16), Vector2(-17,16)]): return
	if not await _fight("outer", 4): return
	u.check(_open("Crossing") and not _open("Shortcut"), "outer clear opens cross passage only")
	if not pilot: await _retry("A")
	if not await _path([Vector2(-20,-4)] if not pilot else [Vector2(-20,14), Vector2(-20,2), Vector2(-20,-4)]): return
	if not await _path([Vector2(20,-4), Vector2(20,3)]): return
	if pilot and not await _path([Vector2(22,6), Vector2(22,11)]): return
	if not await _fight("inner", 7): return
	u.check(_phase() == "rejoin" and _open("Shortcut") and not _open("Choir"), "inner clear opens shortcut, not chamber")
	if not await _path([Vector2(21,12.8), Vector2(21,15), Vector2(3,15)]): return
	u.check(_phase() == "node1" and _open("Choir"), "physical rejoin opens chamber and checkpoint B")
	if not pilot: await _retry("B")
	if not await _path([Vector2(0,12), Vector2(0,-13), Vector2(-12,-13)]): return
	for i in 3:
		var node: Node3D = level.get_node("Organs/N%d" % (i+1))
		u.check(_target() == node and node.get("exposed") and not node.get("spent"), "ordered live organ %d" % (i+1))
		if not pilot:
			var other := level.get_node("Organs/N%d" % ((i+1)%3+1))
			var hp: float = other.get("health")
			_hit(other, 400.0)
			u.check(is_equal_approx(other.get("health"), hp), "shielded/spent organ ignores damage")
			_hit(node, 5.0)
			u.check(node.get("health") > 0.0 and node.get("health") < node.get("capacity"), "partial damage persists")
			_hit(node, 400.0)
		else:
			intent.set("weapon_slot", 3 if i == 0 else 2)
			await u.frames(20)
			if not await _shoot_node(node): return
		u.check(node.get("spent") and not node.visible and node.get("collision_layer") == 0, "spent organ extinguishes and clears collision")
		u.check(not _open("WestLane") and _open("EastLane") == (i >= 1), "phase geometry matches organ %d" % (i+1))
		if not pilot:
			_hit(node, 400.0)
			await _retry("node%d" % (i+1))
			u.check(mission.get("nodes_broken") == i+1 and node.get("spent"), "retry preserves destroyed organ")
		if i == 0:
			if not await _path([Vector2(-12,-12), Vector2(-4,-12), Vector2(-4,-30), Vector2(0,-29)]): return
		if i == 1:
			if not await _path([Vector2(3,-30), Vector2(13,-30), Vector2(13,-26)]): return
	u.check(_open("Vault") and not _open("Evac"), "guard vault opens; evac still gated")
	await u.screenshot("guardian")
	if not await _fight("guardian", 8): return
	u.check(not level.get_node("Core/Pulse").visible and not level.get_node("Core/Glow").visible and _open("Evac"), "normal guardian death extinguishes core and releases exit")
	if not pilot: await _retry("guardian")
	await u.screenshot("extinguished")
	if not await _path([Vector2(9.5,-32), Vector2(9.5,-40)]): return
	u.check(completion.size() == 1 and _phase() == "done", "player entered real evacuation volume exactly once")
	if not pilot:
		level.get_node("Triggers/Evac").emit_signal("body_entered", player)
		u.check(completion.size() == 1 and not mission.call("has_checkpoint"), "completed run rejects duplicate exit and retry")
	u.check(points == ["A","B","node1","node2","node3","guardian"], "ordered checkpoints, no duplicate rewards")
	u.check(view_light_bound <= 32, "upper bound on enabled level positional lights <= 32")
	if pilot:
		u.check(hits_by_weapon.has("bolter") or node_hits.has("bolter"), "ordinary gun hit confirmed")
		u.check(hits_by_weapon.has("mp133") or node_hits.has("mp133"), "optional shotgun hit confirmed")


func _retry(id: String) -> void:
	var kills: int = mission.get("stats")["kills"]
	var events := points.size()
	var phase := _phase()
	player.call("take_damage", 9999.0, player.global_position, &"fixture")
	u.check(not player.get("alive"), "death at %s" % id)
	game.call("continue_from_checkpoint")
	await u.frames(4)
	u.check(player.get("alive") and game.get("last_checkpoint") == StringName(id) and _phase() == phase, "GameRoot restored %s" % id)
	u.check(mission.get("stats")["kills"] == kills and events == points.size(), "no replay of kills/checkpoints at %s" % id)
	for enemy in level.get_node("Encounter").get_children():
		u.check(not mission.get("defeated").has(enemy.get_meta("m9_slot")), "cleared encounter did not repopulate")


func _path(stops: Array) -> bool:
	for point: Vector2 in stops:
		var destination := Vector3(point.x,0,point.y)
		var ok := false
		for frame in 650:
			var delta := destination - player.global_position
			delta.y = 0
			if delta.length() <= 0.55 or not completion.is_empty():
				ok = true
				break
			if not player.get("alive"): break
			var dir := Basis(Vector3.UP, player.rotation.y).inverse() * delta.normalized()
			intent.set("move",Vector2(dir.x,-dir.z))
			intent.set("sprint",true)
			if pilot: _aim(destination + Vector3.UP * 1.4, false)
			await physics_frame
		intent.call("clear")
		u.check(ok, "walk to %s from actual %s" % [point, player.global_position])
		if not ok: return false
		route.append(str(point))
		await u.frames(3)
	return true


func _fight(wave: String, cumulative_kills: int) -> bool:
	var touched := {}
	for frame in 3600:
		if _phase() != wave or not player.get("alive"): break
		var live: Array = mission.call("_live")
		if frame % 30 == 0: _sample_lights()
		if not live.is_empty():
			var enemy: Node3D = live[0]
			for candidate: Node3D in live:
				if candidate.global_position.distance_to(player.global_position) < enemy.global_position.distance_to(player.global_position):
					enemy = candidate
			touched[enemy.get_meta("m9_slot")] = true
			if pilot:
				_aim(enemy.call("aim_point"), true)
				var weapons: Node = player.get("weapons")
				var cur: Resource = weapons.get("current")
				if cur != null and int(weapons.get("magazine").get(cur.get("id"),0)) == 0:
					intent.set("reload",true)
				if frame % 180 == 0:
					print("M9_ENGAGE ", wave, " target=", enemy.name, " hp=", enemy.get("health"), " player=", player.get("health"), " pos=", player.global_position, " weapon=", cur.get("id"))
			else: _hit(enemy, float(enemy.get("health")) + 1000)
		await physics_frame
	intent.call("clear")
	u.data[wave+"_engaged"] = touched.keys()
	var ok: bool = _phase() != wave and mission.get("stats")["kills"] == cumulative_kills
	u.check(ok, "clear %s through enemy combat (%d cumulative kills)" % [wave, cumulative_kills])
	return ok


func _hit(target: Node3D, damage: float) -> void:
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set("target", target)
	info.set("attacker", player)
	info.set("damage", damage)
	info.set("position", target.global_position)
	info.set("weapon_id", &"fixture")
	(load("res://game/core/combat_rules.gd") as Script).call("resolve", info)


func _aim(point: Vector3, fire: bool) -> void:
	var offset := point - (player.get_node("Head/Camera") as Camera3D).global_position
	var yaw := wrapf(atan2(-offset.x,-offset.z) - player.rotation.y, -PI, PI)
	var pitch: float = atan2(offset.y, Vector2(offset.x,offset.z).length()) - float(player.get("pitch"))
	intent.set("look", Vector2(-clampf(yaw,-0.09,0.09),-clampf(pitch,-0.08,0.08)))
	var aligned := fire and absf(yaw) < 0.12 and absf(pitch) < 0.12
	intent.set("aim", fire)
	intent.set("fire", aligned)
	intent.set("fire_pressed", aligned)


func _shoot_node(node: Node3D) -> bool:
	for frame in 520:
		if node.get("spent") or not player.get("alive"): break
		_aim(node.global_position, true)
		await physics_frame
	intent.call("clear")
	u.check(node.get("spent"), "real weapon broke %s" % node.name)
	return node.get("spent")


func _phase() -> String:
	return String(mission.get("phase"))


func _target() -> Node:
	return mission.call("objective_info").get("target")


func _open(id: String) -> bool:
	var gate: StaticBody3D = level.get_node("Gates/" + id)
	return gate.collision_layer == 0 and not gate.visible


func _record_hit(info: Object) -> void:
	if info.get("attacker") == player:
		var weapon := String(info.get("weapon_id"))
		hits_by_weapon[weapon] = int(hits_by_weapon.get(weapon, 0)) + 1


func _record_surface(_pos: Vector3, _normal: Vector3, weapon: StringName, target: Node3D) -> void:
	if is_instance_valid(target) and target.get_parent() == level.get_node("Organs"):
		node_hits[String(weapon)] = int(node_hits.get(String(weapon), 0)) + 1


func _sample_lights() -> void:
	var count := 0
	for light in level.find_children("*","Light3D",true,false):
		if not light is DirectionalLight3D and light.is_visible_in_tree(): count += 1
	view_light_bound = maxi(view_light_bound, count)
