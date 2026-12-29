extends TextureRect
## A live portrait uses the same performer, helm and skinned gauntlet as the
## cutscene. Update only the small result viewport, and stop on dismissal.

@export_range(12.0, 60.0, 1.0) var rate: float = 24.0
@export_range(0.0, 2.0, 0.05) var reveal_seconds: float = 0.84

var _home: bool
var _clock: float
var _next: float

@onready var _turn: Control = $Turn
@onready var _view: SubViewport = $Print
@onready var _lens: Camera3D = $Print/Lens
@onready var _wide: float = _lens.fov
@onready var _body: Node3D = $Print/Shift
@onready var _key: OmniLight3D = $Print/Key
@onready var _edge: OmniLight3D = $Print/Rim
@onready var _clip: AnimationPlayer = $Print/Shift/Marine/AnimationPlayer
@onready var _rig: Skeleton3D = $Print/Shift/Marine/Model/Armature/Skeleton3D
@onready var _acting: SkeletonModifier3D = _rig.get_node("Acting")
var _hand: Node3D
var _loading_detail := false
@onready var _contact: Node3D = $Print/Contact
var _signal: Node3D
@onready var _banner: Node3D = _rig.get_node("Plate/Pennant")


func _ready() -> void:
	texture = _view.get_texture()
	_clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	visibility_changed.connect(_visibility)
	_visibility()


func _process(delta: float) -> void:
	_turn.integrate(minf(delta, 0.075))
	_clock += minf(delta, 0.075)
	if _clock >= _next:
		_pose(_clock)
		_next = _clock + 1.0 / rate - 0.002


func _visibility() -> void:
	var live: bool = is_visible_in_tree()
	set_process(live)
	_body.visible = live
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if live:
		_clock = 0.0
		_next = 0.0
		_request_detail()
		_clip.play(&"idle_look")
		_clip.advance(0.0)
		_pose(0.0)
	else:
		if is_instance_valid(_hand):
			_hand.reset()
		if is_instance_valid(_signal):
			_signal.reset()
		_contact.reset()
		_clip.stop()


# The score, all three actions and the base animated portrait are local.
# Loading the additional wrist and radio in the scene file would require
# the final chapter's resources before even the first win could appear.
func _request_detail() -> void:
	if is_instance_valid(_hand) or _loading_detail:
		return
	var delivery := get_tree().get_first_node_in_group(&"field_delivery")
	if delivery != null:
		_loading_detail = true
		var available: bool = await delivery.request_portrait()
		_loading_detail = false
		if not available or not is_inside_tree() or not is_visible_in_tree():
			return
	for file: String in ["res://assets/models/SeventhHarness/ReachBody.res",
			"res://assets/models/Spanwatch/ReachFittings.res", "res://effects/seven_signal/Shutters.res"]:
		if not ResourceLoader.exists(file):
			return
	var hand_scene := load("res://game/seven/harness/HandAct.tscn") as PackedScene
	var signal_scene := load("res://effects/seven_signal/Answer.tscn") as PackedScene
	if hand_scene == null or signal_scene == null:
		return
	_hand = hand_scene.instantiate() as Node3D
	_signal = signal_scene.instantiate() as Node3D
	if _hand == null or _signal == null:
		if _hand != null:
			_hand.free()
		if _signal != null:
			_signal.free()
		return
	_contact.reset()
	_rig.add_child(_hand)
	_rig.add_child(_signal)


func set_station(home: bool) -> void:
	_home = home
	_key.light_color = Color("ffd8b1") if home else Color("b4d6ed")
	_edge.light_color = Color("ffae6b") if home else Color("56b9ff")
	if is_visible_in_tree():
		_pose(_clock)


func _pose(t: float) -> void:
	var appear: float = smoothstep(0.03, maxf(0.04, reveal_seconds), t)
	var gesture: float = smoothstep(0.08, 0.91, t)
	var release: float = smoothstep(1.66, 3.9, t)
	var hold: float = 1.0 - smoothstep(3.9, 5.36, t)
	var breath: float = sin(1.78 * t)
	var scan: float = sin(0.69 * t)
	var u: float = clampf(t / 4.65, 0.0, 1.0)
	var key: StringName = &"home" if _home else &"promise"
	# Return from the long look, then settle into a quiet moving hold.
	var start: float = 16.0 if _home else -44.0
	var end: float = 3.0 if _home else -14.0
	(
			_body.rotation.y
	) = deg_to_rad(lerpf(start, end, gesture * 0.54 + release * 0.46) + 2.2 * scan) + _turn.yaw
	_body.position.y = 0.005 * breath
	_acting.influence = 0.36 + hold * 0.64
	_clip.seek(3.67 + 0.17 * sin(0.89 * t), true)
	_acting.call(&"sample_role", key, u * 4.65, 4.65, 0.82 + 0.17 * u + 0.038 * breath)
	if is_instance_valid(_hand):
		_hand.frame(key, u)
	if is_instance_valid(_signal):
		_signal.frame(key, u)
	_contact.frame(key, u)
	_banner.seek(t)
	var pull: float = 0.29 * appear + 0.11 * release
	var eye := Vector3(-0.045 + 0.09 * scan, 1.34 + 0.06 * appear, -3.05 + pull)
	var detail: float = _turn.focus
	_lens.fov = lerpf(_wide, 29.0, detail)
	eye.y += 0.30 * detail
	var aim_y: float = lerpf(1.38 + 0.047 * appear, 1.79, detail)
	_lens.look_at_from_position(eye, Vector3(0.0, aim_y, -0.12))
	_edge.light_energy = 5.3 + 2.4 * appear + 0.31 * sin(t * 0.9)
	modulate.a = appear
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE


func frame_in(box: Rect2) -> void:
	var aspect: float = float(_view.size.x) / float(_view.size.y)
	var height: float = minf(box.size.y, box.size.x / aspect)
	size = Vector2(height * aspect, height)
	position = box.get_center() - size * 0.5
