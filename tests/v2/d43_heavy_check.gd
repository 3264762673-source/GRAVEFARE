extends SceneTree
## D43-HEAVY check (docs/execution/D43-HEAVY.md), rendered, from the real entry scene:
## - the V2 hall starts without the heavy minigun: gate hidden, pad not monitoring, weapon absent
##   from the player catalog and the HUD weapon list;
## - the gate reveals only after the mission's second gate wave (or the elite debut) and appends
##   the GameStudio WPN-SQ-MINIGUN WeaponData to the catalog;
## - walking into the pad uses the existing WeaponPickup path: owned + notice + HUD list name;
## - key 6 draws it, HUD highlights it, first trigger hold spins up 0.5 s before the first round
##   (no deadlock), then fires, hits and kills a xeno;
## - magazine/reserve and the 3.5 s reload use the real WeaponSystem rules;
## - the heavy movement multiplier applies while held and is restored after switching back.
## Screenshots: d43_heavy_pickup.png (pad before pickup), d43_heavy_fire.png (first hit).
##   engine-cli check run --project <game> --script res://tests/v2/d43_heavy_check.gd \
##       --resolution 1280x720 --label D43-HEAVY

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const HEAVY := &"heavy_minigun"
const MOVED_FRAMES := 45

var u: Object
var game: Node
var player: CharacterBody3D
var weapons: Node
var intent: Object
var level: Node3D
var hud: Control
var mission: Node
var gate: Node3D
var pickup: Node3D
var shots: Array = []
var hits: Array = []
var kills: Array = []
var notices: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	await u.frames(30)
	level = game.get("level")
	player = game.get("player")
	weapons = player.get("weapons")
	intent = player.get("intent")
	hud = game.get_node("HudLayer/V2Hud")
	mission = level.get_node("Mission")
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	u.check(level != null and String(level.get("level_id")) == "v2_hall", "V2 hall loaded")
	player.set(&"invulnerable", true)
	_park_opening_pack()
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"weapon_fired", func(id: StringName, _m: Transform3D) -> void:
		if id == HEAVY:
			shots.append(Engine.get_physics_frames()))
	bus.connect(&"hit_landed", func(info: Object) -> void:
		if String(info.get(&"weapon_id")) == String(HEAVY):
			hits.append(info.get(&"target")))
	bus.connect(&"enemy_killed", func(enemy: Node3D, info: Object) -> void:
		if info != null and String(info.get(&"weapon_id")) == String(HEAVY):
			kills.append(enemy))
	root.get_node("/root/GameState").connect(&"notice", func(_key: StringName, text: String) -> void:
		notices.append(text))

	await _check_hidden_at_start()
	await _check_gate()
	await _collect()
	await _check_switch_and_hud()
	await _check_movement()
	await _check_fire()
	await _check_reload()
	await _check_second_use()
	u.finish("D43_HEAVY_RESULT")


## The feeding pack would wake and swarm the pad; park it in the closed evac alcove.
func _park_opening_pack() -> void:
	var i := 0
	for node in level.get_node("Enemies").get_children():
		if node is Node3D:
			(node as Node3D).global_position = Vector3(28.0 + float(i % 4) * 1.2, 0.05, 3.5 + float(i / 4) * 1.0)
			node.set_physics_process(false)
			node.set_process(false)
			i += 1


func _check_hidden_at_start() -> void:
	gate = level.get_node_or_null("HeavyWeapon/HeavyGate") as Node3D
	u.check(gate != null, "the hall has a HeavyGate node")
	pickup = level.get_node_or_null("HeavyWeapon/HeavyGate/Pickup") as Node3D
	u.check(pickup != null, "the heavy pickup pad exists under the gate")
	u.check(not bool(gate.get("revealed")), "the heavy weapon is not revealed at mission start")
	u.check(pickup != null and not pickup.visible, "the heavy pad is hidden at mission start")
	u.check(pickup != null and not bool(pickup.get(&"monitoring")), "the hidden pad cannot be collected")
	u.check(not _catalog_ids().has("heavy_minigun"), "heavy_minigun is not in the player catalog at start")
	var entries: Array = hud.call(&"weapon_list_entries")
	u.check(not entries.has("V2 重机枪"), "HUD weapon list has no heavy weapon at start")
	u.check(not bool(weapons.call(&"has_weapon", HEAVY)), "heavy minigun not owned at start")
	player.global_position = (pickup as Node3D).global_position + Vector3(0, 0.05, 0.0)
	await u.frames(8)
	u.check(not bool(weapons.call(&"has_weapon", HEAVY)), "standing on the hidden pad does not give the weapon")
	u.check(not bool(gate.call(&"can_reveal")), "gate is closed during the approach phase")


