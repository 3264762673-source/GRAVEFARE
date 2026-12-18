extends SceneTree
## D40-LIGHT readability probe: enters M4 and M2 from the real GameRoot (same as their checks) and
## takes the four review views from the check cameras (M4 hall landmark, M4 cloister, M2 spawn red
## door, M2 hub landmark), measuring mean / centre grey (0-255, Rec.601 luma; centre = middle half
## in each axis). Also times the cold first frame of each entry. Prints LIGHT lines and
## V2_LIGHT_RESULT; screenshots land in $CHECK_OUT.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_light_probe.gd --label D40-LIGHT

const Util = preload("res://tests/doom/check_util.gd")
const VIEWS: Array = [
	[
		"res://game/v2/foundry/V2Foundry.tscn",
		"m4_01_hall_landmark",
		Vector3(48.0, 0, 72.0),
		Vector3(46.0, 3.8, 58.0),
	],
	[
		"res://game/v2/foundry/V2Foundry.tscn",
		"m4_02_cloister",
		Vector3(34.5, 0, 49.0),
		Vector3(46.5, 1.5, 30.0),
	],
	["res://game/v2/reliquary/V2Reliquary.tscn", "m2_01_spawn_red_door", Vector3.INF, Vector3.INF],
	[
		"res://game/v2/reliquary/V2Reliquary.tscn",
		"m2_02_hub_landmark",
		Vector3(50.0, 0, 50.0),
		Vector3(40.5, 0.4, 40.5),
	],
]

var u: Object
var game: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	var current := ""
	var views: Array = VIEWS.duplicate()
	if OS.get_cmdline_user_args().has("m2first"):
		views = VIEWS.slice(2) + VIEWS.slice(0, 2)
	for v in views:
		if v[0] != current:
			current = v[0]
			game.get_node("MenuLayer/Menus").call(&"hide_all")
			paused = false
			game.call(&"_set_gameplay_blocked", false)
			game.call(&"_set_gameplay_hud_visible", true)
			var t0 := Time.get_ticks_usec()
			game.call(&"start_level", load(current), false)
			var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
			var last := Time.get_ticks_usec()
			await process_frame
			var first := float(Time.get_ticks_usec() - last) / 1000.0
			u.data["entry_" + current.get_file()] = [snappedf(call_ms, 0.1), snappedf(first, 0.1)]
			await u.frames(90)
		var player: Node3D = game.get("player")
		player.set(&"invulnerable", true)
		player.call(&"set_input_owner", &"script")
		if v[2] != Vector3.INF:
			player.global_position = (v[2] as Vector3) + Vector3(0, 0.05, 0)
			await u.frames(2)
			var eye: Vector3 = player.call(&"eye_position")
			var d: Vector3 = (v[3] as Vector3) - eye
			player.rotation.y = atan2(-d.x, -d.z)
			var pitch := atan2(d.y, Vector2(d.x, d.z).length())
			player.set(&"pitch", pitch)
			(player.get("head") as Node3D).rotation.x = pitch
		await u.frames(8)
		var counts := _lights_in_view(player.get("camera") as Camera3D)
		u.data[String(v[1]) + "_lights"] = counts
		print("LIGHT %s lights_in_frustum=%s" % [v[1], str(counts)])
		await RenderingServer.frame_post_draw
		var img := root.get_viewport().get_texture().get_image()
		var path: String = await u.screenshot(String(v[1]))
		var grey := _grey(img)
		u.data[String(v[1])] = grey
		print("LIGHT %s mean=%.1f centre=%.1f" % [v[1], grey[0], grey[1]])
	u.finish("V2_LIGHT_RESULT")


## [omni+spot lights whose range sphere touches the camera frustum, total visible lights in the level].
## The Compatibility renderer draws at most rendering/limits/opengl/max_renderable_lights per view.
func _lights_in_view(cam: Camera3D) -> Array:
	var planes := cam.get_frustum()
	var in_view := 0
	var total := 0
	for node in game.get("level").find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if (
				light is DirectionalLight3D
				or not light.is_visible_in_tree()
				or light.light_energy <= 0.0
		):
			continue
		total += 1
		var r := (
				float(light.get(&"omni_range")) if light is OmniLight3D
				else float(light.get(&"spot_range"))
		)
		# Distance-faded lights past begin + length take no renderer slot.
		if (
				light.distance_fade_enabled
				and cam.global_position.distance_to(light.global_position)
				> light.distance_fade_begin + light.distance_fade_length
		):
			continue
		var inside := true
		for plane in planes:
			if plane.distance_to(light.global_position) > r:
				inside = false
				break
		if inside:
			in_view += 1
			if OS.get_cmdline_user_args().has("names"):
				print(
						"LIGHTNAME %s %.1f"
						% [
							String(game.get("level").get_path_to(light)),
							cam.global_position.distance_to(light.global_position),
						]
				)
	return [
		in_view,
		total,
		int(ProjectSettings.get_setting("rendering/limits/opengl/max_renderable_lights", 32)),
	]


func _grey(img: Image) -> Array:
	img.convert(Image.FORMAT_RGB8)
	var s := img.get_size()
	return [
		snappedf(_mean(img, Rect2i(Vector2i.ZERO, s)), 0.1),
		snappedf(_mean(img, Rect2i(s / 4, s / 2)), 0.1),
	]


func _mean(img: Image, rect: Rect2i) -> float:
	var total := 0.0
	var n := 0
	for y in range(rect.position.y, rect.end.y, 2):
		for x in range(rect.position.x, rect.end.x, 2):
			var c := img.get_pixel(x, y)
			total += (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) * 255.0
			n += 1
	return total / maxf(float(n), 1.0)
