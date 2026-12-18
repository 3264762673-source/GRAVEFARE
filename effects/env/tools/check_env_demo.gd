extends SceneTree
## FX-03 rendered check for EnvDemo: chapter 1 and 2 material plates, the window close-up and
## an oblique window view (parallax), plus two frames apart to show animation.
##   engine-cli check run --project <game> --script <game>/effects/env/tools/check_env_demo.gd --label FX-03 --resolution 1280x720

var out_dir := OS.get_environment("CHECK_OUT")
var data := {}


func _initialize() -> void:
	_run.call_deferred()


func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	var p := out_dir.path_join(n + ".png")
	root.get_viewport().get_texture().get_image().save_png(p)
	data[n] = p


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var demo: Node3D = (load("res://effects/env/EnvDemo.tscn") as PackedScene).instantiate()
	root.add_child(demo)
	var cam: Camera3D = demo.get_node("Camera")
	await frames(10)
	await shot("c1_plate")
	await frames(45)
	await shot("c1_plate_later")
	cam.position = Vector3(0.0, 1.8, -1.4)
	await frames(3)
	await shot("c1_window_close")
	cam.position = Vector3(-1.2, 1.7, -2.2)
	cam.rotation = Vector3(0.05, -0.6, 0)
	await frames(3)
	await shot("c1_window_oblique")
	cam.position = Vector3(0, 1.65, 3.2)
	cam.rotation = Vector3.ZERO
	demo.call(&"show_chapter", 2)
	await frames(10)
	await shot("c2_plate")
	cam.position = Vector3(-2.0, 1.9, -1.6)
	await frames(3)
	await shot("c2_crt_close")
	cam.position = Vector3(-0.85, 1.82, -3.2)
	await frames(3)
	await shot("c2_denied_close")
	var f := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok": true, "data": data}))
	print("FX03_ENV_DEMO_RESULT shots=%d" % data.size())
	quit()
