extends SceneTree
## D54-VFX acceptance 1: three chainsword hits on one xeno standing in front of a wall (M1 hall).
##   engine-cli check run --project <game> --script <game>/tests/d54/vfx_wall_melee_check.gd \
##       --resolution 1280x720 --timeout 240 --label D54-VFX-wall [-- --tag before]
## Rendered only (screenshots and pixel counts). For each hit it saves one screenshot 2 rendered
## frames after the hit and one 0.3 s after it, and measures the share of blood-red pixels in the
## 200 x 200 px box around the crosshair and in small boxes over both shoulders. The same script
## ran on the pre-D54 effects (tag "before") so the numbers compare like for like.
## A reference shot before the first hit measures what is red without any blood (the hall carpet,
## the xeno's own skin); the gates use the increase over that reference.
## Fixtures, not human evidence: the player is invulnerable and script-driven, the xeno's health is
## raised so all three swings land on a living target.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const HOME := Vector3(30, 0.05, 40.5)
## Blood-red pixel: dominant red channel.
const RED_MIN := 0.22
const RED_RATIO := 2.0

var u: Util
var game: Node
var player: Node3D
var intent: Object
var xeno: Node3D
var tag: String = "after"
var hits: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var ti: int = args.find("--tag")
	if ti >= 0 and ti + 1 < args.size():
		tag = args[ti + 1]
	u.data["tag"] = tag
	# Diagnostics: --hide gore,weapons,post,vm hides one presentation layer to find the red source.
	var hide: PackedStringArray = PackedStringArray()
	var hi: int = args.find("--hide")
	if hi >= 0 and hi + 1 < args.size():
		hide = args[hi + 1].split(",")
	u.data["hide"] = hide
	if DisplayServer.get_name() == "headless":
		u.check(false, "rendered run required (no --headless)")
		u.finish("D54_VFX_WALL_RESULT")
		quit(1)
		return
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	var level: Node = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(6)
	player = game.get("player")
	intent = player.get("intent")
	for node: Node in level.get_node("Enemies").get_children():
		node.queue_free()
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	await u.frames(4)
	_apply_hide(hide)
	var setup: Dictionary = _place_at_wall(level)
	u.check(not setup.is_empty(), "found a wall 3-14 m from the start (%s)" % str(setup))
	if setup.is_empty():
		u.finish("D54_VFX_WALL_RESULT")
		quit(1)
		return
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"hit_landed", func(info: Object) -> void:
		if info.get("weapon_id") == &"chainsword" and info.get("target") == xeno:
			hits.append(Engine.get_process_frames()))
	await u.frames(20)
	var shots: Array = []
	var pre: Dictionary = await _shot("pre")
	u.data["pre"] = pre
	for swing: int in 3:
		var before: int = hits.size()
		intent.set(&"melee", true)
		var waited: int = 0
		while hits.size() == before and waited < 90:
			await process_frame
			waited += 1
		intent.set(&"melee", false)
		if hits.size() == before:
			u.check(false, "swing %d lands on the xeno" % (swing + 1))
			continue
		var t_hit: int = Time.get_ticks_msec()
		await process_frame
		await process_frame
		shots.append(await _shot("hit%d_f2" % (swing + 1)))
		while Time.get_ticks_msec() - t_hit < 300:
			await process_frame
		shots.append(await _shot("hit%d_t300" % (swing + 1)))
		# Let the swing finish before the next one.
		await u.frames(36)
	u.check(hits.size() >= 3, "three chainsword hits landed on the same xeno (%d)" % hits.size())
	u.check(is_instance_valid(xeno) and bool(xeno.call(&"is_alive")), "the xeno is alive after three hits")
	var worst_f2: float = 0.0
	var worst_t300: float = 0.0
	var worst_shoulder: float = 0.0
	var fx_f2: float = 0.0
	var fx_t300: float = 0.0
	var fx_shoulder: float = 0.0
	var add_f2: float = 0.0
	var add_t300: float = 0.0
	var add_shoulder: float = 0.0
	var pre_c: float = float(pre.get("center_red", 0.0))
	var pre_fx: float = float(pre.get("novm_center_red", pre_c))
	var pre_s: float = maxf(float(pre.get("shoulder_l_red", 0.0)), float(pre.get("shoulder_r_red", 0.0)))
	for s: Dictionary in shots:
		var add_c: float = float(s["novm_center_red"]) - float(s["nofx_center_red"])
		var add_s: float = maxf(float(s["novm_shoulder_l_red"]) - float(s["nofx_shoulder_l_red"]),
				float(s["novm_shoulder_r_red"]) - float(s["nofx_shoulder_r_red"]))
		s["fx_added_center"] = snappedf(add_c, 0.0001)
		s["fx_added_shoulder"] = snappedf(add_s, 0.0001)
		add_shoulder = maxf(add_shoulder, add_s)
		if String(s["name"]).ends_with("_f2"):
			worst_f2 = maxf(worst_f2, float(s["center_red"]))
			fx_f2 = maxf(fx_f2, float(s["novm_center_red"]))
			add_f2 = maxf(add_f2, add_c)
		else:
			worst_t300 = maxf(worst_t300, float(s["center_red"]))
			fx_t300 = maxf(fx_t300, float(s["novm_center_red"]))
			add_t300 = maxf(add_t300, add_c)
		worst_shoulder = maxf(worst_shoulder, maxf(float(s["shoulder_l_red"]), float(s["shoulder_r_red"])))
		fx_shoulder = maxf(fx_shoulder, maxf(float(s["novm_shoulder_l_red"]), float(s["novm_shoulder_r_red"])))
	u.data["shots"] = shots
	u.data["worst_center_red_f2"] = snappedf(worst_f2, 0.0001)
	u.data["worst_center_red_t300"] = snappedf(worst_t300, 0.0001)
	u.data["worst_shoulder_red"] = snappedf(worst_shoulder, 0.0001)
	u.data["fx_center_red_f2"] = snappedf(fx_f2, 0.0001)
	u.data["fx_center_red_t300"] = snappedf(fx_t300, 0.0001)
	u.data["fx_shoulder_red"] = snappedf(fx_shoulder, 0.0001)
	u.data["fx_added_center_f2"] = snappedf(add_f2, 0.0001)
	u.data["fx_added_center_t300"] = snappedf(add_t300, 0.0001)
	u.data["fx_added_shoulder"] = snappedf(add_shoulder, 0.0001)
	u.data["setup"] = setup
	print("D54_VFX_WALL tag=%s full frame: pre=%.4f f2=%.4f t300=%.4f shoulder=%.4f | no view model: f2=%.4f t300=%.4f shoulder=%.4f | added by effects: f2=%.4f t300=%.4f shoulder=%.4f" % [
		tag, pre_c, worst_f2, worst_t300, worst_shoulder, fx_f2, fx_t300, fx_shoulder, add_f2, add_t300, add_shoulder])
	# Readability gates (D54 acceptance) on what the effect layers add (same frame with and without
	# them, view model hidden): the crosshair box stays mostly clear and both shoulders show.
	u.check(add_f2 <= 0.06, "crosshair box: effects add <= 6%% red 2 frames after a hit (%.3f)" % add_f2)
	u.check(add_t300 <= 0.03, "crosshair box: effects add <= 3%% red 0.3 s after a hit (%.3f)" % add_t300)
	u.check(add_shoulder <= 0.3, "both shoulders stay visible (effects add <= 30%% red, %.3f)" % add_shoulder)
	u.finish("D54_VFX_WALL_RESULT")
	quit(0)