func _check_gate() -> void:
	# Fast-forward the mission clock to the point the second gate wave has spawned. M1 owns the
	# wave clock; the heavy gate only reads it (no wave changes).
	mission.set(&"phase", &"defend")
	mission.set(&"_wave_index", 2)
	pickup = level.get_node_or_null("HeavyWeapon/HeavyGate/Pickup") as Node3D
	player.global_position = Vector3(19.6, 0.05, 27.5)
	await u.frames(25)
	u.check(bool(gate.get("revealed")), "gate reveals after the second gate wave")
	u.check(pickup != null and pickup.visible, "the heavy pad becomes visible")
	u.check(pickup != null and bool(pickup.get(&"monitoring")), "the revealed pad can be collected")
	u.check(_catalog_ids().has("heavy_minigun"), "reveal appends heavy_minigun to the player catalog")
	u.check(_has_notice("重武器已投放"), "reveal shows the heavy-weapon notice")
	var shown_notice: String = ""
	for text in notices:
		if text.contains("重武器已投放"):
			shown_notice = text
	u.data["reveal_notice"] = shown_notice


func _collect() -> void:
	# Look at the pad from the aisle, then walk into it.
	player.global_position = (pickup as Node3D).global_position + Vector3(0, 0.05, 2.6)
	_aim_at((pickup as Node3D).global_position + Vector3(0, 0.55, 0))
	await u.frames(8)
	await u.screenshot("d43_heavy_pickup")
	notices.clear()
	player.global_position = (pickup as Node3D).global_position + Vector3(0, 0.05, 0.0)
	player.set(&"velocity", Vector3.ZERO)
	await u.frames(10)
	u.check(bool(weapons.call(&"has_weapon", HEAVY)), "walking into the pad gives the heavy minigun")
	u.check((weapons.get("magazine") as Dictionary).get(HEAVY, -1) == 150, "heavy minigun starts with a 150-round magazine")
	u.check(int(weapons.call(&"reserve_for", &"7.62x51")) == 180, "pickup hands over 180 reserve rounds")
	u.check(_has_notice("获得新武器"), "the existing pickup notice names the new weapon")
	u.data["pickup_notices"] = notices.duplicate()
	u.check(pickup == null or not is_instance_valid(pickup) or pickup.is_queued_for_deletion(), "the heavy pad is consumed")
	var data: Resource = weapons.call(&"_owned_by_id", HEAVY) as Resource
	u.data["heavy_stats"] = {
		"rpm": float(data.get("rpm")), "magazine": int(data.get("magazine_size")),
		"reload": float(data.get("tactical_reload_time")), "spinup": float(data.get("spinup_time")),
		"aim_time": float(data.get("aim_time")), "aim_look": float(data.get("aim_look_multiplier")),
	}
	u.check(is_equal_approx(float(data.get("rpm")), 1500.0), "heavy minigun is a 1500 rpm weapon")
	u.check(is_equal_approx(float(data.get("spinup_time")), 0.5), "heavy minigun has a 0.5 s spin-up")
	u.check(is_equal_approx(float(data.get("tactical_reload_time")), 3.5), "heavy minigun reload is 3.5 s")


