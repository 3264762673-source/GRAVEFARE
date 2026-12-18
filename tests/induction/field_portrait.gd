extends SceneTree
## Sample the actual modified pose, including instant seeks to each expression.
## A graphical run also records the menu as shown after the full boot sequence.

const Util := preload("res://tests/doom/check_util.gd")
const BACKDROP := "res://game/v2/menu/MenuBackdrop.tscn"
const MOUNTS: Array[String] = ["Helm", "Plate", "BolterAttach", "SwordAttach"]
const SHOTS := { 0: "greeting", 25: "gallery", 71: "listen", 97: "settle" }
const MARKER := "FIELD_PORTRAIT_RESULT"

var _u: RefCounted
var _stage: Node3D
var _rig: Skeleton3D
var _camera: Camera3D
var _updates: int
var _drift: float
var _angle: float
var _min_yaw: float = 180.0
var _max_yaw: float = -180.0
var _height: float = INF
var _tip_distance: float = INF
var _in_frame: bool = true
var _origins: Dictionary[StringName, Vector3] = {}
var _foot_drift: float
var _clearance: float = INF
var _bottom: float
var _right: float


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	_u = Util.new(self)
	var headless: bool = DisplayServer.get_name() == "headless"
	if _u.out_dir.is_empty():
		var mode: String = "pose" if headless else str(root.size.x)
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/portrait").path_join(mode)
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	if headless:
		# The standalone dummy display always starts at 64x64.
		root.size = Vector2i(1280, 720)
		_stage = load(BACKDROP).instantiate()
		root.add_child(_stage)
		_stage.set("staged_boot", true)
		_stage.call(&"activate")
		_u.check(not _stage.get_node("Marine").visible, "staged entrance")
		_stage.call(&"reveal_all")
	else:
		await _u.enter_main(false)
		var game: Node = _u.game_root()
		for i in 1200:
			if not game.boot_loading():
				break
			await process_frame
		_stage = game.menus.menu_backdrop()
		_u.check(not game.boot_loading() and game.menus.main_menu_visible(), "actual menu visible")
		_u.data["reveal_frames"] = game.boot_frames.filter(
				func(row: Array) -> bool: return String(row[0]).begins_with("set:")
		)
		await _u.frames(20)
		await _u.screenshot("menu")
	_rig = _stage.get_node("Marine/Model/Armature/Skeleton3D")
	_camera = _stage.get_node("Camera")
	var skin: MeshInstance3D = _rig.get_node("char1")
	var idle: AnimationPlayer = _stage.get_node("Marine/AnimationPlayer")
	_u.check(
			skin.mesh.resource_path.ends_with("performer.res") and skin.skin != null,
			"fitted gloves"
	)
	_u.check(_stage.call(&"light_count") == 8, "unchanged light budget")
	_u.check(root.get_camera_3d() == _camera, "menu camera")
	_u.check(
			idle.is_playing()
			and idle.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL,
			"planted portion of idle"
	)
	for mount: String in MOUNTS:
		var socket: BoneAttachment3D = _rig.get_node(mount)
		_u.check(socket.is_visible_in_tree() and socket.bone_idx >= 0, mount)
	_stage.set_process(false)
	_rig.skeleton_updated.connect(_observe)
	var views: Array[Vector2i] = [root.size]
	if headless:
		views.append_array([Vector2i(1024, 768), Vector2i(1600, 1000), Vector2i(844, 390)])
	for size: Vector2i in views:
		if headless:
			root.size = size
			await process_frame
		for frame in 121:
			_stage.set("_t", frame * 0.1)
			_stage.call(&"_process", 0.0)
			await process_frame
			if not headless and SHOTS.has(frame):
				await _u.screenshot(SHOTS[frame])
	_rig.skeleton_updated.disconnect(_observe)
	_u.data["viewports"] = views
	_u.data["samples"] = _updates
	_u.data["max_deviation_deg"] = _angle
	_u.data["yaw_degrees"] = [_min_yaw, _max_yaw]
	_u.data["attachment_error_m"] = _drift
	_u.data["tip_distance_m"] = _tip_distance
	_u.data["height_share"] = _height
	_u.data["foot_drift_m"] = _foot_drift
	_u.data["blade_clearance_m"] = _clearance
	_u.data["blade_right"] = _right
	_u.data["blade_bottom"] = _bottom
	_u.check(_updates >= 120 * views.size(), "skeleton sampled")
	_u.check(_angle < 48.0, "visor remains readable in every pose")
	_u.check(_max_yaw - _min_yaw > 26.0, "distinct glances")
	_u.check(_drift < 0.002, "all four sockets follow modified bones")
	_u.check(_foot_drift < 0.02, "boot tips stay planted")
	_u.check(_tip_distance > 0.2, "props hang below the hands")
	_u.check(_clearance > 0.01, "blade clears the stone")
	_u.check(_bottom < 0.97 and _right < 0.98, "blade fits landscape frame")
	_u.check(_height > 0.60 and _in_frame, "visor and breastplate clear both menu and frame")
	if headless:
		_stage.call(&"deactivate")
		_stage.queue_free()
	else:
		current_scene.queue_free()
	await process_frame
	await process_frame
	_u.finish(MARKER)


