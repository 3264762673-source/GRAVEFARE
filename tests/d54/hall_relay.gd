extends SceneTree
## D54-HALL step 5 (docs/execution/D54-HALL.md): relay console presentation in M1 (V2Hall).
## - the screen is a dark non-emissive textured panel inside an iron bezel; the only unshaded parts
##   are the status glyph (textured) and the thin progress strip; no full-screen green;
## - waiting: restart glyph breathes slowly (brightness swings, period >= 2 s); running: steady;
##   paused: pause glyph; done: check glyph steady;
## - contract kept: signal activated, in_reach, interact, set_state(progress, paused), aim_point,
##   groups interactable / proximity_interactable / relay;
## - screenshots: relay_entry (spawn view toward the dais), relay_close (standing at the console
##   with a xeno walking past beside the screen), relay_done; screen-region luma of relay_close
##   stays below the old green screen look (mean green dominance check on the screen rectangle).
##   engine-cli check run --project <game> --script res://tests/d54/hall_relay.gd \
##       --resolution 1280x720 --label D54-HALL-RELAY

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const REVIEW_FOV := 70.0

var u: Object
var game: Node
var level: Node3D
var relay: Node3D
var player: CharacterBody3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	var loaded := false
	for i in 400:
		var current: Variant = game.get(&"level")
		if current != null and String((current as Node).get(&"level_id")) == "v2_hall":
			loaded = true
			break
		await process_frame
	u.check(loaded, "M1 v2_hall loaded")
	if not loaded:
		u.finish("D54_HALL_RELAY_RESULT")
		return
	await u.frames(20)
	level = game.get(&"level") as Node3D
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	_park_enemies()
	player = game.get(&"player") as CharacterBody3D
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	var cam: Camera3D = player.get("camera") as Camera3D
	# D54-FEEL camera: set_base_fov() refits the per-frame FOV; older cameras only had base_fov.
	if cam.has_method(&"set_base_fov"):
		cam.call(&"set_base_fov", REVIEW_FOV)
	elif cam.get(&"base_fov") != null:
		cam.set(&"base_fov", REVIEW_FOV)
	relay = level.get_node("Generated/Navigation/Props/Relay") as Node3D
	_check_contract()
	_check_materials()
	await _check_breathing()
	await _shot_from(Vector3(30.0, 0.0, 43.5), relay.global_position + Vector3(0, 1.9, 0), "relay_entry")
	await _check_close_view()
	await _check_states()
	u.finish("D54_HALL_RELAY_RESULT")


func _park_enemies() -> void:
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_physics_process(false)
		mission.set_process(false)
	var enemies: Node = level.get_node_or_null("Enemies")
	if enemies == null:
		return
	var i := 0
	for node in enemies.get_children():
		if node is Node3D:
			(node as Node3D).global_position = Vector3(80.0 + float(i), 0.05, 80.0)
			node.set_physics_process(false)
			node.set_process(false)
			i += 1


func _check_contract() -> void:
	u.check(relay.has_signal(&"activated"), "relay keeps signal activated")
	for m in [&"in_reach", &"interact", &"set_state", &"aim_point", &"interact_prompt"]:
		u.check(relay.has_method(m), "relay keeps %s()" % m)
	for g in [&"interactable", &"proximity_interactable", &"relay"]:
		u.check(relay.is_in_group(g), "relay keeps group %s" % g)
	u.check(relay.get_node_or_null("Bezel") != null, "relay screen has a solid bezel frame")


func _check_materials() -> void:
	var screen := relay.get_node("Screen") as MeshInstance3D
	var mat := screen.get_active_material(0) as StandardMaterial3D
	u.check(mat != null and not mat.emission_enabled and mat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED,
		"screen panel is lit by the scene (no emission, not unshaded)")
	u.check(mat != null and mat.albedo_texture != null, "screen panel has a texture")
	var dark := mat != null and mat.albedo_color.get_luminance() < 0.95
	u.check(dark, "screen panel tint is not boosted")
	var sym := relay.get_node("Symbol") as MeshInstance3D
	var smat := sym.get_active_material(0) as StandardMaterial3D
	u.check(smat != null and smat.albedo_texture != null and smat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED,
		"status glyph is a transparent texture")
	var screen_area := (screen.mesh as QuadMesh).size.x * (screen.mesh as QuadMesh).size.y
	var glyph_area := (sym.mesh as QuadMesh).size.x * (sym.mesh as QuadMesh).size.y
	u.data["glyph_area_ratio"] = snappedf(glyph_area / screen_area, 0.01)
	u.check(glyph_area / screen_area < 0.25, "glyph covers < 25 %% of the screen (%.2f)" % (glyph_area / screen_area))


