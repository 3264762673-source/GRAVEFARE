extends Node3D
## Each order pairs a live skeletal performance with an authored camera path.
## Caption keys are stable across restarts and late language changes.

signal finished()
signal rotation_pause(on: bool)
signal opening_ready()
signal dialogue_hold_changed()

const Story = preload("res://game/induction/last_train_story.gd")
const FORGE_MARKS: Dictionary[int, Vector4] = {
	20: Vector4(19.25, 2, 46, 0),
	21: Vector4(27.2, 5, 13.5, 121),
	22: Vector4(4.5, 0, 4.5, 165),
	23: Vector4(19.5, 0, 22, -22),
	24: Vector4(18, 0, 20.5, 180),
}
const FORGE_LENSES: Dictionary[StringName, Array] = {
	&"steam": [Vector3(20.5, 3.3, 34), Vector3(14.6, 1.15, 25), Vector3(3, 0.45, -1.2)],
	&"deck": [Vector3(20.4, 2.35, 25.45), Vector3(27.8, 2.0, 22), Vector3(1.0, 0.6, 0)],
	&"core": [Vector3(14, 2.9, 36.8), Vector3(18, 6.25, 15.2), Vector3(1.5, 0.7, -2.0)],
	&"gate": [Vector3(18.85, 1.45, 23.7), Vector3(18, 1.5, 17.3), Vector3(-1.6, 0.32, -2)],
}
const LINES := [
	["Fall in", "The belfry is silent. Take the passage on the left.", "Push fully to run · Drag to look", "WASD to move, Shift to sprint"],
	["First contact", "Movement in the gallery. Fire when the reticle turns red.", "Hold Fire and drag to aim", "Hold LMB to fire, move the mouse to track"],
	["Break through", "Melee kills restore armour. Get close to finish a staggered foe.", "Melee kills restore armour", "F for melee. Click to execute when prompted"],
	["Regroup", "An empty magazine reloads automatically. Top up early if needed.", "Auto reload on empty. Tap Reload to top up", "Auto reload on empty. R to top up"],
	["The winch", "Gallery clear. Pull the lit lever on the balcony.", "Approach and tap Use", "Face the lever and press E"],
	["Raise the span", "They heard the winch. Keep your way back clear.", "Strafe and tap Dash to evade", "Strafe and press Space to dash"],
	["Cross over", "Check the far shore. Use the Far Beacon scope.", "Tap Sniper, then hold Aim", "5 to select Far Beacon, hold RMB to scope"],
	["Reconnect", "Bridge secure. Start the relay beneath the bell.", "Face the relay and tap Use", "Press E at the relay"],
	["Stand fast", "Stay near the relay. A brute is coming over the bridge.", "Dash sideways at the warning", "Strafe and press Space at the warning"],
	["Signal sent", "Signal sent. Listen for footsteps on the south bank.", "Turn back toward the bridge", "Turn back toward the bridge"],
	["Last stand", "Keep the bloaters at bay. Clear the south bank.", "Keep your distance. Fire at the sacs", "Keep your distance. Fire at the sacs"],
	["Withdraw", "Rear gate unlocked. Cross the belfry to evacuate.", "Follow the marker to the gate", "Follow the marker to the gate"],
	["Oath kept", "We have your signal. Welcome back.", "Mission complete", "Mission complete"],
]
const CONFIRMATIONS := {
	&"fire": "Target hit",
	&"melee": "Melee hit",
	&"armor": "Melee kill. Armour restored",
	&"reload": "Reload complete",
	&"dodged": "Dodged",
	&"perfect_dodge": "Perfect dash",
}
const ACTIONS: Array[StringName] = [
	&"move", &"fire", &"melee", &"reload", &"interact", &"dodge", &"swap",
	&"interact", &"dodge", &"", &"fire", &"move", &"",
]
const CLIPS: Array[StringName] = [
	&"walk_heavy", &"stance", &"melee_swing", &"idle_look", &"walk", &"walk_heavy",
	&"walk_heavy", &"idle", &"stance", &"idle_look", &"finisher_sweep", &"walk", &"idle_look",
]
# Actor marks on the actual map. W is heading in degrees, facing north at zero.
const MARKS: Array[Vector4] = [
	Vector4(28.5, 0, 43.5, 0), Vector4(11, 0, 38, 0), Vector4(10, 0, 32, -15),
	Vector4(11, 0, 28, 30), Vector4(13, 0, 25.5, -90), Vector4(11, 0, 25, 0),
	Vector4(30, 0, 30, 0), Vector4(30, 0, 15, 0), Vector4(30, 0, 14, 180),
	Vector4(28, 0, 14, -25), Vector4(30, 0, 19, 180), Vector4(30, 0, 14, 0),
	Vector4(27.5, 0, 7.95, 195),
]
# Camera orbit, height and dolly distance at opening and closing.
const IN: Array[Vector3] = [
	Vector3(-33, 0.6, 3.9), Vector3(-44, 1.15, 3.65), Vector3(-38, 1.1, 4.4),
	Vector3(16, 1.28, 2.25), Vector3(-52, 1.5, 2.4), Vector3(-17, 1.55, 3.8),
	Vector3(135, 2.8, 4.0), Vector3(50, 0.9, 3.0), Vector3(23, 1.7, 4.2),
	Vector3(131, 1.05, 2.4), Vector3(22, 1.45, 3.9), Vector3(-148, 2.1, 3.4),
	Vector3(14, 1.22, 2.9),
]
const OUT: Array[Vector3] = [
	Vector3(8, 1.55, 2.86), Vector3(-7, 1.65, 2.72), Vector3(32, 1.5, 3.48),
	Vector3(-15, 1.8, 1.89), Vector3(-14, 1.1, 1.9), Vector3(32, 1.35, 3.4),
	Vector3(171, 1.8, 3.35), Vector3(7, 1.5, 2.28), Vector3(56, 1.55, 3.75),
	Vector3(165, 1.85, 3.2), Vector3(-20, 1.5, 3.65), Vector3(-186, 1.2, 2.4),
	Vector3(-6, 1.85, 1.86),
]
# Cutaways to physical landmarks, framed from walkable space.
const CUT_TIME: float = 0.62
# First frame is the title. Then widen both lenses as the six set pieces
# return. No gameplay camera, viewport or level visibility is modified.
const GALLERY_DEPTHS: Array[float] = [1.4, 4.7, 8.0, 14.0, 23.0]
const HALL_DEPTHS: Array[float] = [1.8, 5.0, 12.0, 17.0, 36.0]
const TITLE_STEPS: int = 16
const INSERTS := {
	0: [Vector3(24.1, 1.75, 40.7), Vector3(22.5, 2.13, 36.285)],
	4: [Vector3(14.1, 1.6, 25.2), Vector3(16.61, 1.12, 25.5)],
	5: [Vector3(30.76, 5.30, 27.35), Vector3(29.87, -1.50, 23.42)],
	7: [Vector3(30, 1.75, 15.3), Vector3(30, 1.95, 10)],
	9: [Vector3(30, 2.35, 17.25), Vector3(30, 6.7, 8)],
	11: [Vector3(27.5, 1.8, 9.2), Vector3(30, 1.65, 6.1)],
}
@export_range(1.2, 4.0) var seconds: float = 2.4
@export_range(0.0, 0.5) var skip_guard: float = 0.18
@export var prepare_opening: bool = true
@export var prepare_damage_edge: bool = true
@export var prepare_relay_glove: bool = true
## Yaw for a single covered pass from the starting position. Zero keeps the forward view.
@export_range(-90.0, 90.0, 1.0) var first_turn_degrees: float = 0.0
## Distant fixtures needed for the last covered draw of the entrance.
@export var entrance_lamps: Array[NodePath] = []
@export var bridge_shade: Texture2D
@export var coolant_source: MeshInstance3D
@onready var _radio: Control = $HudLayer/Film/Radio
@onready var _drama: Node3D = $RailDrama
@onready var _grade: Node = $Grade
@onready var _contact: Node3D = $Contact
@onready var _camera: Camera3D = $Camera
@onready var _film_mask: int = _camera.cull_mask
@onready var _film_far: float = _camera.far
@onready var _stage: Node3D = $Stage
@onready var _rim: OmniLight3D = $Stage/Rim
@onready var _rim_home: Vector3 = _rim.position
@onready var _pose: AnimationPlayer = $Stage/Marine/AnimationPlayer
@onready var _acting: SkeletonModifier3D = $Stage/Marine/Model/Armature/Skeleton3D/Acting
@onready var _pennant: Node3D = $Stage/Marine/Model/Armature/Skeleton3D/Plate/Pennant
@onready var _rig: Skeleton3D = $Stage/Marine/Model/Armature/Skeleton3D
@onready var _footing: MeshInstance3D = $Stage/Footing
@onready var _foley: AudioStreamPlayer = $CutFoley
@onready var _film: Control = $HudLayer/Film
@onready var _shade: TextureRect = $HudLayer/Film/Shade
@onready var _normal_shade: Texture2D = _shade.texture
@onready var _caption: Control = $HudLayer/Film/Caption
@onready var _seal: Control = $HudLayer/Film/Seal
@onready var _badge: MeshInstance3D = $Stage/Marine/Model/Armature/Skeleton3D/Plate/Belltower
@onready var _guide: Control = $HudLayer/Guidance

