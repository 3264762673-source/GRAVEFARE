extends Node3D
## The elevated quay is isolated from the hall behind the menu. A mirrored
## camera draws the platform, actor and skyline into the wet floor texture.
## Activation owns the main camera while the game is paused. Deactivation
## restores the game camera and retires the reflection viewport.

## Slow push-pull of the camera along its view axis ("breathing"), metres and seconds.
@export var breathe_distance: float = 0.15
@export var breathe_period: float = 8.0
## At 4:3 leave enough room for the blade and keep the visor on the right third.
@export var tablet_offset: Vector3 = Vector3(0.54, 0.0, 0.31)
## Clip the marine loops while the menu shows (V2-MARINE library).
@export var idle_animation: StringName = &"idle"
## Retain the planted opening and closing poses of the idle. Its middle
## contains a full turn away from the camera, suited to a different shot.
@export_range(0.0, 0.2, 0.005) var idle_window: float = 0.088
@export_range(2.0, 7.0, 0.1) var breath_seconds: float = 3.8
## Reflection render size relative to the window (1 = full resolution).
@export_range(0.25, 1.0) var reflection_scale: float = 0.5
## Hall warm-up: the chapel set hides the hall, so its materials would first draw (and compile) on
## the frame after Start mission. `HallWarm` renders the hall offscreen for `warm_frames` frames
## per pose, starting `warm_delay` frames after the menu opens (0: inside the menu-open frames that
## already compile the backdrop, so the idle menu does not hitch): first `warm_view` (backdrop-local,
## the pre-D40 menu view up the nave), then the IntroShot camera of the level when it exists.
@export var warm_view: Transform3D = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0.9986, 0.0523), Vector3(0, -0.0523, 0.9986)), Vector3(-0.1, 1.2, -0.8))
@export var warm_frames: int = 4
@export var warm_delay: int = 3

@onready var camera: Camera3D = $Camera
@onready var marine: Node3D = get_node_or_null(^"Marine")
@onready var _idle: AnimationPlayer = get_node_or_null(^"Marine/AnimationPlayer")
@onready var _pose: SkeletonModifier3D = get_node_or_null(^"Marine/Model/Armature/Skeleton3D/ArmsOutPose")
@onready var floor_mesh: MeshInstance3D = $Floor
@onready var reflection: SubViewport = $Reflection
@onready var reflection_camera: Camera3D = $Reflection/Camera
@onready var hall_warm: SubViewport = $HallWarm
@onready var hall_warm_camera: Camera3D = $HallWarm/Camera

var _base: Transform3D
var _frame_offset: Vector3
var _t: float = 0.0
var _previous: Camera3D
var _frame: int = 0
var _warmed: bool = false
## D40-MENUFIX: set by the game root for the cold launch; activate() then hides the staged parts
## and the boot reveals them one per drawn frame (reveal_next) and drives HallWarm (warm_hall).
var staged_boot: bool = false
var _staged: Array[Node3D] = []
var _staged_total: int = 0
var last_revealed: StringName = &""


func _ready() -> void:
	_base = camera.transform
	# The floor sits on its own render layer (scene value) so the mirrored camera can skip it.
	reflection_camera.cull_mask = camera.cull_mask & ~floor_mesh.layers
	var mat := floor_mesh.get_active_material(0) as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter(&"reflection_texture", reflection.get_texture())
	set_process(false)


## The streamed copy stores the same subtree under a temporary scene root.
## Resolve the pose before attaching so an incomplete display cannot break input.
func attach_showcase(scene: PackedScene) -> void:
	if marine != null or not is_inside_tree() or not is_processing():
		return
	var wrapper := scene.instantiate()
	if wrapper == null:
		return
	var actor := wrapper.get_node_or_null(^"Marine") as Node3D
	var idle := wrapper.get_node_or_null(^"Marine/AnimationPlayer") as AnimationPlayer
	var pose := wrapper.get_node_or_null(^"Marine/Model/Armature/Skeleton3D/ArmsOutPose") as SkeletonModifier3D
	if actor == null or idle == null or pose == null or not idle.has_animation(idle_animation):
		wrapper.free()
		return
	wrapper.remove_child(actor)
	wrapper.free()
	marine = actor
	_idle = idle
	_pose = pose
	add_child(marine)
	move_child(marine, $Lights.get_index())
	_play_idle()


func _play_idle() -> void:
	if _idle != null and _idle.has_animation(idle_animation):
		_idle.play(idle_animation)
		_sample_idle(_t)


## Make the backdrop camera current; the camera that was current is restored by deactivate().
func activate() -> void:
	var current := get_viewport().get_camera_3d()
	_previous = current if current != camera else null
	camera.current = true
	_play_idle()
	_fit_reflection()
	if not get_viewport().size_changed.is_connected(_fit_reflection):
		get_viewport().size_changed.connect(_fit_reflection)
	reflection_camera.current = true
	reflection.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_frame = 0
	if staged_boot:
		_stage_parts()
	set_process(true)


func deactivate() -> void:
	set_process(false)
	reflection.render_target_update_mode = SubViewport.UPDATE_DISABLED
	hall_warm.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if get_viewport().size_changed.is_connected(_fit_reflection):
		get_viewport().size_changed.disconnect(_fit_reflection)
	camera.transform = _base
	if camera.current:
		camera.current = false
	if is_instance_valid(_previous) and _previous.is_inside_tree():
		_previous.current = true
	_previous = null