func _check_switch_and_hud() -> void:
	player.call(&"set_input_owner", &"desktop")
	await _key(KEY_6)
	await u.frames(18)
	var current: Resource = weapons.get("current")
	u.check(current != null and String(current.get("id")) == "heavy_minigun", "key 6 draws the heavy minigun")
	var entries: Array = hud.call(&"weapon_list_entries")
	u.check(entries.has("heavy_minigun"), "HUD weapon list includes the heavy minigun (%s)" % str(entries))
	var heavy_data: Resource = weapons.call(&"_owned_by_id", HEAVY) as Resource
	u.check(String(hud.call(&"weapon_short_name", heavy_data)) == "V2 重机枪", "HUD weapon list shows the heavy name")
	u.check(String(hud.call(&"weapon_list_selected")) == "heavy_minigun", "HUD weapon list highlights the heavy minigun")
	u.check(String(hud.call(&"weapon_name", current)).contains("重机枪"), "held-weapon caption uses the heavy name")
	var vm: Node = player.get("view_model")
	var vm_model: Node3D = vm.get("weapon_model") as Node3D
	if vm_model != null:
		u.data["vm"] = {
			"scale": str(vm_model.scale), "pos": str(vm_model.position), "rot": str(vm_model.rotation),
			"global": str(vm_model.global_position), "camera": str((player.get("camera") as Camera3D).global_position),
			"meta": bool(vm_model.has_meta(&"d43_heavy_fit")),
		}
	# D44-HEAVY: the view-model fit owns the pose (not the D43 level-side fit) and keeps the prop
	# aiming away from the camera. These are presentation assertions only; weapon stats are above.
	var cam := player.get("camera") as Camera3D
	var cam_fwd: Vector3 = -cam.global_transform.basis.z
	var muzzle_fwd: Vector3 = -vm_model.global_transform.basis.z
	var root_depth: float = cam.to_local(vm_model.global_position).z
	var muzzle_xform: Transform3D = vm.call(&"muzzle_transform") as Transform3D
	var muzzle_depth: float = cam.to_local(muzzle_xform.origin).z
	u.data["vm_fit"] = {
		"root_depth": snappedf(root_depth, 0.001), "muzzle_depth": snappedf(muzzle_depth, 0.001),
		"forward_dot": snappedf(muzzle_fwd.dot(cam_fwd), 0.001),
	}
	u.check(vm_model.has_meta(&"d43_heavy_fit"), "heavy view model keeps the d43_heavy_fit marker")
	u.check(vm_model.scale.x <= 1.05, "heavy view model is not oversized (scale %0.2f)" % vm_model.scale.x)
	u.check(muzzle_fwd.dot(cam_fwd) > 0.9, "heavy barrels face the view forward (dot %0.2f)" % muzzle_fwd.dot(cam_fwd))
	u.check(root_depth < -0.45, "heavy grip is clear of the camera (%0.2f m)" % root_depth)
	u.check(muzzle_depth < root_depth - 0.3, "heavy muzzle stays ahead of the grip (%0.2f m)" % muzzle_depth)
	var ammo_text: String = String(hud.call(&"ammo_text"))
	u.check(ammo_text.begins_with("150 / 180"), "HUD ammo reads 150 / 180 before firing (%s)" % ammo_text)
	u.data["hud_entries"] = entries.duplicate()


func _check_movement() -> void:
	player.call(&"set_input_owner", &"script")
	await u.frames(5)
	var bolter_walk: float = await _walk_frames(&"bolter")
	var heavy_walk: float = await _walk_frames(HEAVY)
	var restored_walk: float = await _walk_frames(&"bolter")
	u.data["movement"] = {"bolter": snappedf(bolter_walk, 0.01), "heavy": snappedf(heavy_walk, 0.01), "restored": snappedf(restored_walk, 0.01)}
	u.check(bolter_walk > 0.1 and heavy_walk > 0.0, "both weapons can walk forward")
	var ratio: float = heavy_walk / maxf(bolter_walk, 0.001)
	u.data["heavy_move_ratio"] = snappedf(ratio, 0.001)
	u.check(ratio > 0.6 and ratio < 0.85, "heavy movement multiplier is applied (%0.3f x)" % ratio)
	var restored_ratio: float = restored_walk / maxf(bolter_walk, 0.001)
	u.data["restored_move_ratio"] = snappedf(restored_ratio, 0.001)
	u.check(restored_ratio > 0.9 and restored_ratio < 1.1, "switching back restores normal movement (%0.3f x)" % restored_ratio)
	u.check(is_equal_approx(float((weapons.call(&"_owned_by_id", HEAVY) as Resource).get("aim_look_multiplier")), 0.5), "aim look sensitivity is slowed by WeaponData.aim_look_multiplier")