@onready var _station: Node3D = $"../RailSet" if has_node("../RailSet") else $RailSet
@onready var _rail: Node = $Rail
@onready var _signals: Node = $Signals
@onready var _voice: AudioStreamPlayer = $Dialogue

var _story: Story = Story.new()
var _beat: Story.Beat
var _next_voice: bool
var _line_end: float
var _line_wait: float
var _performance_seconds: float
var _rotation_hold: bool = false
var preparing: bool = false
var _skip_age: float = 0.0
var _lead_frame: int = 0
var _reveal_at: Dictionary[Node3D, int] = {}
var _intro_title: bool = false
var _first_cut: bool = true
var active: bool = false
var index: int = -1
var elapsed: float = 0.0
var _player: FpsPlayer
var _touch: Control
var _duration: float
var _suspended: Array[CanvasLayer] = []
var _hidden_fx: Node3D
var _insert: bool
var _game: Node
var _last_action: StringName
var _touch_hint: bool = false
var _scoped_once: bool = false
var _confirmed: Array[StringName] = []
var _result: StringName
var _result_left: float = 0.0


func _ready() -> void:
	_pose.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	$HudLayer/Film/Skip.pressed.connect(skip)
	_radio.advance_requested.connect(_advance_line)
	_radio.hold_changed.connect(_update_dialogue_hold)
	i18n.language_changed.connect(_refresh)
	get_viewport().size_changed.connect(_refresh)


