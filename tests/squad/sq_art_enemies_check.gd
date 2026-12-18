extends SceneTree
## SQ-ART-ENEMIES wrapper check: loads the seven enemy wrapper scenes, verifies
## required anchors, AnimationPlayer clips, measured height and facing (-Z), plays
## every clip once, and (when rendering) saves a size-comparison lineup.
## engine-cli check run --project <root> --script <root>/tests/squad/sq_art_enemies_check.gd [--headless]
## Prints: SQ_ART_ENEMIES_RESULT checks=N failures=M

const SPECS := {
	"ENM-SQ-IMP": {"height": 0.8, "hover": 0.0, "anchors": ["Rig/HeadAnchor"], "clips": ["clips/idle", "clips/move", "clips/windup", "clips/attack", "clips/hit"]},
	"ENM-SQ-FLY": {"height": 0.8, "hover": 2.6, "anchors": ["Rig/HeadAnchor"], "clips": ["clips/idle", "clips/move", "clips/windup", "clips/attack", "clips/hit"]},
	"ENM-SQ-KEYBOARD": {"height": 2.0, "hover": 0.0, "anchors": ["Model/Armature/Skeleton3D/HeadAttach/HeadAnchor"], "clips": ["clips/idle", "clips/move", "clips/windup", "clips/attack_laser", "clips/attack_slam", "clips/hit"]},
	"ENM-SQ-ADMIN": {"height": 2.0, "hover": 0.0, "anchors": ["Model/Armature/Skeleton3D/HeadAttach/HeadAnchor", "Model/Armature/Skeleton3D/Spine02Attach/RouterAnchor"], "clips": ["clips/idle", "clips/move", "clips/windup", "clips/attack_link", "clips/shield_brace", "clips/hit"]},
	"ENM-SQ-COLOSSUS": {"height": 5.0, "hover": 0.0, "anchors": ["Model/Armature/Skeleton3D/HeadAttach/HeadAnchor", "Model/Armature/Skeleton3D/LeftHandAttach/FistAnchor_L", "Model/Armature/Skeleton3D/RightHandAttach/FistAnchor_R"], "clips": ["clips/idle", "clips/move", "clips/windup", "clips/attack_pound", "clips/attack_charge", "clips/hit"]},
	"ENM-SQ-TRENDING": {"height": 10.0, "hover": 0.0, "anchors": ["Model/Armature/Skeleton3D/HeadAttach/HeadAnchor", "Model/Armature/Skeleton3D/LeftHandAttach/FistAnchor_L", "Model/Armature/Skeleton3D/RightHandAttach/FistAnchor_R"], "clips": ["clips/idle", "clips/move", "clips/attack_slam", "clips/attack_missiles", "clips/attack_summon", "clips/attack_sweep", "clips/hit"]},
	"ENM-SQ-ALGORITHM": {"height": 10.0, "hover": 4.0, "anchors": ["Rig/EyeAnchor", "Rig/HeadAnchor"], "clips": ["clips/idle", "clips/move", "clips/windup", "clips/attack_ring_spin", "clips/attack_tentacle_lash", "clips/attack_summon", "clips/hit"]},
}

