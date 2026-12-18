extends "res://tests/induction/field_visual.gd"
## Check the inherited cue lifetime on all four variants. A rendered run
## also measures the visible ink after a quarter turn, close and far away.

const SEAL_PATH := "res://effects/field_warning/WingSeal.tres"
const GLOW_PATH := "res://game/v2/combat/TelegraphGlow.tscn"

var _seal: QuadMesh
var _rendered: bool


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/sigil")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_rendered = DisplayServer.get_name() != "headless"
	await u.enter_main(false)
	game = u.game_root()
	if _rendered:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	else:
		game.open_main_menu()
	game.touch.force_visible = true
	game.touch.easy_fire = false
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	lens = player.camera
	await u.frames(24)
	level.get_node("Orders").skip()
	await u.frames(8)
	mission.set_physics_process(false)
	_seal = load(SEAL_PATH) as QuadMesh
	u.check(_seal != null and _seal.get_surface_count() == 1, "one shared quad")
	var shader: Shader = (_seal.material as ShaderMaterial).shader
	var colors: Array[String] = []
	for prop: Dictionary in shader.get_shader_uniform_list():
		colors.push_back(prop.name)
	u.check(colors.has("gold") and colors.has("bronze") and colors.has("ivory"), "seal palette")
	for kind: StringName in KINDS:
		await _variant(kind)
	var classic: Node = (load(GLOW_PATH) as PackedScene).instantiate()
	var old: MeshInstance3D = classic.get_node("Marker")
	u.check(old.mesh is BoxMesh, "campaign marker shape retained")
	u.check(old.get_active_material(0) is StandardMaterial3D, "campaign material retained")
	classic.free()
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_SIGIL_RESULT")


func _variant(kind: StringName) -> void:
	var home: Vector3 = player.global_position
	var actor: Node3D = mission._spawn_enemy(
			home + Vector3.FORWARD * 3.0,
			kind,
			&"inspection",
			false
	)
	actor.set_physics_process(false)
	var starting: float = actor.health
	var label: String = String(kind) + " "
	u.check(not actor.is_executable(), label + "no premature offer")
	actor.open_finisher_window(4.0)
	await u.frames(5)
	var marker: MeshInstance3D = actor.get_node_or_null("TelegraphGlow/Marker")
	u.check(marker != null and actor.is_executable(), label + "offer")
	if marker != null:
		var glow: Node = marker.get_parent()
		u.check(marker.mesh == _seal and marker.visible, label + "shared seal")
		u.check(marker.get_active_material(0) == _seal.material, label + "no box override")
		u.check(is_equal_approx(marker.position.y, actor.marker_height), label + "headroom")
		u.check(not actor.get_node("FieldSignal").is_processing(), label + "no extra clock")
		u.check(not glow.get_node("GlowLight").visible, label + "no extra light")
		if kind == &"spitter":
			u.check(glow.get_node("Ring").material_override == null, "spit cue unchanged")
		if _rendered and kind == &"xeno":
			glow.set_process(false)
			for distance: float in [1.9, 7.5]:
				actor.global_position = home + Vector3.FORWARD * distance
				_face(actor.aim_point())
				await u.frames(5)
				for angle: float in [0.0, 90.0]:
					marker.rotation_degrees.y = angle
					await _ink(marker, "seal_%02d_%02d" % [roundi(distance * 10.0), int(angle)])
			for suffix: String in ["00", "90"]:
				var near_span: float = u.data["seal_19_" + suffix].span
				var far_span: float = u.data["seal_75_" + suffix].span
				u.check(far_span < near_span * 0.9, "smaller distant seal " + suffix)
			glow.set_process(true)
		actor._update_defence_timers(5.0)
		u.check(not marker.visible and not actor.is_executable(), label + "window closes")
		actor.open_finisher_window(2.0)
		u.check(
				marker.visible and actor.get_node("TelegraphGlow/Marker") == marker,
				label + "reused"
		)
		# Hand the actor back to its own clock for the execution lock.
		actor.set_physics_process(true)
		actor.begin_execution(player)
		await u.frames(2)
		u.check(not marker.visible and not actor.is_executable(), label + "lock clears seal")
		u.check(is_equal_approx(actor.health, starting), label + "unchanged by presentation")
	actor.queue_free()
	await u.frames(3)


func _ink(marker: MeshInstance3D, tag: String) -> void:
	# Suppress just the draw layer for a reference, leaving marker visibility
	# and every enemy state intact. Use colour plus difference to reject HUD.
	var original: int = marker.layers
	marker.layers = 0
	await RenderingServer.frame_post_draw
	var reference: Image = root.get_texture().get_image()
	marker.layers = original
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	frame.save_png(u.out_dir.path_join(tag + ".png"))
	var uv: Vector2 = lens.unproject_position(marker.global_position) / root.get_visible_rect().size
	var middle: Vector2i = Vector2i(uv * Vector2(frame.get_size()))
	var height: int = frame.get_height()
	var close_up: bool = uv.y < 0.17
	if close_up:
		middle.y += roundi(height * 0.046)
	var radius: int = ceili(height * 0.057)
	var vertical: int = ceili(height * 0.042)
	var bounds: Rect2i = Rect2i(middle, Vector2i.ONE)
	var pixels: Array[Vector2i] = []
	for y in range(maxi(0, middle.y - vertical), mini(height, middle.y + vertical)):
		for x in range(maxi(0, middle.x - radius), mini(frame.get_width(), middle.x + radius)):
			var color: Color = frame.get_pixel(x, y)
			var before: Color = reference.get_pixel(x, y)
			if color.r > 0.64 and color.g > 0.33 and color.r - before.r > 0.24:
				pixels.append(Vector2i(x, y))
				bounds = bounds.expand(Vector2i(x, y))
	var span: float = float(bounds.size.x) / height
	var fill: float = float(pixels.size()) / maxi(1, bounds.get_area())
	var wings: int = 0
	var weighted: float = 0.0
	for point: Vector2i in pixels:
		if absi(point.x - middle.x) >= bounds.size.x * 0.32:
			wings += 1
			weighted += bounds.get_center().y - point.y
	var lift: float = weighted / maxi(1, wings * bounds.size.y)
	u.data[tag] = {
		"pixels": pixels.size(),
		"bounds": str(bounds),
		"span": span,
		"fill": fill,
		"lift": lift,
	}
	u.check(lift > 0.05, tag + " feather tips above the downward notch " + str(lift))
	u.check(bounds.position.y > height * 0.11, tag + " clear of objective")
	u.check(span > 0.045 and span < 0.119, tag + " crown width " + str(span))
	u.check(fill > 0.10 and fill < 0.65, tag + " open centre " + str(fill))