func play_order(next: int, actor: FpsPlayer) -> void:
	if preparing:
		_restore_lens()
	_player = actor
	_game = actor.get_parent()
	_touch = _game.get_node("HudLayer/TouchControls")
	_guide.touch = _touch
	index = next
	_drama.reset()
	_grade.reset()
	_contact.reset()
	_clear_results()
	active = true
	elapsed = 0.0
	_skip_age = 0.0
	_performance_seconds = seconds + (0.45 if index == 0 or index == 12 else 0.0)
	_duration = _story.length_of(next) if _story.sequences.has(next) else _performance_seconds
	_beat = _story.sequences[index][0] if _story.sequences.has(index) else null
	_next_voice = false
	_station.hide()
	preparing = _first_cut and next in [0, 20, 30, 40, 50] and prepare_opening and DisplayServer.get_name() != "headless"
	_first_cut = false
	_lead_frame = 0
	_intro_title = false
	_insert = false
	_shade.texture = _normal_shade
	_guide.hide()
	_radio.begin(index, _story.sequences.has(index))
	_radio.visible = _story.sequences.has(index) and not preparing
	_line_end = _duration
	_line_wait = _duration
	_seal.hide()
	$HudLayer/Film/Skip.visible = not preparing
	_film.show()
	_stage.show()
	# The back views need the same edge light on the opposite shoulder.
	_rim.position = Vector3(-1.32, 2.35, 1.35) if index in [6, 8, 11] else _rim_home
	# The paused simulation keeps damage and recoil overlays at their last
	# frame. Keep them on the first-person camera only.
	for layer: Node in _game.get_node("EffectsDirector").find_children("*", "CanvasLayer", true, false):
		if layer.visible:
			_suspended.append(layer)
			layer.hide()
	var weapon_fx: Node3D = _game.get_node_or_null("EffectsDirector/WeaponFX") as Node3D
	if weapon_fx != null and weapon_fx.visible:
		_hidden_fx = weapon_fx
		_hidden_fx.hide()
	_pose.stop()
	_pose.play(CLIPS[index] if index < 20 else &"idle_look")
	_pose.advance(0.0)
	_camera.make_current()
	# A menu pause can resume these voices. A new order leaves them behind.
	_game.get_node("AudioDirector").stop_combat_cues()
	_game.get_node("RelayCast/ImpactSound").stop_combat_cues()
	_stop_cues()
	_foley.begin(index)
	$Sweep.pitch_scale = 0.76
	if index in [0, 20, 30, 40, 50] and not preparing:
		$Sweep.play()
	_refresh()
	_beat = null
	if preparing and index == 0:
		_sample(0.0)
	elif preparing:
		$HudLayer/Film/Shutter.color.a = 1.0
		_stage.hide()
	else:
		_sample_timeline(0.0, false)


func restore(next: int) -> void:
	index = next
	_beat = null
	_clear_results()
	_refresh()


func _clear_results() -> void:
	_confirmed.clear()
	_scoped_once = false
	_result = &""
	_result_left = 0.0


## Reuse the action strip once per outcome. A real recovery can replace a melee hit.
func acknowledge(result: StringName) -> void:
	if not is_inside_tree() or blocks_play() or not _player.alive or not _game.gameplay_hud_visible():
		return
	if result in _confirmed or not CONFIRMATIONS.has(result):
		return
	_confirmed.append(result)
	_result = result
	_result_left = 1.15
	_update_guide(true)


func _refresh() -> void:
	if index < 0 or not is_inside_tree():
		return
	var mobile: bool = _touch.call(&"_touch_enabled")
	_touch_hint = mobile
	$HudLayer/Turn/Label.text = i18n.text("field.rotate", "Rotate to landscape to play", {})
	var inset: Vector4 = _touch.safe_insets()
	$HudLayer/Guidance/Bar.offset_top = -76.0 - inset.w
	$HudLayer/Guidance/Bar.offset_bottom = -20.0 - inset.w
	_caption.layout_direction = Control.LAYOUT_DIRECTION_RTL if i18n.language() == "ar" else Control.LAYOUT_DIRECTION_LTR
	_refresh_caption()
	$HudLayer/Film/Skip.text = i18n.text("field.skip", "Skip scene", {}) if mobile else i18n.text("field.key", "T   Skip", {})
	$HudLayer/Film/Skip.offset_right = -42.0 - inset.z
	$HudLayer/Film/Skip.offset_left = -224.0 - inset.z
	$HudLayer/Film/Skip.offset_top = 33.0 + inset.y
	$HudLayer/Film/Skip.offset_bottom = 121.0 + inset.y
	_radio.refresh(inset)
	_update_guide(true)


func _input(event: InputEvent) -> void:
	if not blocks_play():
		return
	if not active or _rotation_hold:
		return
	# A resize can precede the rotation curtain by one input batch.
	# Block new touches immediately, while leaving lifts and cancels to their owner.
	if event is InputEventScreenTouch and event.pressed and not event.canceled and _touch.is_portrait():
		get_viewport().set_input_as_handled()
		return
	if not preparing and _radio.handle(event):
		get_viewport().set_input_as_handled()
		return
	if _radio.reviewing():
		return
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		if $HudLayer/Film/Skip.get_global_rect().has_point(event.position):
			get_viewport().set_input_as_handled()
			skip()
			return
	if event.is_action_pressed(&"tutorial_skip") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		skip()


func blocks_play() -> bool:
	return active or _rotation_hold


func skip() -> void:
	if _radio.reviewing():
		_radio.close_log()
		return
	if active and not preparing and not _rotation_hold and _skip_age >= skip_guard:
		_finish()


func _process(delta: float) -> void:
	if index < 0:
		return
	if _touch_hint != _touch._touch_enabled():
		_refresh()
	var portrait: bool = _touch_hint and _touch.is_portrait()
	if portrait and not _rotation_hold and (active or _game.gameplay_hud_visible()):
		_rotation_hold = true
		_guide.hide()
		$HudLayer/Turn.show()
		_radio.suspend_memory(true)
		_pause_cues(true)
		if not active:
			rotation_pause.emit(true)
	elif not portrait and _rotation_hold:
		_rotation_hold = false
		$HudLayer/Turn.hide()
		_radio.suspend_memory(false)
		_pause_cues(_radio.holding())
		if not active:
			rotation_pause.emit(false)
	if _rotation_hold or _radio.holding():
		return
	# Count the title toward tap protection, without advancing the performance.
	if active:
		_skip_age += minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	if preparing and active:
		_prepare_opening()
		return
	if not active:
		var show_hint: bool = not get_tree().paused and _player.alive and _game.gameplay_hud_visible() and not _player.locked
		if index == 10 and _game.level.get_node("Mission").phase == &"exit":
			show_hint = false
		# A quick strike temporarily borrows a blade. The swap preview
		# already knows the return item, but its reload cannot start yet.
		var striking: bool = _player.weapons.swinging or _player.weapons.cutting
		if striking and index < ACTIONS.size() and ACTIONS[index] in [&"fire", &"reload"]:
			show_hint = false
			if _last_action != &"":
				_last_action = &""
				_guide.point_to(&"")
		_guide.visible = show_hint and _allow_guidance() and _player.weapons.fire_execution_target() == null
		if _guide.visible:
			if _result_left > 0.0:
				_result_left -= minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
				if _result_left <= 0.0:
					_result = &""
					_update_guide(true)
			else:
				_update_guide()
		return
	elapsed += minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	if _beat != null and not _radio.automatic and elapsed >= _line_wait:
		elapsed = _line_wait
		_sample_timeline(elapsed)
		_radio.wait_for_tap()
		return
	var progress: float = clampf(elapsed / _duration, 0.0, 1.0)
	_sample_timeline(elapsed)
	if progress >= 1.0:
		_finish()


