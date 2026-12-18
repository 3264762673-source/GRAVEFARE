extends SceneTree
## D54-M3 top-down route map: loads D54Railyard.tscn under the real GameRoot, hides the roofs that
## would cover the shed / lift room, shoots it from an orthographic camera straight above and
## labels the route (spawn, cart track, switches, shed shortcut, high platform, dock, gates, door,
## lift, the two cart-nose vantage points, and the first encounter of each segment).
## Writes docs/execution/D54-M3/route.png. Prints D54_M3_ROUTE_RESULT.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/m3_route_shot.gd --label m3route --resolution 1280x1600

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d54/m3_railyard/D54Railyard.tscn"
const EVIDENCE := "res://docs/execution/D54-M3"

var u: Util


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	var game := u.game_root()
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"start_level", load(SCENE), false)
	await u.frames(90)
	game.call(&"_set_gameplay_hud_visible", false)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.process_mode = Node.PROCESS_MODE_DISABLED
	for e in level.get_node("Encounters").get_children():
		e.queue_free()
	level.get_node("Mission").process_mode = Node.PROCESS_MODE_DISABLED
	for path in [
		"Generated/Navigation/Geometry/Shed/Roof",
		"Generated/Navigation/Geometry/Shed/RoofLipW",
		"Generated/Navigation/Geometry/Shed/RoofLipE",
		"Generated/Navigation/Geometry/LiftRoom/Roof",
		"Generated/Navigation/Geometry/LiftRoom/Headframe",
		"Generated/Navigation/Geometry/Cover/SignalBoxRoof",
		"Lights/HeadframeBeacon",
	]:
		var n := level.get_node_or_null(path) as Node3D
		if n != null:
			n.visible = false
	var env := (level.get_node("WorldEnvironment") as WorldEnvironment).environment
	env.ambient_light_energy = 2.4
	env.fog_enabled = false
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 136.0
	cam.near = 1.0
	cam.far = 200.0
	level.add_child(cam)
	cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(0, 80, 10))
	cam.current = true
	await u.frames(10)
	var labels: Array = [
		["出生（面朝门缝后的升降机）", Vector3(-3.4, 0, 74), Color(1, 1, 1)],
		["运输车起点", Vector3(0, 0, 66), Color(0.4, 1, 0.5)],
		["东闸门E1：第一波（扑车）", Vector3(26, 0, 59), Color(1, 0.4, 0.3)],
		["装卸台：跟车路线看车头点", Vector3(6.5, 0, 50), Color(0.5, 0.9, 1)],
		["货棚捷径（顶上吐酸）", Vector3(-10.5, 0, 44), Color(1, 0.85, 0.3)],
		["道岔1 扳道器＋守卫小群", Vector3(-4.6, 0, 27.5), Color(1, 0.85, 0.3)],
		["高台：抢先路线看车头点", Vector3(11, 0, 29), Color(0.5, 0.9, 1)],
		["E2/W1：第二波（扑车）", Vector3(22, 0, -7), Color(1, 0.4, 0.3)],
		["道岔2 扳道器＋重甲异种", Vector3(15.8, 0, -15), Color(1, 0.85, 0.3)],
		["N1闸门：道岔2援军", Vector3(19, 0, -42), Color(1, 0.4, 0.3)],
		["W1：撞门前最后一波", Vector3(-26, 0, -23), Color(1, 0.4, 0.3)],
		["薄门（车头撞开）", Vector3(0, 0, -44), Color(1, 1, 1)],
		["升降机＝出口", Vector3(0, 0, -52), Color(0.4, 1, 0.5)],
	]
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	# Track polyline.
	var line := Line2D.new()
	line.width = 4.0
	line.default_color = Color(0.3, 1.0, 0.45, 0.85)
	var curve := (level.get_node("Track/Path") as Path3D).curve
	var d := 0.0
	while d <= curve.get_baked_length():
		line.add_point(cam.unproject_position(curve.sample_baked(d, true)))
		d += 2.0
	layer.add_child(line)
	# Shed shortcut route (dashed yellow): spawn -> shed south -> shed north -> lever 1.
	var shortcut := Line2D.new()
	shortcut.width = 3.0
	shortcut.default_color = Color(1.0, 0.85, 0.3, 0.9)
	for p in [Vector3(-3.4, 0, 74), Vector3(-10, 0, 58), Vector3(-10, 0, 31), Vector3(-4.6, 0, 27.5)]:
		shortcut.add_point(cam.unproject_position(p))
	layer.add_child(shortcut)
	for l in labels:
		var sp := cam.unproject_position(l[1])
		var dot := ColorRect.new()
		dot.color = l[2]
		dot.size = Vector2(10, 10)
		dot.position = sp - Vector2(5, 5)
		layer.add_child(dot)
		var label := Label.new()
		label.text = String(l[0])
		label.add_theme_font_size_override(&"font_size", 22)
		label.add_theme_color_override(&"font_color", l[2])
		label.add_theme_color_override(&"font_outline_color", Color.BLACK)
		label.add_theme_constant_override(&"outline_size", 7)
		label.position = sp + Vector2(8, -14)
		layer.add_child(label)
	var legend := Label.new()
	legend.text = "绿线＝运输车轨道   黄线＝货棚抢先路线   红点＝敌人入口（闸门开、红灯先亮 1.2 s）   蓝点＝两条路线各自看车头的位置"
	legend.add_theme_font_size_override(&"font_size", 20)
	legend.add_theme_color_override(&"font_outline_color", Color.BLACK)
	legend.add_theme_constant_override(&"outline_size", 6)
	legend.position = Vector2(16, 12)
	layer.add_child(legend)
	await u.frames(4)
	var path := await u.screenshot("m3_route")
	if path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
		DirAccess.copy_absolute(path, ProjectSettings.globalize_path(EVIDENCE.path_join("route.png")))
	u.check(path != "", "route screenshot written")
	u.finish("D54_M3_ROUTE_RESULT")