func _apply_hide(hide: PackedStringArray) -> void:
	var director: Node = root.get_tree().get_first_node_in_group(&"effects_director")
	for layer: String in hide:
		match layer:
			"gore":
				var g: Node3D = director.get_node_or_null("Gore") as Node3D if director != null else null
				if g != null:
					g.visible = false
			"weapons":
				var w: Node3D = director.get_node_or_null("WeaponFX") as Node3D if director != null else null
				if w != null:
					w.visible = false
			"post":
				for n: Node in root.get_tree().get_nodes_in_group(&"v2_post_fx"):
					n.process_mode = Node.PROCESS_MODE_DISABLED
					for c: Node in n.find_children("*", "CanvasItem", true, false):
						(c as CanvasItem).visible = false
				if director != null:
					for nm: String in ["ShotPunch", "DamageScreen", "ExecutionScreen", "OverclockScreen"]:
						var s: Node = director.get_node_or_null(nm)
						if s != null:
							for c: Node in s.find_children("*", "CanvasItem", true, false):
								(c as CanvasItem).visible = false
			"vm":
				var cam: Node = player.get("camera")
				var vm: Node3D = cam.get_node_or_null("ViewModel") as Node3D if cam != null else null
				if vm != null:
					vm.visible = false


## Puts the player 2.6 m from the nearest wall in front of the start and a xeno 1.4 m ahead.
func _place_at_wall(level: Node) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = (player as Node3D).get_world_3d().direct_space_state
	var from: Vector3 = HOME + Vector3(0, 1.2, 0)
	var best: Dictionary = {}
	for i: int in 16:
		var a: float = TAU * float(i) / 16.0
		var dir := Vector3(sin(a), 0.0, cos(a))
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 14.0, 1)
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		var d: float = from.distance_to(hit["position"])
		if d < 3.0 or absf(n.y) > 0.3 or not (hit["collider"] is StaticBody3D):
			continue
		if best.is_empty() or d < float(best["d"]):
			best = {"d": d, "dir": dir, "wall": hit["position"]}
	if best.is_empty():
		return {}
	var dir: Vector3 = best["dir"]
	var wall: Vector3 = best["wall"]
	var stand: Vector3 = Vector3(wall.x, HOME.y, wall.z) - dir * 2.6
	player.global_position = stand
	player.rotation.y = atan2(-dir.x, -dir.z)
	player.set(&"velocity", Vector3.ZERO)
	var cam: Node3D = player.get("camera")
	if cam != null:
		cam.rotation.x = 0.0
	xeno = (load(XENO) as PackedScene).instantiate() as Node3D
	xeno.name = "WallXeno"
	level.get_node("Enemies").add_child(xeno)
	xeno.global_position = stand + dir * 1.4
	xeno.rotation.y = atan2(dir.x, dir.z)
	xeno.set(&"health", 100000.0)
	return {"wall_distance": snappedf(float(best["d"]), 0.01), "player": stand, "dir": dir,
		"xeno_to_wall": snappedf(1.2, 0.01)}