func dialogue_held() -> bool:
	return _radio.holding()


func _update_dialogue_hold() -> void:
	_pause_cues(_rotation_hold or _radio.holding())
	dialogue_hold_changed.emit()


func _advance_line() -> void:
	if not active or preparing or _rotation_hold or _radio.reviewing() or _beat == null:
		return
	if _line_end >= _duration - 0.001:
		_finish()
		return
	elapsed = _line_end + 0.0001
	_sample_timeline(elapsed)


## The camera can be replaced mid-title on a replay or checkpoint restore.
## Only re-enable pieces we actually suspended on this instance.
func _hold_for(node: Node3D, frame: int) -> void:
	if node.visible:
		node.hide()
		_reveal_at[node] = frame


func _restore_lens() -> void:
	_camera.cull_mask = _film_mask
	_camera.far = _film_far
	for node: Node3D in _reveal_at:
		node.show()
	_reveal_at.clear()
	for sample: MeshInstance3D in $Camera/SurfaceProof.get_children():
		sample.hide()


## DamageScreen stays suspended during the film. Its first real draw on
## a break can stall the camera. Use the existing shade behind the opaque
## shutter for one draw, even if the next title step waits for rotation.
func _prime_damage_edge() -> void:
	var edge: ColorRect = _game.get_node_or_null(^"EffectsDirector/DamageScreen/Effect") as ColorRect
	if edge == null or edge.material == null:
		return
	var original: Material = _shade.material
	var sample: Material = edge.material
	_shade.material = sample
	await RenderingServer.frame_post_draw
	if is_instance_valid(_shade) and _shade.material == sample:
		_shade.material = original


## Foundry has no earlier draw of plain steel with the gauntlet's depth
## compression. Borrow the enamel quad for one covered draw, even if a
## rotation hold prevents the next title step from running immediately.
func _prime_steel(panel: MeshInstance3D) -> void:
	var steel := StandardMaterial3D.new()
	steel.use_z_clip_scale = true
	steel.z_clip_scale = _player.view_model.z_clip_scale
	_sample_finish(panel, steel)


func _sample_finish(panel: MeshInstance3D, finish: Material) -> void:
	var previous: Material = panel.material_override
	panel.material_override = finish
	panel.show()
	await RenderingServer.frame_post_draw
	if is_instance_valid(panel) and panel.material_override == finish:
		panel.hide()
		panel.material_override = previous


func _frame_insert(order: int, settle: float) -> void:
	var pair: Array = INSERTS[order]
	_camera.position = (pair[0] as Vector3).lerp(pair[1], settle * 0.12)
	_camera.look_at(pair[1])
	_camera.rotate_object_local(Vector3.UP, 0.14 if order != 5 else 0.06)
	_camera.fov = 49.0 - 3.0 * settle


## Compatibility needs the lit variants of the relay and the west rack.
## Use their own fixtures while the shutter is opaque. Restore the fade
## on this draw even if a rotation hold delays the next title step.
func _prime_entrance_lamps() -> void:
	var changed: Array[OmniLight3D] = []
	for path: NodePath in entrance_lamps:
		var lamp: OmniLight3D = get_node_or_null(path) as OmniLight3D
		if lamp != null and lamp.distance_fade_enabled:
			lamp.distance_fade_enabled = false
			changed.append(lamp)
	await RenderingServer.frame_post_draw
	for lamp: OmniLight3D in changed:
		if is_instance_valid(lamp):
			lamp.distance_fade_enabled = true