var _checks := 0
var _failures := 0
var _facts := {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("SQ_ART_ENEMIES_FAIL ", what)


func _bounds(n: Node, acc: Array) -> void:
	if n is MeshInstance3D and n.mesh != null and n.is_visible_in_tree():
		var mi: MeshInstance3D = n
		if mi.skin != null and mi.skeleton != NodePath():
			# Skinned: measure deformed vertices with the current pose.
			var skel: Skeleton3D = mi.get_node(mi.skeleton)
			var arrays: Array = mi.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var per: int = bones.size() / verts.size()
			var mn := Vector3(INF, INF, INF)
			var mx := -mn
			var step: int = maxi(1, verts.size() / 1500)
			for i in range(0, verts.size(), step):
				var p := Vector3.ZERO
				for k in per:
					var w: float = weights[i * per + k]
					if w <= 0.0:
						continue
					var bind_i: int = bones[i * per + k]
					var bone: int = mi.skin.get_bind_bone(bind_i)
					if bone < 0:
						bone = skel.find_bone(mi.skin.get_bind_name(bind_i))
					p += w * (skel.global_transform * skel.get_bone_global_pose(bone) * mi.skin.get_bind_pose(bind_i) * verts[i])
				mn = mn.min(p)
				mx = mx.max(p)
			acc.append(AABB(mn, mx - mn))
		else:
			acc.append(mi.global_transform * mi.get_aabb())
	for c in n.get_children():
		_bounds(c, acc)


func _aabb(n: Node) -> AABB:
	var acc: Array = []
	_bounds(n, acc)
	var a: AABB = acc[0]
	for b in acc:
		a = a.merge(b)
	return a


func _run() -> void:
	var rendering: bool = DisplayServer.get_name() != "headless"
	var x := 0.0
	var placed: Array = []
	for id in SPECS.keys():
		var spec: Dictionary = SPECS[id]
		var path := "res://assets/models/%s/%s.tscn" % [id, id]
		var packed: PackedScene = load(path)
		_check(packed != null, id + " wrapper loads")
		if packed == null:
			continue
		var inst: Node3D = packed.instantiate()
		root.add_child(inst)
		await process_frame
		var player: AnimationPlayer = inst.get_node_or_null("AnimationPlayer")
		_check(player != null, id + " root AnimationPlayer")
		_check(inst.get_node_or_null("Model") != null or inst.get_node_or_null("Rig/Model") != null, id + " Model node")
		for a in spec["anchors"]:
			_check(inst.get_node_or_null(a) is Marker3D, id + " anchor " + a)
		var clip_facts := {}
		if player != null:
			player.stop()
			for c in spec["clips"]:
				var has: bool = player.has_animation(c)
				_check(has, id + " clip " + c)
				if has:
					clip_facts[c] = player.get_animation(c).length
			_check(player.autoplay == "clips/idle", id + " autoplay idle")
		await process_frame
		var box: AABB = _aabb(inst)
		var h: float = box.size.y
		var hover: float = spec["hover"]
		_check(absf(h - spec["height"]) <= spec["height"] * 0.15, "%s height %.3f vs %.1f" % [id, h, spec["height"]])
		_check(absf(box.position.y - hover) <= maxf(0.05, spec["height"] * 0.05), "%s bottom %.3f vs %.2f" % [id, box.position.y, hover])
		var head_path: String = spec["anchors"][0]
		var head: Marker3D = inst.get_node_or_null(head_path)
		var anchor_pos := Vector3.ZERO
		if head != null:
			anchor_pos = head.global_position - inst.global_position
			# Facing: the face/eye anchor must lie on the -Z half of the body.
			_check(anchor_pos.z < box.get_center().z, "%s face anchor on -Z side (z=%.3f, center z=%.3f)" % [id, anchor_pos.z, box.get_center().z])
		if id == "ENM-SQ-ADMIN":
			var router: Marker3D = inst.get_node_or_null(spec["anchors"][1])
			if router != null:
				_check(router.global_position.z > box.get_center().z, "ADMIN router anchor on back (+Z) side")
		# Play every clip once to its middle to catch broken tracks.
		if player != null:
			for c in spec["clips"]:
				if player.has_animation(c):
					player.play(c)
					player.seek(player.get_animation(c).length * 0.5, true)
			player.play("clips/idle")
		_facts[id] = {"height_m": h, "bottom_m": box.position.y, "size_m": [box.size.x, box.size.y, box.size.z], "head_anchor_m": [anchor_pos.x, anchor_pos.y, anchor_pos.z], "clips_s": clip_facts}
		if rendering:
			inst.position.x = x + box.size.x * 0.5
			x += box.size.x + 1.0
			placed.append(inst)
		else:
			inst.queue_free()
	if rendering:
		await _lineup(x)
	print("SQ_ART_ENEMIES_FACTS ", JSON.stringify(_facts))
	print("SQ_ART_ENEMIES_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit()


func _lineup(width: float) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.64, 0.6, 0.72)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.6
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(width + 20.0, 30.0)
	ground.mesh = plane
	ground.position = Vector3(width * 0.5, 0, 0)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.42, 0.24)
	ground.material_override = gm
	root.add_child(ground)
	# 1.7 m hero reference pillar at the left.
	var ref := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.height = 1.7
	cap.radius = 0.25
	ref.mesh = cap
	ref.position = Vector3(-1.0, 0.85, 0)
	root.add_child(ref)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 16.0
	root.add_child(cam)
	cam.position = Vector3(width * 0.5 - 0.5, 7.5, -60.0)
	cam.look_at(Vector3(width * 0.5 - 0.5, 7.0, 0), Vector3.UP)
	cam.make_current()
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var out_dir := OS.get_environment("CHECK_OUT")
	if out_dir.is_empty():
		out_dir = "user://"
	var path := out_dir.path_join("sq_art_enemies_lineup.png")
	root.get_texture().get_image().save_png(path)
	print("SQ_ART_ENEMIES_LINEUP ", path)
