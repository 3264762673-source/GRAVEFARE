extends SceneTree
## D41 hero-model review: neutral front/side/three-quarter renders of the current V2-MARINE
## wrapper, plus the D46 contract facts (height, AABB, 24 bones, the 12 baseline animation
## aliases, the 4 D47-ANIM finisher variants and no retired armour-addon residue).
## Prints D41_MODEL_RESULT checks=N failures=M.

const MARINE := "res://assets/models/V2-MARINE/V2-MARINE.tscn"
const CheckUtil := preload("res://tests/doom/check_util.gd")
const EXPECTED_ALIASES: Array[String] = [
	"block",
	"execution",
	"finisher_alt",
	"finisher_cinematic",
	"finisher_combo",
	"finisher_hammer",
	"finisher_hook",
	"finisher_leap",
	"finisher_stomp",
	"finisher_sweep",
	"idle",
	"idle_look",
	"melee_swing",
	"parry",
	"stance",
	"walk",
	"walk_casual",
	"walk_heavy",
]
const KEY_ALIASES: Array[String] = ["idle", "walk", "block", "parry", "execution"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	world.name = "D41Review"
	root.add_child(world)
	current_scene = world
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.17, 0.19)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.65, 0.7, 0.8)
	e.ambient_light_energy = 1.1
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.0
	env.environment = e
	world.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 35, 0)
	key.light_energy = 2.0
	key.light_color = Color(1.0, 0.92, 0.8)
	key.shadow_enabled = true
	world.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, -140, 0)
	rim.light_energy = 1.0
	rim.light_color = Color(0.45, 0.6, 1.0)
	world.add_child(rim)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20, 20)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.24, 0.25, 0.27)
	gm.roughness = 0.85
	ground.material_override = gm
	world.add_child(ground)
	var marine := (load(MARINE) as PackedScene).instantiate() as Node3D
	world.add_child(marine)
	await process_frame
	await process_frame
	var anim := marine.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim != null:
		var names: Array[String] = []
		for n in anim.get_animation_list():
			names.append(String(n))
		print("D41_ANIMS ", names)
	for ap: AnimationPlayer in marine.find_children("*", "AnimationPlayer", true, false):
		ap.stop()
		ap.active = false
	var skel := marine.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel != null:
		var bones: Array[String] = []
		for i in skel.get_bone_count():
			bones.append("%d:%s parent=%d rest=%s" % [
				i,
				skel.get_bone_name(i),
				skel.get_bone_parent(i),
				str(skel.get_bone_global_rest(i).origin),
			])
		print("D41_BONES ", bones)
		for i in skel.get_bone_count():
			skel.set_bone_pose_position(i, skel.get_bone_rest(i).origin)
			skel.set_bone_pose_rotation(i, skel.get_bone_rest(i).basis.get_rotation_quaternion())
			skel.set_bone_pose_scale(i, skel.get_bone_rest(i).basis.get_scale())
		await process_frame
		await process_frame
		for child in skel.get_children():
			if child is BoneAttachment3D:
				var ba := child as BoneAttachment3D
				print("D41_BA name=", ba.name, " bone=", ba.bone_name, " idx=", ba.bone_idx, " global=", ba.global_transform)
				for pc in ba.get_children():
					if pc is Node3D:
						print("D41_PIECE ", pc.name, " local=", (pc as Node3D).transform, " global=", (pc as Node3D).global_transform)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	cam.fov = 45.0
	# Model bounds: height check for the HD V2-MARINE target and for verifying that the shell
	# follows the skeleton (no piece left at the origin).
	var armor_box := AABB()
	var first := true
	var mesh_nodes: Array[Node] = marine.find_children("*", "MeshInstance3D", true, false)
	for mi: MeshInstance3D in mesh_nodes:
		if not mi.is_visible_in_tree():
			continue
		# Skinned mesh AABBs are in the asset bind space; their node transform carries the glTF
		# armature scale, so multiply by the wrapper Model scale only for a world height.
		var box := mi.get_aabb() if mi.skeleton != NodePath() else mi.global_transform * mi.get_aabb()
		armor_box = box if first else armor_box.merge(box)
		first = false
	var model := marine.get_node_or_null("Model") as Node3D
	var model_scale: float = model.scale.y if model != null else 1.0
	var height_m: float = armor_box.size.y * model_scale
	print("D41_MODEL_AABB size=", armor_box.size, " model_scale=%.4f height_m=%.4f" % [model_scale, height_m])
	# D46 contract: the wrapper must still be the HD V2-MARINE GLB.
	var util := CheckUtil.new(self)
	util.check(model != null, "wrapper has a Model node")
	util.check(is_equal_approx(model_scale, 1.2941176), "Model scale is 1.2941176 (got %.4f)" % model_scale)
	util.check(height_m >= 2.0 and height_m <= 2.4, "world height 2.0-2.4 m (got %.4f)" % height_m)
	util.check(armor_box.size.x > 0.5, "AABB x > 0.5 m (got %.3f)" % armor_box.size.x)
	util.check(armor_box.size.y > 0.5, "AABB y > 0.5 m (got %.3f)" % armor_box.size.y)
	util.check(armor_box.size.z > 0.5, "AABB z > 0.5 m (got %.3f)" % armor_box.size.z)
	var bone_count: int = skel.get_bone_count() if skel != null else 0
	util.check(bone_count == 24, "24 skeleton bones (got %d)" % bone_count)
	var aliases: Array[String] = []
	if anim != null:
		for n in anim.get_animation_list():
			aliases.append(String(n))
	# D47-ANIM extended the HD library from 12 to 16 aliases (4 new finisher variants); the
	# assertion is a floor so later additive aliases do not need a test edit, while every
	# expected alias is still checked individually below.
	util.check(aliases.size() >= 12, "at least 12 animation aliases (got %d)" % aliases.size())
	for alias in EXPECTED_ALIASES:
		util.check(aliases.has(alias), "animation alias present: " + alias)
	for alias in KEY_ALIASES:
		util.check(aliases.has(alias), "key animation alias present: " + alias)
	# D45-MARINE retired the D41/D42 authored armour shell. The wrapper must be the single HD
	# GLB mesh under Model, with no leftover armour nodes or bone-attached add-on pieces.
	util.check(mesh_nodes.size() == 1, "single HD model MeshInstance (got %d)" % mesh_nodes.size())
	var mesh_under_model := false
	if mesh_nodes.size() == 1:
		mesh_under_model = String(marine.get_path_to(mesh_nodes[0])).begins_with("Model/")
	util.check(mesh_under_model, "model mesh lives under Model")
	var residue: Array[String] = []
	for n: Node in marine.find_children("*", "", true, false):
		var node_name := String(n.name).to_lower()
		if "armor" in node_name or "armour" in node_name or "v2-marine-armor" in node_name:
			residue.append(String(marine.get_path_to(n)))
	util.check(residue.is_empty(), "no retired armour-addon residue (found %s)" % str(residue))
	util.check(marine.find_children("*", "BoneAttachment3D", true, false).is_empty(), "no bone-attached armour pieces")
	if skel != null:
		var bone_box := AABB()
		var bone_first := true
		for i in skel.get_bone_count():
			var p := (skel.global_transform * skel.get_bone_global_rest(i)).origin
			var point := AABB(p, Vector3.ZERO)
			bone_box = point if bone_first else bone_box.merge(point)
			bone_first = false
		print("D41_SKELETON_AABB min=", bone_box.position, " size=", bone_box.size)
	print("D41_ARMOR_MESHES nodes=%d" % marine.find_children("*", "MeshInstance3D", true, false).size())
	var views := {
		"front": Vector3(0.0, 1.45, -4.6),
		"three_quarter": Vector3(3.0, 1.55, -3.4),
		"side": Vector3(4.6, 1.45, 0.0),
		"back": Vector3(0.0, 1.45, 4.6),
	}
	var out_dir := OS.get_environment("CHECK_OUT")
	if out_dir.is_empty():
		out_dir = "/tmp"
	for view in views:
		var p: Vector3 = views[view]
		cam.global_position = p
		cam.look_at(Vector3(0, 1.15, 0), Vector3.UP)
		await process_frame
		await process_frame
		await process_frame
		var img := root.get_texture().get_image()
		img.save_png(String(out_dir).path_join("d41_model_%s.png" % view))
		print("D41_SHOT ", out_dir.path_join("d41_model_%s.png" % view))
	# Desaturated silhouette pass of the front view (shape read without the paint).
	cam.global_position = views["front"]
	cam.look_at(Vector3(0, 1.15, 0), Vector3.UP)
	e.adjustment_saturation = 0.0
	e.adjustment_contrast = 1.25
	for i in 4:
		await process_frame
	root.get_texture().get_image().save_png(String(out_dir).path_join("d41_model_silhouette.png"))
	print("D41_SHOT ", out_dir.path_join("d41_model_silhouette.png"))
	# D45-MARINE: the D41/D42 authored armour shell and its material strip were retired when the
	# creator replaced the wrapper with the original Meshy GLB; the render is the GLB material only.
	e.adjustment_saturation = 1.0
	util.finish("D41_MODEL_RESULT")