func _prepare_opening() -> void:
	_lead_frame += 1
	var steps: int = TITLE_STEPS + (2 if index == 20 else 0)
	$HudLayer/Film/Shutter.color.a = 1.0
	_radio.align_caption()
	_caption.modulate.a = 1.0
	_seal.wind(float(_lead_frame) / steps, 0.0, Vector2.ZERO)
	if prepare_damage_edge and _lead_frame == 4:
		_prime_damage_edge()
	# Share the foundry's actual flow surface for one covered draw. The
	# mission keeps both valve branches cold until the player turns a wheel.
	var coolant: MeshInstance3D = $Camera/SurfaceProof/Coolant
	coolant.visible = index == 20 and _lead_frame == 5 and coolant_source != null
	if coolant.visible:
		coolant.mesh = coolant_source.mesh
		coolant.material_override = coolant_source.get_active_material(0)
	# The real clockwork stays on its own rig.
	var dial: MeshInstance3D = $Camera/SurfaceProof/Dial
	dial.visible = _lead_frame == 6
	if index == 20 and _lead_frame == 7:
		_prime_steel(dial)
	# Preview warning surfaces separately, without an actor or physics body.
	$Camera/SurfaceProof/Flank.visible = _lead_frame == 8
	$Camera/SurfaceProof/Arc.visible = _lead_frame == 9
	$Camera/SurfaceProof/Footprint.visible = _lead_frame == 10
	$Camera/SurfaceProof/Chitin.visible = _lead_frame == 11
	var light: MeshInstance3D = $Camera/SurfaceProof/Light
	light.visible = _lead_frame == 12
	if prepare_relay_glove and _lead_frame == 4:
		# Sample the moving hand's actual finish without starting a gesture.
		var glove: MeshInstance3D = _game.get_node_or_null(^"RelayCast/HandOff/Wrist/Palm/Glove")
		if glove != null and glove.material_override != null:
			_sample_finish(light, glove.material_override)
	if _lead_frame == 1:
		_camera.cull_mask = 0
		_hold_for(_rig, 8)
		_hold_for(_rig.get_node("Harness"), 11)
		_hold_for(_rig.get_node("Helm"), 9)
		_hold_for(_rig.get_node("Plate"), 9)
		_hold_for(_pennant, 10)
		_hold_for(_rig.get_node("BolterAttach"), 10)
		_hold_for(_rig.get_node("SwordAttach"), 10)
		_hold_for(_footing, steps)
	elif _lead_frame <= 6:
		_camera.cull_mask = _film_mask
		_opening_frame()
		_camera.far = GALLERY_DEPTHS[_lead_frame - 2]
	elif _lead_frame <= 12:
		# Draw the near field, then the skin, gilt and fabric separately.
		for node: Node3D in _reveal_at.keys():
			if _lead_frame >= _reveal_at[node]:
				node.show()
				_reveal_at.erase(node)
		_camera.cull_mask = _player.camera.cull_mask
		_camera.global_transform = _player.camera.global_transform
		_camera.fov = _player.camera.fov
		_camera.far = HALL_DEPTHS[_lead_frame - 7] if _lead_frame < 12 else _player.camera.far
		# Show the gallery corner and impeller at their real light distances.
		# The next draw copies the unmodified player pose again before reveal.
		if _lead_frame == 11 and first_turn_degrees != 0.0:
			_camera.rotate_object_local(Vector3.UP, deg_to_rad(first_turn_degrees))
		if _lead_frame == 12 and not entrance_lamps.is_empty():
			_prime_entrance_lamps()
	elif index >= 30 and _lead_frame in [13, 14]:
		_camera.cull_mask = _film_mask
		_camera.far = _film_far
		_stage.show()
		_frame_speaker(0.16, 0.16, _story.sequences[index][_lead_frame - 13])
	elif _lead_frame == 13:
		# Prime rail enamel, reflections and mist behind the fully opaque title.
		# The first trip below ground otherwise pays for these on the cut.
		_camera.cull_mask = _film_mask
		_camera.far = 80.0
		_station.show()
		if index == 20:
			_station.frame(_camera, &"window", 0.04)
		else:
			_station.frame(_camera, 0, 0.0)
	elif _lead_frame == 14:
		if index == 20:
			# The wide angle is the only take with the background riders.
			_station.frame(_camera, &"seat", 0.01)
		else:
			_station.frame(_camera, 12, 0.9)
	elif index == 20 and _lead_frame <= steps - 2:
		# Draw the wet walkway and the pump spill separately under the seal.
		# Use the actual materials without starting a beat or a voice cue.
		_station.hide()
		var take: StringName = &"returning" if _lead_frame == steps - 3 else &"down"
		_drama.frame(take, 0.02, false, 0.0)
		_grade.frame(take, 0.02)
		_contact.frame(take, 0.02)
	elif _lead_frame == steps - 1:
		_station.hide()
		# Match the actual cut after the load stager has revealed the bridge.
		_restore_lens()
		$Camera/SurfaceProof/Heavy.show()
		if index == 20:
			_contact.reset()
			_grade.reset()
			_drama.reset()
			# The second opening starts in the coach. Prime the first reverse
			# on Seven here so the radio reply does not stall the voice.
			_stage.show()
			_frame_speaker(0.02, 0.02, _story.sequences[20][1])
		else:
			_opening_frame()
	elif _lead_frame == steps:
		$Camera/SurfaceProof/Heavy.hide()
		$Camera/SurfaceProof/Seal.show()
		_intro_title = true
		_sample_timeline(0.0, false)
	else:
		$Camera/SurfaceProof/Seal.hide()
		preparing = false
		_radio.show()
		_radio.refresh(_touch.safe_insets())
		$HudLayer/Film/Skip.show()
		$Sweep.play()
		opening_ready.emit()


func _gallery_action(action: StringName) -> StringName:
	var kit: WeaponSystem = _player.weapons
	if action == &"reload":
		var mission: Node = _game.level.get_node("Mission")
		if mission.spawned_segments.has(&"gallery3"):
			action = &"fire"
		elif kit.swinging or not mission._needs_reload():
			return &"ready"
	var gun: WeaponData = kit.cycle_target(0)
	if gun == null:
		return &""
	if gun.kind == WeaponData.Kind.FIREARM:
		var rounds: int = int(kit.magazine.get(gun.id, 0))
		if kit.reloading or (rounds == 0 and kit.reserve_for(gun.caliber) > 0):
			return &"refilling"
		if rounds > 0:
			return action
	# The player may have switched before the lesson, or used every reserve.
	for item: WeaponData in kit.owned:
		if item.kind == WeaponData.Kind.FIREARM and (
				int(kit.magazine.get(item.id, 0)) > 0 or kit.reserve_for(item.caliber) > 0):
			return &"use_ranged"
	return &"melee"


func _allow_guidance() -> bool:
	if index < 20 or index > 23 or _result != &"":
		return true
	# The live route owns directions once a branch has been chosen. The
	# lower strip teaches the valve gesture, including a paused turn. It
	# must not send a rider through the core door while it is cooling.
	if index < 23 and _touch.visible and _touch.button(&"interact").visible:
		return true
	var mission: D54FoundryCutMission = get_node_or_null(^"../Mission") as D54FoundryCutMission
	if mission == null or mission.active_valve != &"":
		return true
	var goal: ObjectiveState = _game.objective
	return index == 20 and not goal.has_target()


