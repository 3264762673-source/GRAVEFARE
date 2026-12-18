extends SceneTree
## V2-SPIKE probe: first chainsword kill -> bolter re-equip -> first bolter shot on a cold process,
## through the real entry (menu-time prewarm, Start mission, intro shot with its play-time prewarm).
## Stages are separated by idle frames so each first-use stall lands on its own frame: kill, the
## delayed blood decals (~0.1-0.3 s), the re-equip at swing end, then the first shot. Records dt and
## render time (frame_pre_draw -> frame_post_draw) per frame and attributes frames over 50 ms to the
## nearest preceding stage tag.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_spike_probe.gd --realtime --resolution 1280x720 --label V2-SPIKE-x [-- <variant args>]
## Variant args (any combination):
##   hold      hold the trigger through the swing (the perf bot's pattern: re-equip + shot share a frame)
##   nodecal   hide the blood decal MultiMesh (EffectsDirector/Gore/Decals)
##   nolight   hide the muzzle flash point lights (WeaponFX Flash*/Light)
##   noflash   hide the muzzle flash meshes (Core / Tongue), keep the light
##   nohole    hide the bullet hole MultiMesh (WeaponFX/BulletHoles)
##   noshell   hide the pooled shell casings (WeaponFX/Shell*)
##   nosmoke   hide the pooled muzzle smoke (WeaponFX/Smoke*) and impacts (WeaponFX/Impact*)
##   nopunch   hide the screen shot punch overlay (EffectsDirector/ShotPunch) and the HUD layer
##   firefirst fire one shot before the melee kill (first shot without a weapon switch)
##   nowarm    disable the intro prewarm (play-time and menu-time)
##   livehit   the first bolter shot hits a live xeno placed in front (the perf bot's case)
##   nohitflash disconnect the enemy hit-flash overlay (PlaceholderHitFx -> enemy.flash())
##   arsenal   D-39: after the intro, walk onto each of the 12 hall pickup pads in turn, draw the
##             weapon, then fire it at a live xeno until it dies (each stage separated by idle
##             frames); the summary lists every >50 ms frame with the stage before it

const Util = preload("res://tests/doom/check_util.gd")
const SPIKE_MS: float = 50.0

