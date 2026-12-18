extends SceneTree
## Rendered first-person views of the M1 weapons (AC-06): AK-74N held and firing, MP-133 held
## and firing (pump), laser axe held and mid-swing during overclock. For AK and MP the frames after
## the shot also record the hit starburst (FX-01) and the ShotPunch screen layer (FXT-02), so the
## star and screen impact are verified on the real weapon paths.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_weapons_look.gd --label IMP-02 --resolution 1280x720 --timeout 240

const Util = preload("res://tests/doom/check_util.gd")

var hits: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("CombatEvents").hit_landed.connect(func(info: Object) -> void: hits.append(info))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var weapons: Node = player.get_node("Weapons")
	var intent: Object = player.get("intent")
	player.call(&"set_input_owner", &"script")
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"give_weapon", &"mp133")
	# Face south into the starting room and park the map enemies.
	var spawn: Transform3D = level.call(&"spawn_transform")
	player.global_position = spawn.origin
	player.rotation.y = PI
	player.set("pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		(e as Node3D).global_position = Vector3(80, 0, 80)
		(e as Node).set("target", null)
	await u.frames(5)
	var gore: Node = game.find_child("Gore", true, false)
	var punch: Node = game.find_child("ShotPunch", true, false)
	var punch_rect: ColorRect = punch.get_node("Effect") if punch != null else null

	# --- AK-74N hold + fire + hit star.
	weapons.call(&"select_slot", 4)
	await u.frames(25)
	u.data["ak_weapon"] = _weapon_now(weapons)
	u.data["ak_muzzle_screen"] = _muzzle_screen(player)
	await u.screenshot("ak74n_hold")
	var ak_target: Node3D = enemies[0]
	ak_target.global_position = player.global_position + Vector3(0, 0, 3.5)
	ak_target.rotation.y = 0.0
	_aim_at(player, ak_target.global_position + Vector3(0, 1.2, 0))
	await u.frames(4)
	hits.clear()
	intent.set(&"fire_pressed", true)
	await process_frame
	await physics_frame
	var ak_punch_now := punch_rect != null and punch_rect.visible
	await u.screenshot("ak74n_fire")
	var ak_stars := await _capture_frames(u, "ak74n_hit", 4, gore, punch_rect)
	u.data["ak_stars"] = ak_stars
	u.data["ak_hit"] = hits.size()
	var ak_punch_seen := ak_punch_now or _punch_visible(ak_stars)
	u.check(hits.size() >= 1, "AK shot hits the Scroller")
	u.check(ak_stars.filter(func(s: Array) -> bool: return int(s[2]) > 0).size() >= 1, "AK hit shows a starburst")
	u.check(ak_punch_seen, "AK shot drives the ShotPunch screen layer")
	intent.set(&"fire", false)
	await u.frames(40)
	# --- MP-133 hold + point-blank fire + hit star.
	weapons.call(&"select_slot", 3)
	await u.frames(25)
	u.data["mp_weapon"] = _weapon_now(weapons)
	u.data["mp_muzzle_screen"] = _muzzle_screen(player)
	await u.screenshot("mp133_hold")
	var mp_target: Node3D = enemies[1]
	mp_target.global_position = player.global_position + Vector3(0.2, 0, 2.0)
	mp_target.rotation.y = 0.0
	_aim_at(player, mp_target.global_position + Vector3(0, 1.2, 0))
	await u.frames(4)
	hits.clear()
	intent.set(&"fire_pressed", true)
	await process_frame
	await physics_frame
	var mp_punch_now := punch_rect != null and punch_rect.visible
	await u.screenshot("mp133_fire")
	var mp_stars := await _capture_frames(u, "mp133_hit", 4, gore, punch_rect)
	u.data["mp_stars"] = mp_stars
	u.data["mp_hit"] = hits.size()
	u.check(hits.size() >= 1, "MP-133 hits the Scroller")
	u.check(mp_stars.filter(func(s: Array) -> bool: return int(s[2]) > 0).size() >= 1, "MP-133 hit shows a starburst")
	u.check(mp_punch_now or _punch_visible(mp_stars), "MP-133 shot drives the ShotPunch screen layer")
	await u.frames(30)
	# --- Laser axe during overclock: held + mid-swing.
	player.set("overclock", float(player.get("balance").get("overclock_max")))
	player.call(&"start_overclock")
	await u.frames(20)
	u.data["laser_weapon"] = _weapon_now(weapons)
	u.data["laser_muzzle_screen"] = _muzzle_screen(player)
	await u.screenshot("laseraxe_hold")
	var arc: Array = []
	var forward := -player.global_basis.z
	var right := player.global_basis.x
	for i in 3:
		var e: Node3D = enemies[2 + i]
		var angle := deg_to_rad(-25.0 + i * 25.0)
		e.global_position = player.global_position + (forward * cos(angle) + right * sin(angle)) * 2.0
		e.rotation.y = 0.0
		arc.append(e)
	await u.frames(4)
	hits.clear()
	intent.set(&"fire_pressed", true)
	await physics_frame
	await process_frame
	await u.screenshot("laseraxe_swing")
	var swing_hits := 0
	var arc_hit := {}
	for f in 30:
		await physics_frame
		for h in hits:
			if h.get("weapon_id") == &"laser_axe":
				arc_hit[h.get("target")] = true
		swing_hits = hits.filter(func(h: Object) -> bool: return h.get("weapon_id") == &"laser_axe").size()
		if swing_hits >= 3:
			break
	u.data["laser_hits"] = swing_hits
	var all_arc := true
	for e in arc:
		all_arc = all_arc and arc_hit.has(e)
	u.check(swing_hits >= 3 and all_arc, "laser axe sweep hits the three Scrollers in the arc")
	await u.frames(20)
	player.set("overclock_remaining", 0.02)
	await u.frames(5)
	u.finish("M1_WEAPONS_LOOK_RESULT")


func _capture_frames(u: Object, prefix: String, count: int, gore: Node, punch: ColorRect) -> Array:
	var out: Array = []
	for i in count:
		await process_frame
		var stars := 0
		if gore != null:
			var pool := gore.find_child("Stars", true, false)
			if pool != null:
				for s in pool.get_children():
					if (s as Node3D).visible:
						stars += 1
		out.append([i, Engine.get_frames_drawn(), stars, punch != null and punch.visible])
		await u.screenshot("%s_f%02d" % [prefix, i])
	return out


func _punch_visible(frames: Array) -> bool:
	for f in frames:
		if bool(f[3]):
			return true
	return false


func _weapon_now(weapons: Node) -> String:
	var data: Resource = weapons.get("current")
	return String(data.get("id")) if data != null else ""


func _muzzle_screen(player: Node3D) -> Array:
	var cam: Camera3D = player.get_node("Head/Camera")
	var vm: Node3D = player.get_node("Head/Camera/ViewModel")
	var muzzle: Vector3 = (vm.call(&"muzzle_transform") as Transform3D).origin
	return [cam.unproject_position(muzzle), cam.is_position_behind(muzzle)]


func _aim_at(p: Node3D, point: Vector3) -> void:
	var eye: Vector3 = p.call(&"eye_position")
	var to := point - eye
	p.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	p.set("pitch", pitch)
	(p.get_node("Head") as Node3D).rotation.x = pitch