func _update_guide(force: bool = false) -> void:
	if _result != &"":
		%Hint.text = i18n.text("field.confirm." + String(_result), CONFIRMATIONS[_result], {})
		%Hint.modulate = Color.WHITE
		_guide.point_to(&"", _result)
		_fit_guide()
		return
	if index >= 20:
		_update_forge_guide(force)
		return
	var current: StringName = ACTIONS[index]
	if current == &"swap":
		_scoped_once = _scoped_once or (_player.can_use_scope() and _player.intent.aim)
		if _scoped_once:
			current = &"advance"
		elif _player.can_use_scope():
			current = &"aim"
		elif _player.weapons.cycle_target().sniper_scope == false and _touch_hint:
			current = &"cycle"
	if current == &"interact" and _touch.visible and not _touch.button(current).visible:
		current = &"move"
	if current in [&"reload", &"fire"]:
		current = _gallery_action(current)
	if current == _last_action and not force:
		return
	_last_action = current
	%Hint.modulate = Color.WHITE
	var highlighted: StringName = &"swap" if current in [&"cycle", &"use_ranged"] else current
	var evaded: bool = current == &"dodge" and (&"dodged" in _confirmed or &"perfect_dodge" in _confirmed)
	if evaded or current in _confirmed or current in [&"advance", &"refilling", &"ready"]:
		highlighted = &""
	_guide.point_to(highlighted)
	if current == &"interact" and _touch_hint and _touch.is_visible_in_tree():
		var button: Button = _touch.button(&"interact")
		%Hint.text = i18n.text("field.tap_action", "Tap {button}", {"button": button.label_text})
	elif current == &"advance":
		%Hint.text = i18n.text("field.cross_back", "Avoid acid and clear the bridge", {})
	elif current == &"use_ranged":
		%Hint.text = i18n.text("field.use_ranged", "Switch to a loaded weapon", {})
	elif current == &"refilling":
		%Hint.text = i18n.text("field.refilling", "Reloading. Watch the passage", {})
	elif current == &"ready":
		%Hint.text = i18n.text("field.loaded", "Ready for the next wave", {})
	elif current == &"cycle":
		%Hint.text = i18n.text("field.cross_swap", "Cycle to Sniper", {})
	elif current == &"aim" and _touch_hint:
		%Hint.text = i18n.text("field.scoped", "Hold Aim and drag to track", {})
	elif current != ACTIONS[index] and current == &"move":
		%Hint.text = i18n.text("field.ready", "Face the marked device", {})
	elif current != ACTIONS[index] and current == &"fire":
		%Hint.text = i18n.text("field.next", "Watch the flanks", {})
	else:
		var line: int = 2 if current == &"melee" else index
		var row: Array = LINES[line]
		var prefix: String = "field.%d." % line
		%Hint.text = i18n.text(prefix + "touch", row[2], {}) if _touch_hint else i18n.text(prefix + "desk", row[3], {})
	_fit_guide()


func _fit_guide() -> void:
	_guide.fit_hint()


func _sample(t: float) -> void:
	if not preparing:
		_foley.sample(t)
	var k: float = smoothstep(0.0, 1.0, t)
	var reveal: float = smoothstep(0.0, 0.14, t)
	if not _story.sequences.has(index):
		_caption.position.x = 86.0 + _touch.safe_insets().x - (1.0 - reveal) * 45.0
	$HudLayer/Film/Time.anchor_right = t
	# Keep the title and skip control steady while the aperture dips over the cut.
	var uninterrupted: bool = index in [0, 5] and _beat != null
	var has_detail: bool = INSERTS.has(index) and not uninterrupted
	var cut: float = 1.0 - smoothstep(0.0, 0.054, absf(t - CUT_TIME)) if has_detail else 0.0
	var matte: float = 43.0 + 19.0 * cut
	$HudLayer/Film/Upper.offset_bottom = matte
	$HudLayer/Film/Lower.offset_top = -matte
	# The time bar stays in the lower matte, independent of the moving cut.
	var fade: float = maxf(1.0 - smoothstep(0, 0.065, t), smoothstep(0.94, 1, t))
	if index == 12:
		fade = maxf(fade, smoothstep(0.855, 0.985, t))
	$HudLayer/Film/Shutter.color.a = maxf(fade, cut * 0.86)
	_caption.modulate.a = reveal * (1.0 - fade)
	if _intro_title and t < 0.14:
		_caption.modulate.a = 1.0
	if has_detail and t >= CUT_TIME:
		if not _insert:
			_insert = true
			# The left capstan sits above the text, in the normal shade's
			# darkest quarter. Keep the caption covered but reveal the wheel.
			if index == 5 and bridge_shade != null:
				_shade.texture = bridge_shade
			# Only the directional signs use the interface ping. Mechanisms
			# and the bell supply their own accents.
			if index in [0, 4, 11]:
				$Confirm.play()
	var mark: Vector4 = MARKS[index]
	var yaw: float = deg_to_rad(mark.w)
	var forward: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, yaw)
	var walking: bool = String(CLIPS[index]).begins_with("walk")
	var travel: float = _acting.call(&"travel_distance", CLIPS[index], t, _performance_seconds) if walking else 0.0
	_stage.position = Vector3(mark.x, mark.y, mark.z) + forward * travel
	_stage.rotation.y = yaw
	var pose_time: float = t * _performance_seconds if walking else minf(0.995, t * 1.09) * _pose.current_animation_length
	_pennant.seek(t * _performance_seconds)
	_footing.cue(index, walking, t * _performance_seconds)
	_pose.seek(pose_time, true)
	_acting.call(&"sample_order", index, t)
	if has_detail and t >= CUT_TIME:
		_frame_insert(index, smoothstep(CUT_TIME, 0.92, t))
		return
	var orbit: Vector3 = IN[index].lerp(OUT[index], k)
	if index == 2:
		orbit.z += 0.65
	elif index == 10:
		# Take the follow-through from inside the footbridge rail.
		orbit.z = lerpf(3.12, 2.87, k)
		orbit.y = lerpf(1.42, 1.78, k)
	var offset: Vector3 = Vector3(0, orbit.y, -orbit.z).rotated(Vector3.UP, yaw + deg_to_rad(orbit.x))
	_camera.position = _stage.position + offset
	var center: Vector3 = _stage.position + Vector3.UP * clampf(2.08 - orbit.z * 0.225, 1.17, 1.72)
	if index in [2, 10]:
		center.y += 0.27 if index == 2 else 0.14
	_camera.look_at(center)
	# Allow for lateral body displacement in the opening stride and combat stance.
	var framing: float = 0.225
	if index in [0, 1]:
		framing = lerpf(0.21, 0.075, smoothstep(0.12, 0.7, t))
	elif index == 2:
		framing = 0.185
	_camera.rotate_object_local(Vector3.UP, framing)
	_camera.rotate_object_local(Vector3.BACK, deg_to_rad(1.35 * sin(t * PI) * signf(IN[index].x)))
	_camera.fov = 48.0 - 3.0 * k
	var incoming: bool = _intro_title and index == 0 and t < 0.12
	var outgoing: bool = index == 12 and t > 0.85
	if incoming or outgoing:
		var pin: Vector3 = _badge.to_global(_badge.get_aabb().get_center())
		var fold: float = smoothstep(0.0, 0.115, t) if incoming else 1.0 - smoothstep(0.85, 0.979, t)
		_seal.wind(1.0, fold, _camera.unproject_position(pin), outgoing)
	else:
		_seal.hide()