## Spot and omni lights of this backdrop that are visible (the Compatibility renderer draws at most
## 32 per view; the hall's own lights sit 30 m below, outside this camera's frustum).
func light_count() -> int:
	var n := 0
	for node in find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if not (light is DirectionalLight3D) and light.is_visible_in_tree() and light.light_energy > 0.0:
			n += 1
	return n


func _process(delta: float) -> void:
	# Keep the initial camera pose reproducible while hidden. Its frustum is
	# part of the SDK plan fingerprint. Animate normally from the first reveal.
	if not staged_boot:
		_t += delta
	if marine != null and marine.visible and _idle.is_playing():
		_sample_idle(_t)
	_frame_camera()
	if not _warmed and not staged_boot:
		_warm_step()


func _sample_idle(seconds: float) -> void:
	var phase: float = TAU * seconds / maxf(breath_seconds, 0.1)
	var offset: float = idle_window * sin(phase)
	_pose.call(&"perform", seconds, phase)
	_idle.seek(fposmod(offset, 1.0) * _idle.current_animation_length, true)


## Staged boot: hide the set's part groups, the marine, the floor and the embers; the reflection
## pass waits until the floor is revealed. Order = reveal order (cheap shell first).
func _stage_parts() -> void:
	_staged.clear()
	var set_root := get_node_or_null(^"Set")
	if set_root != null:
		for child in set_root.get_children():
			if child is Node3D and (child as Node3D).visible:
				_staged.append(child as Node3D)
	# The lit fittings use a different shader from the skinned performer.
	for path in [^"Floor", ^"Marine", ^"Marine/Model/Armature/Skeleton3D/Helm",
			^"Marine/Model/Armature/Skeleton3D/Plate", ^"Marine/Model/Armature/Skeleton3D/Gorget",
			^"Marine/Model/Armature/Skeleton3D/Harness", ^"Embers"]:
		var node := get_node_or_null(path) as Node3D
		if node != null and node.visible:
			_staged.append(node)
	for node in _staged:
		node.visible = false
	_staged_total = _staged.size()
	reflection.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_warmed = true


## Reveal the next staged part; false when none is left.
func reveal_next() -> bool:
	if _staged.is_empty():
		return false
	var node: Node3D = _staged.pop_front()
	if is_instance_valid(node):
		node.visible = true
		last_revealed = node.name
		if node == floor_mesh:
			reflection.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	return true


## Share of the staged parts already revealed (0..1).
func reveal_share() -> float:
	return 1.0 - float(_staged.size()) / float(maxi(_staged_total, 1))


func reveal_all() -> void:
	while reveal_next():
		pass
	if is_inside_tree() and camera.current:
		reflection.render_target_update_mode = SubViewport.UPDATE_ALWAYS


## Staged boot: offscreen hall view. 1 = intro camera pose, 0 = nave pose (warm_view), -1 = off.
func warm_hall(pose: int) -> void:
	if pose < 0:
		hall_warm.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	var intro := get_parent().get_node_or_null(^"IntroShot/Camera") as Camera3D if get_parent() != null else null
	if pose == 1 and intro != null:
		hall_warm_camera.global_transform = intro.global_transform
		hall_warm_camera.fov = intro.fov
	else:
		hall_warm_camera.global_transform = global_transform * warm_view
	hall_warm_camera.current = true
	hall_warm.render_target_update_mode = SubViewport.UPDATE_ALWAYS


## One frame of the offscreen hall warm-up (see warm_view); runs once per backdrop instance.
func _warm_step() -> void:
	_frame += 1
	var step := _frame - warm_delay
	if step < 0:
		return
	var intro := get_parent().get_node_or_null(^"IntroShot/Camera") as Camera3D if get_parent() != null else null
	if step == 0:
		hall_warm_camera.global_transform = global_transform * warm_view
		hall_warm_camera.current = true
		hall_warm.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	elif step == warm_frames and intro != null:
		hall_warm_camera.global_transform = intro.global_transform
		hall_warm_camera.fov = intro.fov
	elif step >= warm_frames * (2 if intro != null else 1):
		hall_warm.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_warmed = true


## Same aspect as the window so the floor shader can sample the reflection in screen space.
func _fit_reflection() -> void:
	var size := get_viewport().get_visible_rect().size * reflection_scale
	reflection.size = Vector2i(maxi(int(size.x), 16), maxi(int(size.y), 16))
	var aspect: float = size.x / maxf(size.y, 1.0)
	_frame_offset = tablet_offset * clampf(inverse_lerp(16.0 / 9.0, 4.0 / 3.0, aspect), 0.0, 1.0)
	_frame_camera()


func _frame_camera() -> void:
	var k: float = sin(_t * TAU / maxf(breathe_period, 0.1))
	camera.transform = _base.translated_local(_frame_offset + Vector3.FORWARD * breathe_distance * k)
	_mirror()


## Mirror the menu camera about the floor plane. The up axis is negated to keep a right-handed
## basis, so the image is upside down; the floor shader flips SCREEN_UV.y back.
func _mirror() -> void:
	var h := floor_mesh.global_position.y
	var t := camera.global_transform
	var flip := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1))
	var b := flip * t.basis
	b = Basis(b.x, -b.y, b.z)
	reflection_camera.global_transform = Transform3D(b, Vector3(t.origin.x, 2.0 * h - t.origin.y, t.origin.z))
	reflection_camera.fov = camera.fov
	reflection_camera.near = camera.near
	reflection_camera.far = camera.far