func _glyph_level() -> float:
	var smat := (relay.get_node("Symbol") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	var c := smat.albedo_color
	return maxf(c.r, maxf(c.g, c.b))


func _check_breathing() -> void:
	u.check(relay.call(&"display_state") == &"waiting", "relay starts waiting")
	var lo := INF
	var hi := 0.0
	var max_step := 0.0
	var prev := _glyph_level()
	for i in 180:
		await process_frame
		var v := _glyph_level()
		lo = minf(lo, v)
		hi = maxf(hi, v)
		max_step = maxf(max_step, absf(v - prev))
		prev = v
	u.data["breath"] = [snappedf(lo, 0.01), snappedf(hi, 0.01), snappedf(max_step, 0.001)]
	u.check(hi - lo > 0.4, "waiting glyph breathes (%.2f..%.2f)" % [lo, hi])
	u.check(max_step < 0.06, "breathing is slow (max step %.3f per frame)" % max_step)


func _aim(feet: Vector3, look: Vector3) -> void:
	player.global_position = feet + Vector3(0, 0.05, 0)
	await u.frames(3)
	var eye: Vector3 = player.call(&"eye_position")
	var d := look - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch
	await u.frames(8)


func _shot_from(feet: Vector3, look: Vector3, shot: String) -> String:
	await _aim(feet, look)
	var path: String = await u.screenshot(shot)
	u.data[shot] = path
	return path


func _check_close_view() -> void:
	var xeno := (load(XENO) as PackedScene).instantiate() as Node3D
	level.add_child(xeno)
	xeno.global_position = relay.global_position + Vector3(1.9, 0.05, 0.9)
	xeno.rotation.y = PI * 0.5
	xeno.set_physics_process(false)
	await u.frames(3)
	await _aim(relay.global_position + Vector3(0.0, 0.0, 3.2), relay.global_position + Vector3(0.6, 1.5, 0))
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var cam := player.get("camera") as Camera3D
	var screen := relay.get_node("Screen") as MeshInstance3D
	var c := cam.unproject_position(screen.global_position)
	var e := cam.unproject_position(screen.global_transform * Vector3(0.95, 0.52, 0))
	var half := Vector2(absf(e.x - c.x), absf(e.y - c.y))
	var rect := Rect2i(Vector2i(c - half), Vector2i(half * 2.0)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var green := _green_dominance(img, rect)
	u.data["close_screen_rect"] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	u.data["close_screen_green_share"] = snappedf(green, 0.01)
	u.check(rect.size.x > 40 and green < 0.35,
		"close view: bright-green pixels cover %.0f %% of the screen (< 35 %%; old look ~100 %%)" % (green * 100.0))
	var xc := cam.unproject_position(xeno.global_position + Vector3(0, 1.3, 0))
	u.data["xeno_on_screen"] = [snappedf(xc.x, 1.0), snappedf(xc.y, 1.0)]
	u.check(Rect2(Vector2.ZERO, Vector2(img.get_size())).has_point(xc) and not cam.is_position_behind(xeno.global_position),
		"close view: the xeno beside the screen is in frame")
	var path: String = await u.screenshot("relay_close")
	u.data["relay_close"] = path
	xeno.queue_free()


## Share of pixels inside `rect` that read as saturated bright green (the old holo screen).
func _green_dominance(img: Image, rect: Rect2i) -> float:
	var n := 0
	var g := 0
	for y in range(rect.position.y, rect.end.y, 2):
		for x in range(rect.position.x, rect.end.x, 2):
			var col := img.get_pixel(x, y)
			n += 1
			if col.g > 0.45 and col.g > col.r * 1.4 and col.g > col.b * 1.15:
				g += 1
	return float(g) / maxf(float(n), 1.0)


func _check_states() -> void:
	var sym := (relay.get_node("Symbol") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	relay.set(&"started", true)
	relay.call(&"set_state", 0.4, false)
	# process_frame fires before Node._process, so wait two frames for the presentation update.
	await u.frames(2)
	var a := _glyph_level()
	await u.frames(30)
	u.check(relay.call(&"display_state") == &"running" and absf(_glyph_level() - a) < 0.01, "running glyph is steady")
	relay.call(&"set_state", 0.4, true)
	await u.frames(2)
	u.check(relay.call(&"display_state") == &"paused" and sym.albedo_texture == relay.get(&"symbol_paused"),
		"paused shows the pause glyph")
	relay.call(&"set_state", 1.0, false)
	await u.frames(2)
	var d0 := _glyph_level()
	await u.frames(60)
	u.check(relay.call(&"display_state") == &"done" and sym.albedo_texture == relay.get(&"symbol_done")
		and absf(_glyph_level() - d0) < 0.01, "done shows the check glyph, steady")
	await _shot_from(relay.global_position + Vector3(0.0, 0.0, 3.4), relay.global_position + Vector3(0, 1.8, 0), "relay_done")