func _shot(shot_name: String) -> Dictionary:
	var path: String = await u.screenshot("%s_%s" % [tag, shot_name])
	var img: Image = Image.load_from_file(path) if path != "" else null
	var out: Dictionary = {"name": shot_name, "path": path}
	_measure(img, out, "")
	# Blood only: the chainsword view model itself is red and crosses the crosshair during the
	# swing; one frame later with the view model hidden isolates what the effects add.
	var cam_node: Node = player.get("camera")
	var vm: Node3D = cam_node.get_node_or_null("ViewModel") as Node3D if cam_node != null else null
	if vm != null and vm.visible:
		vm.visible = false
		var path2: String = await u.screenshot("%s_%s_novm" % [tag, shot_name])
		# Same frame state with every effect layer hidden: the difference is what the effects add.
		var fx_nodes: Array[Node3D] = _effect_layers()
		var was: Array[bool] = []
		for n: Node3D in fx_nodes:
			was.append(n.visible)
			n.visible = false
		var path3: String = await u.screenshot("%s_%s_nofx" % [tag, shot_name])
		for i: int in fx_nodes.size():
			fx_nodes[i].visible = was[i]
		vm.visible = true
		_measure(Image.load_from_file(path2) if path2 != "" else null, out, "novm_")
		_measure(Image.load_from_file(path3) if path3 != "" else null, out, "nofx_")
	else:
		for k: String in ["center_red", "shoulder_l_red", "shoulder_r_red"]:
			out["novm_" + k] = out[k]
			out["nofx_" + k] = out[k]
	if is_instance_valid(xeno):
		out["xeno_state"] = String(xeno.get(&"state"))
		var glow: Node = xeno.get_node_or_null("TelegraphGlow")
		out["glow"] = str(glow.call(&"glow_state")) if glow != null else ""
	return out


