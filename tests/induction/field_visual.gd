extends "res://tests/d54/m1_check.gd"
## Render-only isolated fixture. Real mission prefabs are held on their marks.
## Test-only portrait lights stay off for every performance sample.

const KINDS: Array[StringName] = [&"xeno", &"spitter", &"bloater", &"elite"]
const SHELLS: Array[String] = [
	"Model/CombMount/BoneCombs", "Model/GillMount/GillFans",
	"Model/CoreBone/RibCage", "Model/MantleAnchor/Mantle",
]
const HEIGHTS: Array[float] = [1.85, 1.74, 1.47, 2.8]
const FIXTURES: Array[String] = [
	"Gallery/BalconyTrim", "Gallery/Threshold", "Gallery/Amber", "Sanctum/RelayWash",
]
var rig: Node3D
var lens: Camera3D
var cast_members: Array[Node3D] = []


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/visual")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "field_visual requires a rendered window")
		u.finish("FIELD_VISUAL_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	for frame in 800:
		if not game.boot_loading():
			break
		await process_frame
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	await u.frames(22)
	level.get_node("Orders").skip()
	await u.frames(5)
	u.check(not paused, "orders released camera")
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	rig = (load("res://tests/induction/field_visual.tscn") as PackedScene).instantiate() as Node3D
	level.add_child(rig)
	lens = rig.get_node("Camera") as Camera3D
	lens.make_current()
	var aspect: float = float(root.size.x) / float(root.size.y)
	lens.position.z = 5.0 / (aspect * tan(deg_to_rad(lens.fov / 2.0)))
	lens.look_at(rig.global_position + Vector3.UP * 1.27)
	u.data["viewport"] = [root.size.x, root.size.y]
	for i in KINDS.size():
		var at := rig.global_position + Vector3([-3.55, -1.4, 0.74, 3.12][i], 0.0, 0.0)
		var actor: Node3D = mission._spawn_enemy(at, KINDS[i], &"inspection", false)
		actor.set_physics_process(false)
		actor.look_at(Vector3(lens.global_position.x, at.y, lens.global_position.z))
		cast_members.append(actor)
	await u.frames(8)
	await _check_rigs()
	var original: StringName = game.graphics.setting
	for tier: StringName in [&"low", &"medium", &"high"]:
		await _sample_tier(tier)
	rig.get_node("PortraitLights").show()
	await u.frames(4)
	await u.screenshot("lineup")
	for i in KINDS.size():
		for actor: Node3D in cast_members:
			actor.visible = actor == cast_members[i]
		var subject: Node3D = cast_members[i]
		subject.global_position = rig.global_position
		subject.rotation.y = PI + deg_to_rad(22.0)
		var center := rig.global_position + Vector3.UP * HEIGHTS[i] * 0.51
		lens.global_position = center + Vector3(0.0, -0.12, HEIGHTS[i] * 1.97)
		lens.look_at(center)
		await u.frames(5)
		await u.screenshot("portrait_%s" % KINDS[i])
	game.graphics.apply(original)
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_VISUAL_RESULT")


func _check_rigs() -> void:
	var first: Array[Transform3D] = []
	for phase in [0.07, 0.49]:
		for actor: Node3D in cast_members:
			var anim: AnimationPlayer = actor.get_node("Model/AnimationPlayer")
			anim.pause()
			anim.seek(anim.get_animation(&"idle").length * phase, true)
		await u.frames(3)
		for i in KINDS.size():
			var actor: Node3D = cast_members[i]
			var shell: MeshInstance3D = actor.get_node_or_null(SHELLS[i]) as MeshInstance3D
			u.check(shell != null and shell.is_visible_in_tree(), "%s shell in scene" % KINDS[i])
			if shell == null:
				return
			var mount: BoneAttachment3D = shell.get_parent() as BoneAttachment3D
			var skel: Skeleton3D = actor.get_node("Model/Model/Armature/Skeleton3D")
			var bone: int = skel.find_bone(mount.bone_name)
			u.check(bone >= 0 and mount.bone_idx == bone, "%s bone" % KINDS[i])
			if bone < 0:
				return
			var pose: Transform3D = skel.global_transform * skel.get_bone_global_pose(bone)
			var error: float = pose.origin.distance_to(mount.global_position)
			var scale_x: float = shell.global_basis.x.length()
			u.check(error < 0.01 and scale_x > 0.6 and scale_x < 1.5, "%s attachment error %.5f scale %.2f" % [KINDS[i], error, scale_x])
			if first.size() < KINDS.size():
				first.append(shell.global_transform)
			else:
				u.data["%s_pose_changed" % KINDS[i]] = not first[i].is_equal_approx(shell.global_transform)
				u.data["%s_scale" % KINDS[i]] = scale_x
				u.check(lens.is_position_in_frustum(shell.global_position), "%s framed" % KINDS[i])


func _sample_tier(tier: StringName) -> void:
	game.graphics.apply(tier)
	await u.frames(5)
	var shown: int = 0
	for path in FIXTURES:
		if level.get_node(path).is_visible_in_tree():
			shown += 1
	var expected: int = {&"low": 0, &"medium": 3, &"high": 4}[tier]
	u.check(shown == expected, "%s fixtures %d/%d" % [tier, shown, expected])
	var lights: Array = _lights_in_view(lens)
	u.check(lights[0] <= 32, "%s visible lights %d" % [tier, lights[0]])
	var calls: Array[int] = []
	for frame in 12:
		await RenderingServer.frame_post_draw
		calls.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
	calls.sort()
	u.data[tier] = {"fixtures": shown, "lights_in_view": lights[0], "lights_total": lights[1],
		"draw_calls_median": calls[6], "draw_calls_max": calls.back()}
	print("FIELD_VISUAL_TIER ", tier, " ", u.data[tier])
	await u.screenshot("scene_%s" % tier)