var u: Object
var args: PackedStringArray
var game: Node
var player: CharacterBody3D
var weapons: Node
var camera: Camera3D
var rows: Array = []
var _tags: PackedStringArray = PackedStringArray()
var _t0: int = 0
var _last: int = 0
var _t_proc: int = 0
var _t_pre: int = 0
var _t_post: int = 0
var _decals: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	args = OS.get_cmdline_user_args()
	u.data["args"] = str(args)
	u.data["window"] = str(root.size)
	await u.enter_main(false)
	game = u.game_root()
	# EffectsDirector persists across levels: watch its decal count from the menu on (prewarm).
	var fx_early: Node = game.get_node_or_null("EffectsDirector")
	_decals = fx_early.get_node_or_null("Gore/Decals") if fx_early != null else null
	var menus: Node = game.get_node("MenuLayer/Menus")
	if args.has("nowarm"):
		var menu_level: Node = game.get("level")
		var menu_intro: Node = menu_level.get_node_or_null("IntroShot") if menu_level != null else null
		if menu_intro != null:
			menu_intro.set("prewarm_enabled", false)
		game.get_node("World").child_entered_tree.connect(func(lvl: Node) -> void:
			var intro: Node = lvl.get_node_or_null("IntroShot")
			if intro != null:
				intro.set("prewarm_enabled", false))
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"weapon_fired", func(id: StringName, _m: Transform3D) -> void: _tag("fire_" + String(id)))
	bus.connect(&"melee_swung", func(id: StringName) -> void: _tag("swing_" + String(id)))
	bus.connect(&"enemy_killed", func(_e: Node3D, info: Object) -> void: _tag("kill_" + String(info.get(&"weapon_id")) if info != null else "kill"))
	bus.connect(&"weapon_switched", func(id: StringName) -> void: _tag("equip_" + String(id)))
	bus.connect(&"hit_landed", func(info: Object) -> void: _tag("hit_" + String(info.get(&"weapon_id")) if info != null else "hit"))
	process_frame.connect(func() -> void: _t_proc = Time.get_ticks_usec())
	RenderingServer.frame_pre_draw.connect(func() -> void: _t_pre = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void: _t_post = Time.get_ticks_usec())
	_t0 = Time.get_ticks_usec()
	_last = _t0
	# Menu: a player reads it for a couple of seconds (the menu-time prewarm runs here).
	_tag("menu")
	await _frames(120)
	_tag("start")
	menus.call(&"start_mission")
	await _frames(30)
	var waited := 0
	while bool(game.call(&"v2_intro_playing")) and waited < 900:
		await _frame()
		waited += 1
	_tag("intro_done")
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	player = game.get("player")
	weapons = player.get("weapons")
	camera = player.get("camera")
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	var level: Node = game.get("level")
	var intro_node: Node = level.get_node_or_null("IntroShot")
	u.data["prewarmed"] = str(intro_node.get("prewarmed")) if intro_node != null else "none"
	_apply_variants()
	await _frames(60)
	var intent: Object = player.get("intent")
	if args.has("arsenal"):
		await _arsenal_pass(intent, level)
		await _frames(60)
		_finish()
		return
	var mission: Node = level.get_node("Mission")
	var relay: Node3D = mission.get("relay")
	# Where the perf bot fights: just south of the relay, facing north.
	player.global_position = relay.global_position + Vector3(0, 0.05, 2.6)
	player.rotation.y = 0.0
	player.set(&"pitch", -0.15)
	_tag("at_relay")
	await _frames(60)
	var start_weapon: StringName = StringName(weapons.get("current").get("id"))
	u.data["start_weapon"] = String(start_weapon)
	if args.has("firefirst"):
		await _shoot(intent)
		await _frames(60)
	var xeno := _nearest_xeno()
	u.check(xeno != null, "a live xeno to kill")
	if xeno == null:
		_finish()
		return
	var front: Vector3 = player.global_position - player.global_basis.z * 1.5
	xeno.global_position = Vector3(front.x, player.global_position.y, front.z)
	await _frames(2)
	_aim_at(xeno)
	var hold := args.has("hold")
	_tag("melee_press")
	intent.set(&"melee", true)
	if hold:
		intent.set(&"fire", true)
	await _frame()
	intent.set(&"melee", false)
	var n := 0
	while (bool(weapons.get("swinging")) or StringName(weapons.get("current").get("id")) != start_weapon) and n < 240:
		if hold:
			intent.set(&"fire", true)
		await _frame()
		n += 1
	_tag("returned")
	if hold:
		await _frames(20)
		intent.set(&"fire", false)
	else:
		await _frames(45)
		if args.has("livehit"):
			var other := _nearest_xeno()
			if other != null:
				# Frozen by stopping its callbacks only: a PROCESS_MODE_DISABLED body leaves the
				# physics space and the shot would miss.
				other.set_physics_process(false)
				other.set_process(false)
				# Behind the player (south, toward the entrance): the relay stands right ahead.
				var behind: Vector3 = player.global_position + player.global_basis.z * 4.0
				other.global_position = Vector3(behind.x, player.global_position.y, behind.z)
				_tag("livehit_target")
				for k in 12:
					_aim_at(other)
					await _frame()
				_tag("fire_press")
				intent.set(&"fire", true)
				for k in 3:
					_aim_at(other)
					await _frame()
				intent.set(&"fire", false)
		else:
			await _shoot(intent)
	await _frames(90)
	_finish()


func _shoot(intent: Object) -> void:
	_tag("fire_press")
	intent.set(&"fire", true)
	await _frames(2)
	intent.set(&"fire", false)