func _pause_cues(hold: bool) -> void:
	_rail.hold(hold)
	_signals.set_frozen(hold)
	for voice: AudioStreamPlayer in [_voice, _foley, $Sweep, $Confirm, _footing.get_node("Left"), _footing.get_node("Right")]:
		voice.stream_paused = hold


func _stop_cues() -> void:
	_rail.silence()
	_signals.reset()
	_voice.stop()
	_voice.stream_paused = false
	_next_voice = false
	_foley.stop()
	$Sweep.stop()
	$Confirm.stop()


func _finish() -> void:
	active = false
	preparing = false
	_film.hide()
	_radio.reset()
	_seal.hide()
	_stage.hide()
	_drama.reset()
	_grade.reset()
	_contact.reset()
	_station.hide()
	_pose.stop()
	_restore_effects()
	_player.camera.make_current()
	_stop_cues()
	finished.emit()


func _restore_effects() -> void:
	if is_instance_valid(_hidden_fx):
		_hidden_fx.show()
	_hidden_fx = null
	for layer: CanvasLayer in _suspended:
		if is_instance_valid(layer):
			layer.show()
	_suspended.clear()


func _exit_tree() -> void:
	_restore_effects()


func _refresh_caption() -> void:
	if _story.sequences.has(index):
		var current: Story.Beat = _beat if _beat != null else _story.sequences[index][0]
		_caption.get_node("Index").text = i18n.text("train." + String(current.role), Story.LABELS[current.role], {})
		_caption.get_node("Name").text = i18n.text("train.title.%d" % index, Story.HEADINGS[index], {})
		_caption.get_node("Line").text = i18n.text("train.line." + current.id, current.line, {})
		return
	var prefix: String = "field.%d." % index
	var row: Array = LINES[index]
	_caption.get_node("Index").text = i18n.text("field.index", "BELFRY    /    FIELD ORDER   {n}", {"n": "%02d" % (index + 1)})
	_caption.get_node("Name").text = i18n.text(prefix + "title", row[0], {})
	_caption.get_node("Line").text = i18n.text(prefix + "line", row[1], {})


func _update_forge_guide(force: bool) -> void:
	var mission: D54FoundryCutMission = get_node_or_null("../Mission") as D54FoundryCutMission
	if mission != null and mission.active_valve != &"":
		var valve: FoundryValve = mission.valves[mission.active_valve] as FoundryValve
		var move_back: bool = valve.paused
		var status: StringName = &"valve_return" if move_back else &"valve_hold"
		if not force and _last_action == status:
			return
		_last_action = status
		_guide.point_to(&"move" if move_back else &"")
		%Hint.modulate = Color.WHITE
		if move_back:
			%Hint.text = i18n.text("lesson.valve.return", "Return to the valve to keep it turning", {})
		else:
			%Hint.text = i18n.text("lesson.valve.hold", "Stay by the valve. No need to hold Use", {})
		_fit_guide()
		return
	var nearby: bool = index < 23 and _touch.visible and _touch.button(&"interact").visible
	var action: StringName = &"interact" if nearby else &""
	if not force and action == _last_action:
		return
	_last_action = action
	_guide.point_to(action)
	%Hint.modulate = Color.WHITE
	if nearby:
		%Hint.text = i18n.text("train.operate", "Tap Use at a valve and stay near it", {}) if _touch_hint else i18n.text("train.operate_key", "Press E at a valve and stay near it", {})
	else:
		%Hint.text = i18n.text("train.hint.%d" % index, Story.HINTS[index], {})
	_fit_guide()


func _opening_frame() -> void:
	if index == 0:
		_frame_insert(0, 0.0)
	else:
		_frame_forge(&"core", 0.0)