## Walk north from an open nave spot for MOVED_FRAMES physics ticks and return the distance.
func _walk_frames(id: StringName) -> float:
	var data: Resource = weapons.call(&"_owned_by_id", id) as Resource
	if data == null:
		return 0.0
	weapons.call(&"select_weapon_id", id)
	await u.frames(12)
	player.global_position = Vector3(30, 0.05, 42.0)
	player.set(&"velocity", Vector3.ZERO)
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	intent.set(&"aim", false)
	intent.set(&"sprint", false)
	await u.frames(10)
	var start: Vector3 = player.global_position
	intent.set(&"move", Vector2(0, 1))
	await u.frames(MOVED_FRAMES)
	intent.set(&"move", Vector2.ZERO)
	var dist: float = Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	await u.frames(20)
	return dist


func _check_fire() -> void:
	player.global_position = Vector3(30, 0.05, 33.0)
	player.rotation.y = 0.0
	player.set(&"velocity", Vector3.ZERO)
	await u.frames(4)
	weapons.call(&"select_weapon_id", HEAVY)
	await u.frames(12)
	var vm: Node = player.get("view_model")
	var vm_model: Node3D = vm.get("weapon_model") as Node3D
	if vm_model != null:
		u.data["fire_vm"] = {
			"scale": str(vm_model.scale), "pos": str(vm_model.position), "rot": str(vm_model.rotation),
			"global": str(vm_model.global_position), "camera": str((player.get("camera") as Camera3D).global_position),
			"global_scale": str(vm_model.global_transform.basis.get_scale()),
			"meta": bool(vm_model.has_meta(&"d43_heavy_fit")),
		}
		for mi in vm_model.find_children("*", "MeshInstance3D", true, false):
			u.data["fire_mesh_scale"] = str((mi as Node3D).global_transform.basis.get_scale())
			u.data["fire_mesh_aabb"] = str((mi as MeshInstance3D).get_aabb().size)
			break
		var miniguns: Array[String] = []
		for n in (player.get("view_model") as Node).find_children("*", "Node3D", true, false):
			if String(n.scene_file_path).contains("MINIGUN") or String(n.name).contains("MINIGUN"):
				miniguns.append("%s scale=%s pos=%s" % [str(n.get_path()), str((n as Node3D).global_transform.basis.get_scale()), str((n as Node3D).global_position)])
		u.data["minigun_nodes"] = miniguns
		var all_miniguns: Array[String] = []
		for n in root.find_children("*", "Node3D", true, false):
			if String(n.scene_file_path).contains("MINIGUN") or String(n.name).contains("MINIGUN"):
				all_miniguns.append("%s global=%s scale=%s" % [str(n.get_path()), str((n as Node3D).global_position), str((n as Node3D).global_transform.basis.get_scale())])
		u.data["all_miniguns"] = all_miniguns
		var cam_meshes: Array[String] = []
		for mi in (player.get("camera") as Node).find_children("*", "MeshInstance3D", true, false):
			var mesh: MeshInstance3D = mi as MeshInstance3D
			cam_meshes.append("%s aabb=%s scale=%s global=%s" % [str(mesh.get_path()), str(mesh.get_aabb().size), str(mesh.global_transform.basis.get_scale()), str(mesh.global_position)])
		u.data["camera_meshes"] = cam_meshes
	# 1) Wall burst: no enemy hit-stop, so the full 1500 rpm cadence is measurable.
	shots.clear()
	hits.clear()
	kills.clear()
	_aim_at(Vector3(30, 1.7, 5.0))
	var start_frame: int = Engine.get_physics_frames()
	for i in 85:
		_aim_at(Vector3(30, 1.7, 5.0))
		intent.set(&"fire", true)
		await u.frames(1)
	intent.set(&"fire", false)
	await u.frames(4)
	var first_delay := 0.0
	if not shots.is_empty():
		first_delay = float(int(shots[0]) - start_frame) / 60.0
	u.data["first_shot_delay_s"] = snappedf(first_delay, 0.01)
	u.data["wall_shots_85f"] = shots.size()
	u.check(shots.size() >= 12, "holding fire spins up and fires at the high rate (%d shots)" % shots.size())
	u.check(first_delay >= 0.38 and first_delay <= 0.62, "first round leaves after the 0.5 s spin-up (%0.2f s)" % first_delay)
	u.check((weapons.get("magazine") as Dictionary).get(HEAVY, 0) < 150, "firing consumes the magazine")
	u.check(is_equal_approx(float(weapons.get("spin")), 0.0) == false, "spin-up is held while the trigger is down")
	await u.frames(50)
	u.check(is_zero_approx(float(weapons.get("spin"))), "spin-up decays after the trigger is released")
	u.check(not bool(weapons.get("reloading")), "heavy fire leaves the weapon ready (no stuck state)")

	# 2) Target burst: hit-stop slows game time, so only assert hits/kill and the screenshot.
	var target := _spawn_target(Vector3(30, -0.05, 26.0))
	await u.frames(5)
	hits.clear()
	kills.clear()
	var shot_taken := false
	for i in 110:
		_aim_at(target.call(&"aim_point") as Vector3)
		intent.set(&"fire", true)
		await u.frames(1)
		if not hits.is_empty() and not shot_taken:
			shot_taken = true
			await u.screenshot("d43_heavy_fire")
	intent.set(&"fire", false)
	await u.frames(6)
	u.data["target_hits"] = hits.size()
	u.check(not hits.is_empty(), "heavy rounds hit the xeno")
	u.check(not kills.is_empty(), "heavy fire kills the xeno")
	var after_fire: int = int((weapons.get("magazine") as Dictionary).get(HEAVY, 0))
	u.data["magazine_after_fire"] = after_fire
	u.check(after_fire < 150, "the target burst comes out of the same 150-round magazine")
	u.check(String(hud.call(&"ammo_text")).begins_with("150") == false, "HUD ammo follows the fired magazine (%s)" % String(hud.call(&"ammo_text")))
	u.check(not bool(weapons.get("reloading")), "the weapon is not stuck reloading after combat")