## D-39 arsenal pass: pickup -> draw -> fire at a live xeno, for each pad from the entrance inward.
func _arsenal_pass(intent: Object, level: Node) -> void:
	# The feeding pack would wake and swarm the pads: park it in the closed evac alcove.
	var parked := 0
	for node in level.get_node("Enemies").get_children():
		if node is Node3D:
			(node as Node3D).global_position = Vector3(28.0 + float(parked % 4) * 1.2, 0.05, 3.5 + float(parked / 4))
			node.set_physics_process(false)
			node.set_process(false)
			parked += 1
	var xeno_scene: PackedScene = load("res://game/v2/enemies/Xeno.tscn") as PackedScene
	var dist := {"axe": 1.6, "chainsaw": 1.5, "mp133": 3.5, "dbs": 3.5, "rocket": 9.0, "grenade": 8.0, "rail": 8.0}
	var order: Array[String] = ["glock17", "axe", "ak74n", "mp133", "revolver", "dbs", "chainsaw", "chaingun", "plasma", "rail", "rocket", "grenade"]
	var pads := {}
	var holder: Node = level.get_node_or_null("Arsenal")
	if holder != null:
		for pad in holder.get_children():
			pads[String(pad.get(&"weapon_id"))] = pad
	var killed_ids: Array[String] = []
	var kill_seen := {"id": ""}
	var bus: Node = root.get_node("/root/CombatEvents")
	var on_kill := func(_e: Node3D, info: Object) -> void:
		if info != null:
			kill_seen["id"] = String(info.get(&"weapon_id"))
	bus.connect(&"enemy_killed", on_kill)
	for id in order:
		var pad: Node3D = pads.get(id)
		if pad == null or not is_instance_valid(pad):
			continue
		_tag("pickup_" + id)
		player.global_position = pad.global_position + Vector3(0, 0.05, 0)
		player.set(&"velocity", Vector3.ZERO)
		await _frames(40)
		var origin := Vector3(30, 0.05, 33.0)
		player.global_position = origin
		player.rotation.y = 0.0
		await _frames(20)
		_tag("draw_" + id)
		weapons.call(&"select_weapon_id", StringName(id))
		await _frames(45)
		var data: Resource = weapons.get("current")
		var d: float = float(dist.get(id, 7.0))
		var target := xeno_scene.instantiate() as Node3D
		level.get_node("Enemies").add_child(target)
		target.global_position = origin + Vector3(0, -0.05, -d)
		target.set_physics_process(false)
		target.set_process(false)
		_tag("target_" + id)
		for k in 30:
			_aim_at(target)
			await _frame()
		_tag("fire_press_" + id)
		kill_seen["id"] = ""
		var automatic: bool = data != null and (bool(data.get("automatic")) or int(data.get("fire_mode")) == 2 or bool(data.get("continuous")))
		var n := 0
		while n < 300 and is_instance_valid(target) and bool(target.call(&"is_alive")):
			_aim_at(target)
			if automatic:
				intent.set(&"fire", true)
			else:
				intent.set(&"fire", n % 8 < 3)
				if n % 8 == 0:
					intent.set(&"fire_pressed", true)
			await _frame()
			n += 1
		intent.set(&"fire", false)
		if kill_seen["id"] != "":
			killed_ids.append(id)
		# Delayed decals, gibs landing, corpse settle, explosion scorch.
		await _frames(90)
	bus.disconnect(&"enemy_killed", on_kill)
	u.data["arsenal_killed"] = killed_ids
	u.check(killed_ids.size() == order.size(), "arsenal: every picked-up weapon killed its xeno (%d/%d)" % [killed_ids.size(), order.size()])


func _apply_variants() -> void:
	var fx: Node = game.get_node_or_null("EffectsDirector")
	if args.has("nohitflash"):
		var placeholder: Node = game.get_node_or_null("PlaceholderHitFx")
		var bus: Node = root.get_node("/root/CombatEvents")
		if placeholder != null and bus.is_connected(&"hit_landed", Callable(placeholder, &"_on_hit")):
			bus.disconnect(&"hit_landed", Callable(placeholder, &"_on_hit"))
			u.data["hitflash_disconnected"] = true
	if args.has("nopunch"):
		for path in ["EffectsDirector/ShotPunch", "HudLayer"]:
			var layer: Node = game.get_node_or_null(path)
			if layer is CanvasLayer:
				(layer as CanvasLayer).visible = false
			elif layer is CanvasItem:
				(layer as CanvasItem).visible = false
	_decals = fx.get_node_or_null("Gore/Decals") if fx != null else null
	if args.has("nodecal") and _decals != null:
		(_decals as Node3D).visible = false
	var wfx: Node = fx.get_node_or_null("WeaponFX") if fx != null else null
	var flashes := 0
	if wfx != null:
		var hide_prefixes: Array[String] = []
		if args.has("nohole"):
			hide_prefixes.append("BulletHoles")
		if args.has("noshell"):
			hide_prefixes.append("Shell")
		if args.has("nosmoke"):
			hide_prefixes.append_array(["Smoke", "Impact"])
		for child in wfx.get_children():
			for prefix in hide_prefixes:
				if String(child.name).begins_with(prefix) and child is Node3D:
					# Shells / smoke toggle their own visibility: park them out of the world instead.
					(child as Node3D).set_meta(&"probe_hidden", true)
					if child is GeometryInstance3D:
						(child as GeometryInstance3D).layers = 0
					for gi in child.find_children("*", "GeometryInstance3D", true, false):
						(gi as GeometryInstance3D).layers = 0
			if not String(child.name).begins_with("Flash"):
				continue
			flashes += 1
			if args.has("nolight"):
				var light := child.get_node_or_null("Light") as Node3D
				if light != null:
					light.visible = false
			if args.has("noflash"):
				for part in ["Core", "Tongue"]:
					var mi := child.get_node_or_null(part) as Node3D
					if mi != null:
						mi.visible = false
	u.data["flash_pool"] = flashes


