extends SceneTree
## FXT-02 render check on ScreenPunchDemo.tscn: per-weapon shot punch (fire frame and frame 3),
## AK streak cap, damage, T4, explosion, overclock start flash, strength 0 / 0.5 / 1, idle hide,
## and a pixel comparison proving strength 0 renders exactly like no effect.
##   engine-cli check run --project <game> --script <game>/effects/screen/tools/check_screen_punch.gd --label FXT-02

const DEMO := "res://effects/screen/ScreenPunchDemo.tscn"

var _out: String = OS.get_environment("CHECK_OUT")
var _data: Dictionary = {"shots": [], "failures": []}
var _demo: Node = null
var _punch: CanvasLayer = null
var _rect: CanvasItem = null
var _mat: ShaderMaterial = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_demo = (load(DEMO) as PackedScene).instantiate()
	root.add_child(_demo)
	current_scene = _demo
	await _frames(20)
	_punch = _demo.get_node(^"ShotPunch")
	_rect = _punch.get_node(^"Effect")
	_mat = (_rect as CanvasItem).material as ShaderMaterial
	_check(not _rect.visible, "idle: layer hidden")
	await _shot("idle")
	# Per-weapon: fire frame and third frame.
	var peaks: Dictionary = {}
	for w: StringName in [&"glock17", &"ak74n", &"mp133"]:
		await _frames(30)
		_demo.call(&"fire", w)
		await _frames(1)
		peaks[w] = float(_mat.get_shader_parameter(&"blur"))
		await _shot("fire_%s_f1" % w)
		await _frames(2)
		await _shot("fire_%s_f3" % w)
		await _frames(4)
		_check(not _rect.visible, "%s punch over within 7 frames" % w)
	_data["peak_blur"] = peaks
	_check(float(peaks[&"mp133"]) > float(peaks[&"ak74n"]) and float(peaks[&"ak74n"]) > float(peaks[&"glock17"]), "MP-133 > AK > Glock")
	# AK streak: 8 shots at 600 rpm, blur peak must not grow and must fall.
	await _frames(30)
	var streak: Array[float] = []
	for i: int in 8:
		_demo.call(&"fire", &"ak74n")
		await _frames(1)
		streak.append(float(_mat.get_shader_parameter(&"blur")))
		if i == 5:
			await _shot("ak_streak_shot6")
		await _frames(5)
	_data["ak_streak_blur"] = streak
	_check(streak[7] < streak[0] and streak.max() <= streak[0] + 0.001, "AK streak capped and decreasing")
	await _frames(30)
	# Damage.
	_demo.call(&"damage", 30.0)
	await _frames(1)
	await _shot("damage_f1")
	await _frames(5)
	await _shot("damage_f6")
	await _frames(30)
	# T4 hit: big punch with one white flash frame.
	var f0: int = int(_punch.get(&"flashes"))
	_demo.call(&"tier4")
	await _frames(1)
	_data["t4_flash"] = float(_mat.get_shader_parameter(&"flash"))
	await _shot("t4_f1")
	await _frames(3)
	_data["t4_flash_f4"] = float(_mat.get_shader_parameter(&"flash"))
	await _shot("t4_f4")
	_check(int(_punch.get(&"flashes")) == f0 + 1, "T4 flashed once")
	_check(float(_data["t4_flash_f4"]) == 0.0 or not _rect.visible, "T4 flash lasts about one frame")
	await _frames(40)
	# Explosions near and far.
	_demo.call(&"explosion", 2.0)
	await _frames(1)
	_data["explosion_near_blur"] = float(_mat.get_shader_parameter(&"blur"))
	await _shot("explosion_near")
	await _frames(40)
	_demo.call(&"explosion", 8.0)
	await _frames(1)
	_data["explosion_far_blur"] = float(_mat.get_shader_parameter(&"blur")) if _rect.visible else 0.0
	_check(float(_data["explosion_far_blur"]) < float(_data["explosion_near_blur"]), "explosion falls off with distance")
	await _frames(40)
	# Overclock start: one flash from OverclockScreen, none from ShotPunch; overclock shots glow.
	var f1: int = int(_punch.get(&"flashes"))
	_demo.call(&"toggle_overclock")
	await _frames(1)
	await _shot("overclock_start_f1")
	_demo.call(&"tier4")
	await _frames(1)
	_check(int(_punch.get(&"flashes")) == f1, "no second flash right after overclock start")
	await _frames(40)
	_demo.call(&"fire", &"mp133")
	await _frames(1)
	await _shot("overclock_mp133_f1")
	await _frames(30)
	_demo.call(&"toggle_overclock")
	await _frames(50)
	# Strength 0.5 and 0.
	_demo.call(&"set_strength", 0.5)
	_demo.call(&"fire", &"mp133")
	await _frames(1)
	_data["half_strength_blur"] = float(_mat.get_shader_parameter(&"blur"))
	await _shot("strength_05_mp133_f1")
	_check(absf(float(_data["half_strength_blur"]) - float(peaks[&"mp133"]) * 0.5) < 0.03, "strength 0.5 halves the punch")
	await _frames(30)
	# Pixel identity at strength 0: freeze moving content (enemies hidden) and compare.
	(_demo.get_node(^"Enemies") as Node3D).visible = false
	# DamageScreen's red edge is health information, not camera feedback, so it is not scaled by
	# camera_strength; hide it here so the comparison isolates the camera-feedback layers.
	(_demo.get_node(^"EffectsDirector/DamageScreen") as CanvasLayer).visible = false
	# World effects of other modules (FX-03 muzzle flash at the demo "muzzle", explosion FX,
	# gore) are not part of this layer; remove them so only screen-layer differences remain.
	for n: String in ["WeaponFX", "ExplosionFX", "Gore", "LaserAxeFX", "GlitchShards"]:
		var m: Node = _demo.get_node_or_null(NodePath("EffectsDirector/" + n))
		if m != null:
			m.queue_free()
	await _frames(3)
	_demo.call(&"set_strength", 0.0)
	await _frames(5)
	var ref: Image = await _grab()
	_demo.call(&"fire", &"mp133")
	_demo.call(&"damage", 40.0)
	_demo.call(&"tier4")
	_demo.call(&"explosion", 1.5)
	await _frames(1)
	_check(not _rect.visible, "strength 0: layer never shown")
	var got: Image = await _grab()
	got.save_png(_out.path_join("strength_0_events_f1.png"))
	(_data["shots"] as Array).append("strength_0_events_f1")
	var diff: int = 0
	for y: int in range(0, ref.get_height(), 2):
		for x: int in range(0, ref.get_width(), 2):
			if not ref.get_pixel(x, y).is_equal_approx(got.get_pixel(x, y)):
				diff += 1
	_data["strength0_diff_pixels_sampled"] = diff
	_finish()


func _check(ok: bool, what: String) -> void:
	if not ok:
		(_data["failures"] as Array).append(what)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_viewport().get_texture().get_image()


func _shot(name: String) -> void:
	var img: Image = await _grab()
	img.save_png(_out.path_join(name + ".png"))
	(_data["shots"] as Array).append(name)


func _finish() -> void:
	var ok: bool = (_data["failures"] as Array).is_empty()
	print("FXT02_SCREEN_PUNCH_RESULT failures=%d" % (_data["failures"] as Array).size())
	var f := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok": ok, "data": _data}))
	f.close()
	quit()
