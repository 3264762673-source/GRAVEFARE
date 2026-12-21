extends SceneTree
## Six visor portraits from the film's actual rig. No offscreen viewport at runtime.
func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(512,512)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.msaa_3d = Viewport.MSAA_4X
	var scene := Node3D.new()
	root.add_child(scene)
	var marine: Node3D = load("res://assets/models/V2-MARINE/V2-MARINE.tscn").instantiate()
	scene.add_child(marine)
	var pose: AnimationPlayer = marine.get_node("AnimationPlayer")
	pose.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	pose.play(&"idle")
	var rig: Skeleton3D = marine.get_node("Model/Armature/Skeleton3D")
	var lens := Camera3D.new()
	scene.add_child(lens)
	lens.environment = Environment.new()
	lens.environment.background_mode = Environment.BG_COLOR
	lens.environment.background_color = Color("0a1b26")
	lens.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lens.environment.ambient_light_color = Color("92b8ca")
	lens.environment.ambient_light_energy = .7
	lens.fov = 26.
	for i in 3:
		var light := DirectionalLight3D.new()
		scene.add_child(light)
		light.rotation_degrees = [Vector3(-37,147,0),Vector3(-16,36,0),Vector3(-10,-119,0)][i]
		light.light_energy = [2.7,4.1,1.45][i]
		light.light_color = [Color("ffe5c8"),Color("79defb"),Color("bce7ff")][i]
	var sheet := Image.create(192*6,192,false,Image.FORMAT_RGB8)
	for i in 6:
		pose.seek(.37*i,true)
		var pivot := rig.to_global(rig.get_bone_global_pose(rig.find_bone("Head")).origin)+Vector3(0,.02,-.09)
		var eye := Vector3(0,0,-1.2).rotated(Vector3.UP,[-.55,.32,-.13,.55,-.33,.09][i])
		lens.position = pivot+eye+Vector3.UP*(.11*sin(i*1.87))
		lens.look_at(pivot)
		await process_frame
		await RenderingServer.frame_post_draw
		var pic := root.get_texture().get_image()
		pic.convert(Image.FORMAT_RGB8)
		pic.resize(192,192,Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(pic,Rect2i(0,0,192,192),Vector2i(i*192,0))
	sheet.save_png(OS.get_environment("CHECK_OUT")+"/heads.png")
	sheet.generate_mipmaps()
	var result := ResourceSaver.save(ImageTexture.create_from_image(sheet),"res://game/induction/RelayHeads.res",ResourceSaver.FLAG_COMPRESS)
	print("RELAY_HEADS_RESULT ",result)
	quit(result)