func _nearest_xeno() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e == null or not e.has_method(&"is_alive") or not bool(e.call(&"is_alive")):
			continue
		var d := e.global_position.distance_to(player.global_position)
		if d < best_d:
			best = e
			best_d = d
	return best


func _aim_at(target: Node3D) -> void:
	var eye: Vector3 = camera.global_position
	var dir: Vector3 = ((target.call(&"aim_point") as Vector3) - eye).normalized()
	player.rotation.y = atan2(-dir.x, -dir.z)
	var pitch := clampf(asin(clampf(dir.y, -1.0, 1.0)), -1.4, 1.4)
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _tag(label: String) -> void:
	_tags.append(label)


func _frames(count: int) -> void:
	for i in count:
		await _frame()


func _frame() -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var now := Time.get_ticks_usec()
	var decal_count := int(_decals.call(&"count")) if _decals != null and is_instance_valid(_decals) else -1
	rows.append({
		"t": float(now - _t0) / 1000000.0,
		"dt": float(now - _last) / 1000.0,
		"render": float(_t_post - _t_pre) / 1000.0 if _t_post > _t_pre else 0.0,
		"proc": float(_t_pre - _t_proc) / 1000.0 if _t_pre > _t_proc else 0.0,
		"decals": decal_count,
		"objs": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"tags": "|".join(_tags),
	})
	_tags = PackedStringArray()
	_last = now


func _finish() -> void:
	var csv := String(u.get("out_dir")).path_join("spike_probe.csv")
	var f := FileAccess.open(csv, FileAccess.WRITE)
	f.store_line("frame,t_s,dt_ms,render_ms,process_ms,decals,objects,tags")
	for i in rows.size():
		var r: Dictionary = rows[i]
		f.store_line("%d,%.4f,%.2f,%.2f,%.2f,%d,%d,%s" % [i, r["t"], r["dt"], r["render"], r["proc"], r["decals"], r["objs"], r["tags"]])
	f.close()
	# Attribute every slow frame after the intro to the latest stage tag and the decal count change.
	var after_intro := false
	var last_tag := ""
	var last_tag_frame := 0
	var prev_decals := 0
	var spikes: Array = []
	var stages: Dictionary = {}
	var max_decals_before_intro_done := 0
	for i in rows.size():
		var r: Dictionary = rows[i]
		var tags: String = r["tags"]
		if tags.contains("intro_done"):
			after_intro = true
		if not after_intro:
			max_decals_before_intro_done = maxi(max_decals_before_intro_done, int(r["decals"]))
		if not tags.is_empty():
			last_tag = tags
			last_tag_frame = i
			for tg in tags.split("|"):
				if not stages.has(tg):
					stages[tg] = snappedf(float(r["t"]), 0.001)
		var decals: int = int(r["decals"])
		if after_intro and float(r["dt"]) > SPIKE_MS:
			spikes.append({"frame": i, "t": snappedf(float(r["t"]), 0.001), "dt_ms": snappedf(float(r["dt"]), 0.1),
				"render_ms": snappedf(float(r["render"]), 0.1), "process_ms": snappedf(float(r["proc"]), 0.1),
				"after": last_tag, "frames_after": i - last_tag_frame, "decals_before": prev_decals, "decals": decals})
		prev_decals = decals
	u.data["csv"] = csv
	u.data["max_decals_during_prewarm"] = max_decals_before_intro_done
	u.data["stages"] = stages
	u.data["spikes"] = spikes
	u.data["spikes_over_50ms"] = spikes.size()
	print("V2_SPIKE_SPIKES ", JSON.stringify(spikes))
	if not args.has("arsenal"):
		u.check(stages.has("kill_chainsword"), "first kill is a chainsword kill")
		u.check(stages.has("fire_bolter"), "bolter fired after the kill")
	if args.has("livehit"):
		u.check(stages.has("hit_bolter"), "livehit: the first bolter shot hit the live xeno")
	u.check(rows.size() > 300, "sampled frames")
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_SPIKE_RESULT")