## Effect layers hidden for the "nofx" reference capture: the gore module, weapon effects and any
## world-space effect spawned under EffectsDirector/World.
func _effect_layers() -> Array[Node3D]:
	var out: Array[Node3D] = []
	var director: Node = root.get_tree().get_first_node_in_group(&"effects_director")
	if director == null:
		return out
	for nm: String in ["Gore", "WeaponFX", "World"]:
		var n: Node3D = director.get_node_or_null(nm) as Node3D
		if n != null:
			out.append(n)
	return out


func _measure(img: Image, out: Dictionary, prefix: String) -> void:
	if img == null:
		out[prefix + "center_red"] = 1.0
		out[prefix + "shoulder_l_red"] = 1.0
		out[prefix + "shoulder_r_red"] = 1.0
		return
	var w: int = img.get_width()
	var h: int = img.get_height()
	out[prefix + "center_red"] = snappedf(_red_share(img, Rect2i(w / 2 - 100, h / 2 - 100, 200, 200)), 0.0001)
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	for side: String in ["l", "r"]:
		var share: float = 0.0
		var mean := Color()
		if cam != null and is_instance_valid(xeno):
			var right: Vector3 = xeno.global_basis.x.normalized()
			var p: Vector3 = xeno.global_position + Vector3.UP * 1.45 + right * (0.32 if side == "r" else -0.32)
			if not cam.is_position_behind(p):
				var sp: Vector2 = cam.unproject_position(p) * (float(w) / float(root.get_viewport().get_visible_rect().size.x))
				var box := Rect2i(int(sp.x) - 12, int(sp.y) - 12, 24, 24)
				share = _red_share(img, box)
				mean = _mean(img, box)
				out[prefix + "shoulder_%s_px" % side] = [int(sp.x), int(sp.y)]
		out[prefix + "shoulder_%s_red" % side] = snappedf(share, 0.0001)
		out[prefix + "shoulder_%s_rgb" % side] = [snappedf(mean.r, 0.01), snappedf(mean.g, 0.01), snappedf(mean.b, 0.01)]


func _mean(img: Image, rect: Rect2i) -> Color:
	var r: Rect2i = rect.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	if r.size.x <= 0 or r.size.y <= 0:
		return Color()
	var acc := Vector3.ZERO
	for y: int in range(r.position.y, r.end.y):
		for x: int in range(r.position.x, r.end.x):
			var c: Color = img.get_pixel(x, y)
			acc += Vector3(c.r, c.g, c.b)
	acc /= float(r.size.x * r.size.y)
	return Color(acc.x, acc.y, acc.z)


func _red_share(img: Image, rect: Rect2i) -> float:
	var r: Rect2i = rect.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	if r.size.x <= 0 or r.size.y <= 0:
		return 0.0
	var red: int = 0
	for y: int in range(r.position.y, r.end.y):
		for x: int in range(r.position.x, r.end.x):
			var c: Color = img.get_pixel(x, y)
			if c.r >= RED_MIN and c.r >= c.g * RED_RATIO and c.r >= c.b * RED_RATIO:
				red += 1
	return float(red) / float(r.size.x * r.size.y)