func _observe() -> void:
	_updates += 1
	var view: Vector2 = root.get_visible_rect().size
	for path: String in MOUNTS:
		var socket: BoneAttachment3D = _rig.get_node(path)
		var pose: Transform3D = _rig.get_bone_global_pose(socket.bone_idx)
		var delta: float = socket.position.distance_to(pose.origin)
		_drift = maxf(_drift, delta * _rig.global_basis.x.length())
	for joint: StringName in [&"LeftToeBase", &"RightToeBase"]:
		var contact: Vector3 = _rig.to_global(
				_rig.get_bone_global_pose(_rig.find_bone(joint)).origin
		)
		if not _origins.has(joint):
			_origins[joint] = contact
		_foot_drift = maxf(_foot_drift, contact.distance_to(_origins[joint]))
	var head: int = _rig.find_bone("Head")
	var pose: Transform3D = _rig.get_bone_global_pose(head)
	var rest: Basis = _rig.get_bone_global_rest(head).basis
	var visor: Vector3 = (
			_rig.global_basis
			* pose.basis
			* rest.inverse()
			* Vector3.BACK
	).normalized()
	var eye: Vector3 = _rig.to_global(pose.origin)
	var look: Vector3 = eye.direction_to(_camera.global_position)
	_angle = maxf(_angle, rad_to_deg(look.angle_to(visor)))
	var axis: Vector3 = _camera.global_basis.inverse() * visor
	var yaw: float = rad_to_deg(atan2(axis.x, axis.z))
	_min_yaw = minf(_min_yaw, yaw)
	_max_yaw = maxf(_max_yaw, yaw)
	for path: String in ["Helm/Lantern", "Plate/Belltower"]:
		var fitting: MeshInstance3D = _rig.get_node(path)
		var point: Vector3 = fitting.to_global(fitting.get_aabb().get_center())
		var screen: Vector2 = _camera.unproject_position(point) / view
		if not fitting.is_visible_in_tree() or not Rect2(0.55, 0.08, 0.37, 0.73).has_point(screen):
			_in_frame = false
	var top: Vector3 = _rig.to_global(_rig.get_bone_global_pose(_rig.find_bone("head_end")).origin)
	var base: Vector3 = _stage.get_node("Marine").global_position
	var head_y: float = _camera.unproject_position(top + Vector3.UP * 0.12).y
	_height = minf(_height, (_camera.unproject_position(base).y - head_y) / view.y)
	for pair: Array in [
		["BolterAttach", "Grip/Bolter/Muzzle"],
		["SwordAttach", "Grip/Chainsword/BladeEdge"],
	]:
		var hand: Node3D = _rig.get_node(pair[0])
		var tip: Node3D = hand.get_node(pair[1])
		_tip_distance = minf(_tip_distance, hand.global_position.y - tip.global_position.y)
	var teeth: MeshInstance3D = _rig.get_node("SwordAttach/Grip/Chainsword/ChainAxis/Chain/Teeth")
	var floor_y: float = _stage.get_node("Floor").global_position.y
	var box: AABB = teeth.get_aabb()
	for i in 8:
		var vertex: Vector3 = teeth.to_global(box.get_endpoint(i))
		var uv: Vector2 = _camera.unproject_position(vertex) / view
		_clearance = minf(_clearance, vertex.y - floor_y)
		_bottom = maxf(_bottom, uv.y)
		_right = maxf(_right, uv.x)
