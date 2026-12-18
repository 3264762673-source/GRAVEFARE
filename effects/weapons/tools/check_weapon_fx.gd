extends SceneTree
## FX-03 rendered check for WeaponFXDemo: captures each gun's first flash frame and later frames,
## the MP-133 smoke and shell, wall impacts and holes, the AK 30-round burst (frame time and
## budgets), the power-cabinet explosion timeline, the laser-axe unfold/swing/burst, and a
## 0.5 m point-blank wall shot. Asserts budgets and that every module registered.
##   engine-cli check run --project <game> --script <game>/effects/weapons/tools/check_weapon_fx.gd --label FX-03 --resolution 1280x720 --timeout 240

var out_dir := OS.get_environment("CHECK_OUT")
var data := {}
var failures: Array[String] = []
var demo: Node3D


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, label: String) -> void:
	if not cond:
		failures.append(label)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join("%s.png" % shot_name)
	root.get_viewport().get_texture().get_image().save_png(path)
	data["shot_" + shot_name] = path


func _run() -> void:
	var scene: PackedScene = load("res://effects/weapons/WeaponFXDemo.tscn")
	demo = scene.instantiate() as Node3D
	root.add_child(demo)
	await frames(5)
	var director: Node = demo.get_node("EffectsDirector")
	var wfx: Node = demo.get_node("EffectsDirector/WeaponFX")
	var efx: Node = demo.get_node("EffectsDirector/ExplosionFX")
	var afx: Node = demo.get_node("EffectsDirector/LaserAxeFX")
	check(int(director.call(&"handler_count", &"weapon_fired")) >= 1, "weapon_fired handler registered")
	check(int(director.call(&"handler_count", &"surface_hit")) >= 1, "surface_hit handler registered")
	check(int(director.call(&"handler_count", &"explosion")) >= 1, "explosion handler registered")
	check(int(director.call(&"handler_count", &"melee_swung")) >= 1, "melee_swung handler registered")
	var cam: Camera3D = demo.get_node("Camera")
	# Aim at the pillar/back wall a bit to the right so the power box is not in the way.
	cam.rotation = Vector3(-0.05, -0.18, 0)
	await frames(3)
	for id: StringName in [&"glock17", &"ak74n", &"mp133"]:
		demo.call(&"select", id)
		await frames(6)
		demo.call(&"fire")
		await shot("%s_f0" % id)
		await frames(1)
		await shot("%s_f1" % id)
		await frames(1)
		await shot("%s_f2" % id)
		if id == &"mp133":
			await frames(20)
			await shot("mp133_smoke_shell")
		await frames(30)
	await shot("wall_holes_after_three_guns")
	# AK 30-round burst at 650 RPM (about 5.5 frames per shot at 60 fps).
	demo.call(&"select", &"ak74n")
	await frames(4)
	cam.rotation = Vector3(-0.1, 0.25, 0)
	var times: Array[float] = []
	var last := Time.get_ticks_usec()
	var shots := 0
	var acc := 0.0
	var period := 60.0 / 650.0
	while shots < 30:
		acc += 1.0 / 60.0
		if acc >= period:
			acc -= period
			demo.call(&"fire")
			shots += 1
			cam.rotation.x += 0.004
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		if shots == 15:
			await shot("ak_burst_mid")
	await frames(12)
	await shot("ak_burst_end_smoke")
	var first_half := 0.0
	var second_half := 0.0
	var half := times.size() / 2
	for i in times.size():
		if i < half:
			first_half += times[i]
		else:
			second_half += times[i]
	data["ak_frame_ms_first_half_avg"] = first_half / maxf(half, 1)
	data["ak_frame_ms_second_half_avg"] = second_half / maxf(times.size() - half, 1)
	data["ak_frame_ms_max"] = times.max()
	# Budget stress: 150 more pellets/shots so shells and holes must recycle.
	for i in 70:
		demo.call(&"fire")
		await process_frame
	await frames(5)
	var st: Dictionary = wfx.call(&"stats")
	data["weapon_stats"] = st
	check(int(st["shells_visible"]) <= 40, "shells within 40")
	check(int(st["holes_visible"]) <= 120, "holes within 120")
	check(int(st["shells_recycled"]) > 0, "shells recycled")
	check(int(st["holes_spawned"]) > 0, "holes spawned")
	await shot("after_100_rounds")
	# Explosion timeline.
	demo.call(&"select", &"glock17")
	cam.rotation = Vector3(-0.15, 0.1, 0)
	await frames(3)
	demo.call(&"explode_ahead", 6.0)
	await shot("explosion_t0_flash")
	await frames(5)
	await shot("explosion_t1_fireball")
	await frames(10)
	await shot("explosion_t2_ring")
	await frames(40)
	await shot("explosion_t3_smoke_scorch")
	data["explosion_stats"] = efx.call(&"stats")
	check(int((efx.call(&"stats") as Dictionary)["played"]) == 1, "explosion played")
	await frames(60)
	# Laser axe: unfold, swing, burst.
	demo.call(&"select", &"laser_axe")
	cam.rotation = Vector3(-0.05, 0.0, 0)
	await frames(4)
	demo.call(&"set_overclock", true)
	await frames(6)
	await shot("axe_unfold_mid")
	await frames(20)
	await shot("axe_deployed")
	demo.call(&"fire")
	await frames(4)
	await shot("axe_swing_fan")
	await frames(4)
	await shot("axe_swing_fan_late")
	cam.position = Vector3(-4.2, 1.65, -2)
	cam.rotation = Vector3(-0.1, PI * 0.5, 0)
	await frames(20)
	demo.call(&"fire")
	await frames(2)
	await shot("axe_hit_burst")
	data["axe_stats"] = afx.call(&"stats")
	check(int((afx.call(&"stats") as Dictionary)["swings"]) >= 2, "axe swings played")
	await frames(30)
	# Point-blank: walk to 0.5 m from the left wall and fire each gun.
	demo.call(&"set_overclock", false)
	cam.position = Vector3(-5.5, 1.65, -2)
	cam.rotation = Vector3(0, PI * 0.5, 0)
	for id: StringName in [&"ak74n", &"mp133"]:
		demo.call(&"select", id)
		await frames(8)
		demo.call(&"fire")
		await shot("pointblank_%s" % id)
		await frames(30)
	# Close-up of holes on the lit pillar face.
	cam.position = Vector3(2.2, 1.65, -1.6)
	cam.rotation = Vector3(0, 0, 0)
	demo.call(&"select", &"glock17")
	await frames(6)
	for i in 4:
		demo.call(&"fire")
		cam.rotation.y += 0.04
		await frames(8)
	await frames(10)
	await shot("holes_closeup")
	# Clear drops residue.
	director.call(&"clear")
	await frames(3)
	var st2: Dictionary = wfx.call(&"stats")
	check(int(st2["holes_visible"]) == 0 and int(st2["shells_visible"]) == 0, "clear removes residue")
	data["failures"] = failures
	var f := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok": failures.is_empty(), "data": data}))
	f.close()
	print("FX03_WEAPON_FX_RESULT failures=%d" % failures.size())
	quit()