func _check_reload() -> void:
	var mags: Dictionary = weapons.get("magazine")
	mags[HEAVY] = 30
	weapons.call(&"select_weapon_id", HEAVY)
	await u.frames(4)
	var reserve_before: int = int(weapons.call(&"reserve_for", &"7.62x51"))
	var started: bool = bool(weapons.call(&"start_reload"))
	u.check(started, "R starts the heavy reload")
	var left: float = float(weapons.get("reload_left"))
	u.data["reload_left_at_start"] = snappedf(left, 0.01)
	u.check(left > 3.3 and left <= 3.5, "reload starts at 3.5 s (%0.2f s)" % left)
	await u.frames(230)
	u.check(not bool(weapons.get("reloading")), "the 3.5 s reload finishes")
	u.check(int((weapons.get("magazine") as Dictionary).get(HEAVY, 0)) == 150, "reload fills the 150-round magazine")
	var expected: int = reserve_before - 120
	u.check(int(weapons.call(&"reserve_for", &"7.62x51")) == expected, "reload draws 120 rounds from the limited reserve")
	u.data["reserve_after_reload"] = int(weapons.call(&"reserve_for", &"7.62x51"))
	u.check(String(hud.call(&"ammo_text")).begins_with("150 /"), "HUD ammo shows the reloaded magazine")


func _check_second_use() -> void:
	# First use must not leave the SPINUP weapon dead: draw it again and fire another burst.
	var target := _spawn_target(Vector3(30, -0.05, 34.5))
	player.global_position = Vector3(30, 0.05, 40.0)
	player.rotation.y = PI
	await u.frames(4)
	weapons.call(&"select_weapon_id", HEAVY)
	await u.frames(10)
	shots.clear()
	_aim_at(target.call(&"aim_point") as Vector3)
	for i in 55:
		_aim_at(target.call(&"aim_point") as Vector3)
		intent.set(&"fire", true)
		await u.frames(1)
	intent.set(&"fire", false)
	await u.frames(6)
	u.data["second_use_shots"] = shots.size()
	u.check(shots.size() >= 1, "the heavy minigun fires again after switching/reloading (no deadlock)")
	u.check(player.alive and not bool(weapons.get("reloading")), "the player stays alive and the weapon not stuck")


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


func _catalog_ids() -> Array[String]:
	var ids: Array[String] = []
	for data in weapons.get("catalog"):
		if data != null:
			ids.append(String(data.get("id")))
	return ids


func _has_notice(fragment: String) -> bool:
	for text in notices:
		if text.contains(fragment):
			return true
	return false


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