func _sample_timeline(at: float, sound: bool = true) -> void:
	var progress: float = clampf(at / _duration, 0.0, 1.0)
	if not _story.sequences.has(index):
		_sample(progress)
		var key: StringName = StringName("order_%d" % index)
		_acting.call(&"sample_role", key, at, _duration, progress)
		_drama.frame(key, progress, INSERTS.has(index) and progress >= CUT_TIME, 0.0)
		_grade.frame(key, progress)
		_contact.frame(key, progress)
		return
	var sequence: Array = _story.sequences[index]
	var time: float = at
	for part: Story.Beat in sequence:
		if time >= part.duration and part != sequence.back():
			time -= part.duration
			continue
		if _beat != part:
			_line_end = at - time + part.duration
			var tail: float = 0.22
			if part.id == "home":
				tail = 1.12
			elif part.id == "terminus":
				tail = 0.62
			_line_wait = _line_end - tail
			_begin_beat(part, sound)
			_radio.current(part, sequence.find(part), sequence.size(), sound)
		var t: float = clampf(time / part.duration, 0.0, 1.0)
		if sound and _next_voice:
			var delay: float = 0.11
			if part.id == "listen":
				delay = 0.8
			elif part.id == "escape":
				delay = 0.5
			if time >= delay:
				_next_voice = false
				_voice.stream = part.stream
				if time - delay < part.stream.get_length():
					_voice.play(maxf(0.0, time - delay))
		if part.view == &"original":
			_sample(t)
		else:
			_frame_beat(part, t)
		_stage.show()
		var key: StringName = StringName(part.id)
		var detail: bool = part.view not in [&"original", &"radio", &"walk"]
		if part.view == &"original":
			detail = INSERTS.has(index) and t >= CUT_TIME
		elif detail:
			_pose.seek(lerpf(3.5, 3.97, t), true)
			_acting.call(&"sample_radio", 7, t)
			_pennant.seek(t * part.duration)
			_footing.cue(index, false, t * part.duration)
		_acting.call(&"sample_role", key, time, part.duration, progress)
		var travel: float = 0.0
		if key in [&"call", &"asking", &"returning", &"asks"]:
			var length: float = _performance_seconds if part.view == &"original" else part.duration
			travel = _acting.call(&"travel_distance", &"walk_heavy", t, length)
		_drama.frame(key, t, detail, travel, _station)
		_grade.frame(key, t)
		_contact.frame(key, t)
		if sound:
			_signals.frame(key, t)
		if _seal.visible:
			var pin: Vector3 = _badge.to_global(_badge.get_aabb().get_center())
			var exit: bool = index == 12
			var eased: float = 1.0 - smoothstep(0.85, 0.979, t) if exit else smoothstep(0.0, 0.115, t)
			_seal.wind(1.0, eased, _camera.unproject_position(pin), exit)
		$HudLayer/Film/Time.anchor_right = progress
		_radio.progress(t)
		return


func _begin_beat(part: Story.Beat, sound: bool) -> void:
	_beat = part
	_insert = false
	_seal.hide()
	_shade.texture = _normal_shade
	_stage.show()
	_station.visible = part.view in [&"train", &"tunnel", &"window", &"seat", &"home"]
	_refresh_caption()
	var clip: StringName = &"idle_look"
	if part.view == &"original":
		clip = CLIPS[index]
		_foley.begin(index)
	elif part.view == &"walk":
		clip = &"walk_heavy"
	_pose.stop()
	_pose.play(clip)
	_pose.advance(0.0)
	if sound:
		_voice.stop()
		_next_voice = true
		_rail.cue(part.cue)
	else:
		_beat = null


func _frame_beat(part: Story.Beat, t: float) -> void:
	var k: float = 0.55 * smoothstep(0.0, 1.0, t) + 0.45 * t
	var fade: float = 1.0 - smoothstep(0.0, 0.16, t * part.duration)
	var close: float = 1.1 if part.view == &"home" else 0.18
	fade = maxf(fade, 1.0 - smoothstep(0.0, close, (1.0 - t) * part.duration))
	_caption.modulate.a = 1.0 - fade
	$HudLayer/Film/Shutter.color.a = fade
	$HudLayer/Film/Upper.offset_bottom = 43.0
	$HudLayer/Film/Lower.offset_top = -43.0
	match part.view:
		&"radio", &"walk":
			_frame_speaker(t, k, part)
		&"landmark":
			_frame_insert(index, k)
		&"train":
			_station.frame(_camera, index, t)
		&"home":
			_station.frame(_camera, &"passenger", t)
		&"tunnel", &"window", &"seat":
			_station.frame(_camera, part.view, t)
		_:
			_frame_forge(part.view, k)


func _frame_forge(view: StringName, k: float) -> void:
	var shot: Array = FORGE_LENSES[view]
	var eye: Vector3 = shot[0]
	var target: Vector3 = shot[1]
	var dolly: Vector3 = shot[2]
	_camera.position = eye + dolly * k
	_camera.look_at(target)
	_camera.rotate_object_local(Vector3.UP, 0.115)
	_camera.fov = 50.0 - 6.0 * k


func _frame_speaker(t: float, k: float, part: Story.Beat) -> void:
	var mark: Vector4 = FORGE_MARKS[index] if index >= 20 else MARKS[index]
	var yaw: float = deg_to_rad(mark.w)
	var walking: bool = part.view == &"walk"
	var travel: float = _acting.call(&"travel_distance", &"walk_heavy", t, part.duration) if walking else 0.0
	_stage.position = Vector3(mark.x, mark.y, mark.z) + Vector3.FORWARD.rotated(Vector3.UP, yaw) * travel
	_stage.rotation.y = yaw
	var pose_time: float = t * part.duration if walking else lerpf(3.5, 3.97, t)
	_pennant.seek(t * part.duration)
	_footing.cue(index, walking, t * part.duration)
	_pose.seek(pose_time, true)
	if walking:
		_acting.call(&"sample_order", 0, t)
	else:
		var gesture: int = index if index < 20 else [0, 5, 7, 9, 12][index - 20]
		_acting.call(&"sample_radio", gesture, t)
	var side: float = -1.0 if index in [0, 7, 12, 21, 23] else 1.0
	var angle: float = lerpf(37.0, 6.0, k) * side
	var distance: float = lerpf(3.9, 2.65, k) if walking else lerpf(2.2, 1.65, k)
	var height: float = lerpf(1.28, 1.78, k)
	if walking:
		height -= 0.45
	var offset: Vector3 = Vector3(0, height, -distance).rotated(Vector3.UP, yaw + deg_to_rad(angle))
	_camera.position = _stage.position + offset
	_camera.look_at(_stage.position + Vector3.UP * (1.31 if walking else 1.72))
	_camera.rotate_object_local(Vector3.UP, 0.19)
	_camera.fov = lerpf(46.0, 41.0, k)
