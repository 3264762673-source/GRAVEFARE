extends Node3D
## The prologue and the last seat own the camera. The journey stays playable.
## Caption keys are stable across restarts and late language changes.

signal finished()
signal checkpoint_restored()
signal rotation_pause(on: bool)
signal opening_ready()
signal preparation_progress(share: float)
signal dialogue_hold_changed()

const EchoCopy = preload("res://game/seven/lesson/echo_copy.gd")
const Story = preload("res://game/induction/last_train_story.gd")
const LINES := [
	["Fall in", "The belfry is silent. Take the passage on the left.", "Left stick to move · Drag on the right to look", "WASD to move, Shift to sprint"],
	["First contact", "Movement in the gallery. Fire when the reticle turns red.", "Hold Fire and drag to aim", "Hold {key} to fire, move the mouse to track"],
	["Break through", "Melee kills restore armour. Get close to finish a staggered foe.", "Tap Melee up close to strike or finish", "{key} · Melee or finish a staggered enemy"],
	["Regroup", "An empty magazine reloads automatically. Top up early if needed.", "Auto reload on empty. Tap Reload to top up", "Auto reload on empty. {key} to top up"],
	["The winch", "Gallery clear. Pull the lit lever on the balcony.", "Approach and tap Use", "Face the lever and press {key}"],
	["Raise the span", "They heard the winch. Keep your way back clear.", "Strafe and tap Dash to evade", "Strafe and press Space to dash"],
	["Cross over", "Check the far shore. Use the Far Beacon scope.", "Tap Sniper, then hold Aim", "{key} to select Far Beacon, hold {aim} to scope"],
	["Reconnect", "Bridge secure. Start the relay beneath the bell.", "Face the relay and tap Use", "Press {key} at the relay"],
	["Stand fast", "Stay near the relay. A brute is coming over the bridge.", "Dash sideways at the warning", "Strafe and press {key} at the warning"],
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
const GALLERY_DEPTHS: Array[float] = [1.4, 4.7, 8.0, 14.0, 23.0]
const HALL_DEPTHS: Array[float] = [1.8, 5.0, 12.0, 17.0, 36.0]
const TITLE_STEPS: int = 16
# Sample the real film layers, contact drops, helmet, chest and exit lens.
# These seeks never advance the story, radio, playback or impact cursors.
const FILM_DRAWS: Array[float] = [
	0.61, 1.93, 3.17, 4.1,
	# The first spent flash starts 46 ms after the muzzle flash.
	5.56, 5.585, 6.51, 7.73, 11.95,
	14.3, 25.38, 28.72, 51.6, 53.72, 53.76, 54.76,
	# The quay behind the player only enters the return pan.
	57.58, 57.66, 57.76, 58.12, 59.18, 59.8,
]
var waiting_for_surfaces := false
const DODGE_HINT_SECONDS := 6.0
@export_range(0.0, 0.5) var skip_guard: float = 0.18
@export var prepare_opening: bool = true
@export var prepare_damage_edge: bool = true
@export var prepare_relay_glove: bool = true
## Yaw for a single covered pass from the starting position. Zero keeps the forward view.
@export_range(-90.0, 90.0, 1.0) var first_turn_degrees: float = 0.0
## Distant fixtures needed for the last covered draw of the entrance.
@export var entrance_lamps: Array[NodePath] = []
var _radio: Control
var _drama: Node3D
var _camera: Camera3D
var _film_mask: int
var _film_far: float
var _film_environment: Environment
var _stage: Node3D
@onready var _film: Control = $HudLayer/Film
@onready var _threshold: ColorRect = $HudLayer/Threshold
var _shade: TextureRect
var _caption: Control
@onready var _guide: Control = $HudLayer/Guidance
@onready var _calibration: Control = get_node_or_null(^"HudLayer/Calibration")

var _station: Node3D
var _rail: Node
var _signals: Node
@onready var _voice: AudioStreamPlayer = $Dialogue

var _story: Story = Story.new()
# FieldScore locates contact sounds on the uninterrupted film clock.
var _line_end := 0.0
var _identified := false
var _beat: Story.Beat
var _next_voice: bool
var _rotation_hold: bool = false
var preparing: bool = false
var _skip_age: float = 0.0
var _lead_frame: int = 0
var _first_cut: bool = true
var active: bool = false
var index: int = -1
var elapsed: float = 0.0
var _player: FpsPlayer
var _touch: Control
var _duration: float
var _suspended: Array[CanvasLayer] = []
var _priming: Array[Node3D] = []
var _hidden_fx: Node3D
var _game: Node
var _last_action: StringName
var _touch_hint: bool = false
var _scoped_once: bool = false
var _dodge_hint_age := 0.0
var _close_range := false
var _lesson_key := ""
var _scope_key := ""
var _scope_toggle := false
var _confirmed: Array[StringName] = []
var _result: StringName
var _result_left: float = 0.0


@onready var transmission: Label = $HudLayer/Transmission
var _visor: Control
var _battle: Node3D
var _front_track: Script


func _ready() -> void:
	GameText.language_changed.connect(_refresh)
	get_viewport().size_changed.connect(_refresh)
	# The middle three chapters mount only the field channel. No actor,
	# alternate camera, movie audio or scenery is loaded for a radio call.
	if not has_node("Camera"):
		return
	_radio = $HudLayer/Film/Radio
	_drama = get_node_or_null("RailDrama")
	_battle = get_node_or_null("RailDrama/Defence")
	# Only the opening owns this track. Do not load its rigs for radio calls.
	if _battle != null:
		_front_track = _battle.get_script()
	_camera = $Camera
	_film_mask = _camera.cull_mask
	_film_far = _camera.far
	_film_environment = _camera.environment
	_stage = get_node_or_null("Stage")
	_shade = $HudLayer/Film/Shade
	_caption = $HudLayer/Film/Caption
	_station = get_node_or_null("../RailSet")
	_rail = $Rail
	_signals = $Signals
	_visor = $HudLayer/Film/Visor
	$HudLayer/Film/Skip.pressed.connect(skip)
	_radio.hold_changed.connect(_update_dialogue_hold)


func _bind_actor(actor: FpsPlayer) -> void:
	_player = actor
	_game = actor.get_parent()
	_touch = _game.get_node("HudLayer/TouchControls")
	if not _touch.is_connected(&"safe_frame_changed", _refresh):
		_touch.connect(&"safe_frame_changed", _refresh, CONNECT_DEFERRED)
	_guide.touch = _touch
	transmission.bind(_game)


# Starting directly in a later chapter must work without a preceding film.
func enter_field(actor: FpsPlayer) -> void:
	_bind_actor(actor)
	_first_cut = false
	_clear_results()
	_player.camera.make_current()


func finish_field(next: int) -> void:
	_end_calibration()
	index = next
	transmission.clear_call()
	_guide.hide()
	_guide.point_to(&"")
	_clear_results()


func call_in(next: int, append: bool = false) -> void:
	transmission.transmit(_story.sequences[next], _voice, append)


# Mission state is immediate. A radio call never gates a trigger.
func live_order(next: int, alternative: String = "") -> void:
	_end_calibration()
	index = next
	_result = &""
	_result_left = 0.0
	_last_action = &""
	_guide.hide()
	if not alternative.is_empty():
		transmission.message(alternative, 3.1)
	elif _story.sequences.has(next):
		call_in(next)
	_refresh()


func _front_frame(clock: float, sound: bool) -> void:
	var black := 0.0
	var strength: float = _game.settings.camera_strength
	var roll := lerpf(0.35, 1.0, strength)
	if sound:
		_battle.footsteps(clock)
	if clock < 59.72:
		_drama.front_line(clampf(clock / 59.72, 0.0, 1.0))
		var eye := Vector3(0,1.62,0)
		var yaw := 0.0
		var pitch := 0.0
		var tilt := 0.0
		if clock < _front_track.WAKE:
			# Follow the breached flanks, then lock on the final sweep.
			yaw = 0.19*smoothstep(0.1,1.0,clock) - 0.32*smoothstep(1.74,2.53,clock)
			yaw += 0.69*smoothstep(3.54,4.21,clock) - 1.11*smoothstep(5.87,6.75,clock)
			yaw += 0.26*smoothstep(8.17,9.52,clock) + 0.55*smoothstep(9.81,11.32,clock)
			var fall := smoothstep(_front_track.HIT, _front_track.HIT+0.85,clock)
			var age := maxf(0.0,clock-_front_track.HIT)
			pitch = -0.118*(1.0-smoothstep(9.81,11.3,clock)) - fall*0.32
			pitch += strength*0.09*sin(age*26.0)*exp(-age*4.5)
			eye.y -= fall*1.2
			eye.z += 1.1*fall
			tilt = fall*0.96*roll
			if clock >= _front_track.HELMET:
				var travel: Vector3 = _battle.helmet_travel(clock,strength)
				eye += travel
				yaw += atan2(travel.x,5.8+travel.z)
				tilt += .012*strength*cos(_battle.stride(clock))*(1.-fall)
			_camera.fov = 72.0+fall*9.0*strength
			black = maxf(1.0-smoothstep(0.0,0.32,clock), smoothstep(_front_track.HIT+0.12,_front_track.DARK,clock))
		else:
			# Wake looking at Finn. The first attempt to rise fails.
			var wake := smoothstep(13.95,15.42,clock)
			var rise: float = smoothstep(56.0,58.25,clock)
			var attend: float = smoothstep(48.75,51.04,clock)*(1.0-smoothstep(55.71,57.22,clock))
			var reach := smoothstep(18.7,23.4,clock)*(1.0-smoothstep(43.6,46.3,clock))
			var listen := smoothstep(44.1,47.4,clock)
			var swing := smoothstep(56.26,59.09,clock)
			var answer: float = _battle.get_node("KnockStudy").pitch_response(clock)
			var breath: float = strength*lerpf(0.016,0.0028,attend)*sin(2.4*clock)
			eye = Vector3(0.09*reach,0.38+wake*0.55+0.69*rise+breath-0.331*attend, 1.1-0.23*reach)
			yaw = -0.21-0.26*reach+0.25*listen-2.93*swing
			pitch = -0.12-0.095*reach-0.25*smoothstep(35.6,40.0,clock)+0.24*listen+breath
			pitch += 0.08*rise+0.20*swing-0.26*smoothstep(59.13,59.71,clock)
			pitch -= 0.283*attend + strength*answer
			tilt = (0.78-0.69*wake)*(1.0-rise)*roll + 0.067*sin(swing*PI)*roll
			_camera.fov = 66.0-5.0*reach+6.0*rise
			var blink := smoothstep(15.37,15.65,clock)*(1.0-smoothstep(15.68,16.25,clock))
			black = maxf(1.0-wake+0.43*blink,smoothstep(59.32,59.7,clock))
		var local := Transform3D(Basis.from_euler(Vector3(pitch,yaw,tilt)),eye)
		if clock < _front_track.HELMET:
			local = _battle.crane(clock)
			_camera.fov = 53.0 if clock < 3.12 else 61.0
		_camera.environment = _battle.night
		# Lean over the chest radio without turning or lifting the torso with
		# the eyes. The wrist and webbing stay in the original body frame.
		var view := local
		if clock > 26.40 and clock < 38.18:
			var glance := smoothstep(26.40, 28.47, clock) * (1.0 - smoothstep(29.18, 30.94, clock))
			glance += smoothstep(34.92, 36.15, clock) * (1.0 - smoothstep(36.69, 38.18, clock))
			view.origin += Basis(Vector3.UP, yaw) * Vector3(0.0, -0.024, -0.082) * glance
			view.basis = Basis.from_euler(Vector3(lerpf(pitch, -1.17, glance), yaw + 0.11 * glance, tilt))
		_camera.global_transform = _battle.global_transform * view
		_battle.sample(clock,sound,local)
	else:
		# A match on a running stride bridges the distance to the playable entrance.
		_camera.environment = _film_environment
		_battle.get_node("KnockStudy").reset()
		_battle.hide()
		_drama.get_node("Quay").hide()
		var run := clock-59.72
		var travel := 1.0-smoothstep(0.0,3.5,run)
		_camera.global_transform = _player.camera.global_transform
		_camera.global_position += _camera.global_basis.z * (1.9*travel)
		_camera.global_position.y += (0.041*sin(run*13.0)*strength-0.09)*travel
		_camera.rotate_object_local(Vector3.RIGHT, -0.19*travel)
		_camera.rotate_object_local(Vector3.BACK, 0.026*sin(run*6.5)*travel*strength)
		_camera.fov = _player.camera.fov+3.0*travel
		black = 1.0-smoothstep(0.0,0.5,run)
	$HudLayer/Film/Shutter.color.a = black


# Pass into the shadow of the coach over the actual last metre of travel.
# Never dim the view while someone is trying to get back on a stopped train.
func approach_coach(ratio: float) -> void:
	_threshold.color.a = smoothstep(0.954, 0.999, ratio)


func play_order(next: int, actor: FpsPlayer) -> void:
	var opening := next == 0 and _battle != null
	var ending := next == 53 and _station != null and _stage != null
	if not opening and not ending:
		push_error("Only the prologue and last seat have camera tracks.")
		return
	_end_calibration()
	_threshold.hide()
	approach_coach(0.0)
	transmission.clear_call()
	if preparing:
		_restore_lens()
	_bind_actor(actor)
	index = next
	if opening:
		_drama.reset()
	else:
		_stage.begin()
	_clear_results()
	active = true
	elapsed = 0.0
	_report_film("start")
	_skip_age = 0.0
	_duration = _story.length_of(next)
	_line_end = _duration
	_beat = _story.sequences[index][0]
	_next_voice = false
	if _station != null:
		_station.hide()
	preparing = _first_cut and next == 0 and prepare_opening and DisplayServer.get_name() != "headless"
	_first_cut = false
	_lead_frame = 0
	_guide.hide()
	_radio.begin(index, true)
	_radio.visible = not preparing
	$HudLayer/Film/Skip.visible = not preparing
	_film.show()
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
	_camera.make_current()
	# A menu pause can resume these voices. A new order leaves them behind.
	_game.get_node("AudioDirector").stop_combat_cues()
	_game.get_node("RelayCast/ImpactSound").stop_combat_cues()
	_stop_cues()
	$Sweep.pitch_scale = 0.76
	if index == 0 and not preparing:
		$Sweep.play()
	_refresh()
	_beat = null
	if preparing:
		_caption.modulate.a = 0.0
		$HudLayer/Film/Shutter.color.a = 1.0
	else:
		_sample_timeline(0.0, false)


func restore(next: int) -> void:
	_end_calibration()
	$MissionFocus.reset()
	_threshold.hide()
	approach_coach(0.0)
	transmission.clear_call()
	index = next
	_beat = null
	_clear_results()
	_refresh()
	checkpoint_restored.emit()


func _clear_results() -> void:
	_confirmed.clear()
	_dodge_hint_age = 0.0
	_scoped_once = false
	_close_range = false
	_result = &""
	_result_left = 0.0


## Reuse the action strip once per outcome. A real recovery can replace a melee hit.
func acknowledge(result: StringName) -> void:
	if not is_inside_tree() or blocks_play() or not _player.alive or not _game.gameplay_hud_visible():
		return
	if result in _confirmed or not CONFIRMATIONS.has(result):
		return
	_confirmed.append(result)
	if _calibration != null:
		_calibration.observe_result(result)
	_result = result
	_result_left = 1.15
	_update_guide(true)


func _refresh() -> void:
	if index < 0 or not is_inside_tree():
		return
	var mobile: bool = _touch.call(&"_touch_enabled")
	_touch_hint = mobile
	$HudLayer/Turn/Label.text = GameText.text("field.rotate", "Rotate to landscape to play", {})
	var inset: Vector4 = _touch.safe_insets()
	if active:
		_caption.layout_direction = Control.LAYOUT_DIRECTION_RTL if GameText.language() == "ar" else Control.LAYOUT_DIRECTION_LTR
		_refresh_caption()
		if _beat != null and _beat.id == "call":
			_call_caption(_beat,elapsed,false)
		$HudLayer/Film/Skip.text = GameText.text("field.skip", "Skip scene", {}) if mobile else GameText.text("field.key", "T   Skip", {})
		var size_factor := minf(1.18, _touch.interface_scale())
		$HudLayer/Film/Skip.add_theme_font_size_override("font_size", roundi(23.0 * size_factor))
		_radio.refresh(inset, size_factor)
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
	if not active:
		return
	if _radio.reviewing():
		_radio.close_log()
		return
	if not preparing and not _rotation_hold and _skip_age >= skip_guard:
		# Field chapter transitions use a separate Transit cover. A player
		# pressing the same skip action must release both presentation layers,
		# otherwise the map remains paused after Orders hands control back.
		var transit: Node = _game.get_node_or_null(^"FieldCover/Transit")
		if transit != null and transit.has_method(&"close") and bool(transit.get(&"running")):
			transit.call(&"close", "skip")
		_report_film("skip")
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
		if active:
			_radio.suspend_memory(true)
			_pause_cues(true)
		else:
			transmission.tick(0.0, false, 0.0)
			rotation_pause.emit(true)
	elif not portrait and _rotation_hold:
		_rotation_hold = false
		$HudLayer/Turn.hide()
		if active:
			_radio.suspend_memory(false)
			_pause_cues(_radio.holding())
		else:
			rotation_pause.emit(false)
	if _rotation_hold or dialogue_held():
		if _calibration != null:
			_calibration.suspend()
		transmission.hide()
		_threshold.hide()
		return
	# Count the title toward tap protection, without advancing the performance.
	if active:
		_skip_age += minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	if preparing and active:
		_prepare_opening()
		return
	if not active:
		# A finisher locks the hands, but the radio and its caption share
		# an uninterrupted clock. Menus and map review still hold both.
		var live: bool = not get_tree().paused and _player.alive and _game.gameplay_hud_visible()
		var show_hint: bool = live and not _player.locked
		_threshold.visible = show_hint and _threshold.color.a > 0.0
		transmission.tick(delta, live, _touch.safe_insets().y)
		if _calibration != null and _calibration.cue != &"":
			if index != 0 or not transmission.current_key().is_empty() or not _player.alive:
				_end_calibration()
			else:
				_calibration.tick(delta, show_hint, _touch_hint)
		elif (_calibration == null and index == 0
				and _player.intent.move.length_squared() > 0.04 and not &"move" in _confirmed):
			_confirmed.append(&"move")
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
		# ECHO borrows the strip while speaking. Both share one opportunity
		# to teach the dodge, independent of an actual successful evasion.
		if _guide.visible and _guide.action == &"dodge" and index == 8:
			_dodge_hint_age += minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
			if _dodge_hint_age >= DODGE_HINT_SECONDS:
				_guide.hide()
				_guide.point_to(&"")
		if _calibration != null and index > 0:
			_calibration.field_tick(delta, self, show_hint)
		return
	var step := minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	elapsed = _front_track.advance(elapsed, step) if index == 0 else elapsed + step
	var progress: float = clampf(elapsed / _duration, 0.0, 1.0)
	_sample_timeline(elapsed)
	if progress >= 1.0:
		_report_film("finish")
		_finish()


func dialogue_held() -> bool:
	return active and _radio.holding()


func _update_dialogue_hold() -> void:
	_pause_cues(_rotation_hold or _radio.holding())
	dialogue_hold_changed.emit()


func _restore_lens() -> void:
	_camera.cull_mask = _film_mask
	_camera.far = _film_far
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


func _sample_finish(panel: MeshInstance3D, finish: Material) -> void:
	var previous: Material = panel.material_override
	panel.material_override = finish
	panel.show()
	await RenderingServer.frame_post_draw
	if is_instance_valid(panel) and panel.material_override == finish:
		panel.hide()
		panel.material_override = previous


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


## The three existing black frames used to submit the port, coast and
## performers all at once. Restore every part before the first visible cut.
func _restore_priming() -> void:
	for item in _priming:
		if is_instance_valid(item):
			item.show()
	_priming.clear()


func _prepare_opening() -> void:
	var extra := FILM_DRAWS.size() if _game._mobile_entry or OS.has_feature("web") else 0
	var last := TITLE_STEPS + extra
	if _lead_frame == last - 1 and waiting_for_surfaces:
		return
	_lead_frame += 1
	_restore_priming()
	preparation_progress.emit(0.74 + 0.26 * float(_lead_frame) / last)
	$HudLayer/Film/Shutter.color.a = 1.0
	_radio.align_caption()
	if prepare_damage_edge and _lead_frame == 4:
		_prime_damage_edge()
	$Camera/SurfaceProof/Dial.visible = _lead_frame == 6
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
	elif _lead_frame <= 6:
		_camera.cull_mask = _film_mask
		_camera.look_at_from_position(Vector3(24.1, 1.75, 40.7), Vector3(22.5, 2.13, 36.285))
		_camera.far = GALLERY_DEPTHS[_lead_frame - 2]
	elif _lead_frame <= 12:
		_camera.cull_mask = _player.camera.cull_mask
		_camera.global_transform = _player.camera.global_transform
		_camera.fov = _player.camera.fov
		_camera.far = HALL_DEPTHS[_lead_frame - 7] if _lead_frame < 12 else _player.camera.far
		if extra > 0 and _lead_frame == 9:
			_game.prime_field_optic(_camera)
		if extra > 0 and _lead_frame == 10:
			_game.prime_field_melee(_camera)
		# Show the gallery corner and impeller at their real light distances.
		# The next draw copies the unmodified player pose again before reveal.
		if _lead_frame == 11 and first_turn_degrees != 0.0:
			_camera.rotate_object_local(Vector3.UP, deg_to_rad(first_turn_degrees))
		if _lead_frame == 12 and not entrance_lamps.is_empty():
			_prime_entrance_lamps()
	elif _lead_frame < last:
		_restore_lens()
		$Camera/SurfaceProof/Heavy.visible = _lead_frame == 13
		var pose := _lead_frame - (TITLE_STEPS - 1)
		if pose == extra and extra > 0:
			_drama.reset()
		_front_frame(FILM_DRAWS[pose] if pose >= 0 and pose < extra else 0.0, false)
		$HudLayer/Film/Shutter.color.a = 1.0
		if _game._mobile_entry and _lead_frame < TITLE_STEPS - 1:
			for part in _battle.get_children():
				if not part is Node3D or part is Light3D or not part.visible:
					continue
				if part.name in [&"NightSky", &"Port"]:
					continue
				if _lead_frame == 14 and part.name in [&"SeaDefences", &"Shore"]:
					continue
				_priming.append(part)
				part.hide()
	else:
		_restore_lens()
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
	if _result != &"":
		return true
	if index == 0 and _calibration != null:
		# Reuse the existing touch strip and its thumb-aware stick pointer.
		return _touch_hint and _calibration.visible and _calibration.cue == &"move"
	if index < 20:
		var belfry: Node = $"../Mission"
		if index in [1, 2, 3]:
			# A close attacker has priority over a lesson on topping up.
			# The wider exit radius avoids flashing at the edge of reach.
			_close_range = not &"melee" in _confirmed and belfry.close_attacker(2.95 if _close_range else 2.5)
			if _close_range or index == 2:
				return _close_range
		elif index in [4, 7]:
			var device: Node3D = belfry.lever if index == 4 else belfry.relay
			return _player.global_position.distance_squared_to(device.global_position) < 16.0
		elif index == 6:
			return belfry.scope_available() and not _scoped_once and not _player.weapons.reloading
		elif index == 8:
			return _dodge_hint_age < DODGE_HINT_SECONDS and not (
					&"dodged" in _confirmed or &"perfect_dodge" in _confirmed
			)
		return index not in [5, 9, 11, 12] and index < ACTIONS.size() and not ACTIONS[index] in _confirmed
	if index > 23:
		return false
	# The live route owns directions once a branch has been chosen. The
	# lower strip teaches the valve gesture, including a paused turn. It
	# must not send a rider through the core door while it is cooling.
	if index < 23 and _touch.visible and _touch.button(&"interact").visible:
		return true
	var mission: D54FoundryCutMission = get_node_or_null(^"../Mission") as D54FoundryCutMission
	if mission == null or mission.active_valve != &"":
		return true
	return false


func _update_guide(force: bool = false) -> void:
	if _result != &"":
		%Hint.text = GameText.text("field.confirm." + String(_result), CONFIRMATIONS[_result], {})
		%Hint.modulate = Color.WHITE
		_guide.point_to(&"", _result)
		_fit_guide()
		return
	if index >= 20:
		_update_forge_guide(force)
		return
	var current: StringName = &"melee" if _close_range and index in [1, 2, 3] else ACTIONS[index]
	if current == &"swap":
		force = force or _scope_toggle != _player.aim_toggle
		_scope_toggle = _player.aim_toggle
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
	if not _touch_hint and current in [&"fire", &"melee", &"reload", &"interact", &"dodge", &"aim", &"swap"]:
		var scope_lesson := index == 6 and current in [&"swap", &"aim"]
		var binding := EchoCopy.binding(&"weapon_5" if scope_lesson else current)
		var scope := EchoCopy.binding(&"aim") if scope_lesson else ""
		force = force or binding != _lesson_key or scope != _scope_key
		_lesson_key = binding
		_scope_key = scope
	if current == _last_action and not force:
		return
	_last_action = current
	%Hint.modulate = Color.WHITE
	var highlighted: StringName = &"swap" if current in [&"cycle", &"use_ranged"] else current
	var evaded: bool = current == &"dodge" and (&"dodged" in _confirmed or &"perfect_dodge" in _confirmed)
	if evaded or current in _confirmed or current in [&"advance", &"refilling", &"ready"]:
		highlighted = &""
	_guide.point_to(highlighted)
	if index == 0 and _calibration != null and _touch_hint:
		%Hint.text = _calibration.movement_instruction()
	elif current == &"interact" and _touch_hint and _touch.is_visible_in_tree():
		var button: Button = _touch.button(&"interact")
		%Hint.text = GameText.text("field.tap_action", "Tap {button}", {"button": button.label_text})
	elif current == &"advance":
		%Hint.text = GameText.text("field.cross_back", "Avoid acid and clear the bridge", {})
	elif current == &"use_ranged":
		%Hint.text = GameText.text("field.use_ranged", "Switch to a loaded weapon", {})
	elif current == &"refilling":
		%Hint.text = GameText.text("field.refilling", "Reloading. Watch the passage", {})
	elif current == &"ready":
		%Hint.text = GameText.text("field.loaded", "Ready for the next wave", {})
	elif current == &"cycle":
		%Hint.text = GameText.text("field.cross_swap", "Cycle to Sniper", {})
	elif index == 6 and _scope_toggle and current in [&"swap", &"aim"]:
		if not _touch_hint:
			%Hint.text = GameText.text("field.tap_sniper_desk", "{key} for Far Beacon, {aim} to toggle scope",
					{"key": _lesson_key, "aim": _scope_key})
		elif current == &"aim":
			%Hint.text = GameText.text("field.tap_scope", "Tap Aim and drag to track", {})
		else:
			%Hint.text = GameText.text("field.tap_sniper", "Switch to Far Beacon, then tap Aim", {})
	elif current == &"aim" and _touch_hint:
		%Hint.text = GameText.text("field.scoped", "Hold Aim and drag to track", {})
	elif current != ACTIONS[index] and current == &"move":
		%Hint.text = GameText.text("field.ready", "Face the marked device", {})
	elif current != ACTIONS[index] and current == &"fire":
		%Hint.text = GameText.text("field.next", "Watch the flanks", {})
	else:
		var line: int = 2 if current == &"melee" else index
		var row: Array = LINES[line]
		var prefix: String = "field.%d." % line
		if _touch_hint:
			%Hint.text = GameText.text(prefix + "touch", row[2], {})
		else:
			%Hint.text = GameText.text(prefix + "desk", row[3], {"key": _lesson_key, "aim": _scope_key})
	_fit_guide()


func _fit_guide() -> void:
	_guide.fit_hint()


func _pause_cues(hold: bool) -> void:
	if _battle != null:
		_battle.hold(hold)
	_rail.hold(hold)
	_signals.set_frozen(hold)
	for voice: AudioStreamPlayer in [_voice, $Sweep]:
		voice.stream_paused = hold


func _stop_cues() -> void:
	_rail.silence()
	_signals.reset()
	_voice.stop()
	_voice.stream_paused = false
	_next_voice = false
	$Sweep.stop()


func _finish() -> void:
	_restore_priming()
	if _drama != null:
		_drama.reset()
		_camera.environment = _film_environment
	_visor.clear()
	active = false
	preparing = false
	_film.hide()
	_radio.reset()
	if _stage != null:
		_stage.reset()
		_station.hide()
	_restore_effects()
	_player.camera.make_current()
	_stop_cues()
	finished.emit()
	if index == 0 and _calibration != null:
		_calibration.begin(_player, _game)


func _end_calibration() -> void:
	if _calibration != null:
		_calibration.cancel()
		_calibration.stop_field()


func _restore_effects() -> void:
	if is_instance_valid(_hidden_fx):
		_hidden_fx.show()
	_hidden_fx = null
	for layer: CanvasLayer in _suspended:
		if is_instance_valid(layer):
			layer.show()
	_suspended.clear()


func _report_film(phase: String) -> void:
	if is_instance_valid(_game) and is_instance_valid(_game.campaign_metrics):
		_game.campaign_metrics.film("opening" if index == 0 else "ending", phase)


func _exit_tree() -> void:
	if active:
		_report_film("close")
	_restore_priming()
	_restore_effects()


func _refresh_caption() -> void:
	if _story.sequences.has(index):
		var current: Story.Beat = _beat if _beat != null else _story.sequences[index][0]
		_caption.get_node("Index").text = Story.title(current.role)
		_caption.get_node("Name").text = GameText.text("train.title.%d" % index, Story.HEADINGS[index], {})
		_caption.get_node("Line").text = GameText.text("train.line." + current.id, current.line, {})
		return
	var prefix: String = "field.%d." % index
	var row: Array = LINES[index]
	_caption.get_node("Index").text = GameText.text("field.index", "BELFRY    /    FIELD ORDER   {n}", {"n": "%02d" % (index + 1)})
	_caption.get_node("Name").text = GameText.text(prefix + "title", row[0], {})
	_caption.get_node("Line").text = GameText.text(prefix + "line", row[1], {})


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
			%Hint.text = GameText.text("lesson.valve.return", "Return to the valve to keep it turning", {})
		else:
			%Hint.text = GameText.text("lesson.valve.hold", "Stay by the valve. No need to hold Use", {})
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
		%Hint.text = GameText.text("train.operate", "Tap Use at a valve and stay near it", {}) if _touch_hint else GameText.text("train.operate_key", "Press {key} at a valve and stay near it", {"key": EchoCopy.binding(&"interact")})
	else:
		%Hint.text = GameText.text("train.hint.%d" % index, Story.HINTS[index], {})
	_fit_guide()


# The full take is sampled once. Changing lines cannot restart the rig,
# change the view, or advance the performance to the next subtitle.
func _sample_timeline(at: float, sound: bool = true) -> void:
	var progress := clampf(at / _duration, 0.0, 1.0)
	_direct_scene(at, progress, sound)
	$HudLayer/Film/Time.anchor_right = progress
	var sequence: Array = _story.sequences[index]
	var time: float = at
	for part: Story.Beat in sequence:
		if time >= part.duration and part != sequence.back():
			time -= part.duration
			continue
		if _beat != part:
			_line_end = at - time + part.duration
			_begin_beat(part, sound)
			_radio.current(part, sound and part.id != "call")
		var t: float = clampf(time / part.duration, 0.0, 1.0)
		if sound and _next_voice and part.stream != null:
			var delay := Story.FINN_DELAY if part.id == "vitals" else 0.11
			if time >= delay:
				_next_voice = false
				_voice.stream = part.stream
				if time - delay < part.stream.get_length():
					_voice.play(maxf(0.0, time - delay))
		# Give the eye a short rest at each speaker change. The film, rain,
		# score and camera keep running through these quiet intervals.
		var clear := 0.20
		if part.id == "hit":
			clear = 4.54
		elif part.id == "spring":
			clear = 1.02
		elif part.id == "knockback":
			clear = 1.65
		_caption.modulate.a = smoothstep(0.0, 0.13, time) * smoothstep(clear, clear + 0.16, part.duration - time)
		if part.id == "vitals":
			var speech := Story.FINN_DELAY + Story.FINN_FIRST_WORD
			var tail := Story.FINN_DELAY + part.stream.get_length()
			_caption.modulate.a *= smoothstep(speech - 0.10, speech + 0.12, time) * (1.0 - smoothstep(tail, tail + 0.28, time))
		elif part.id in ["link","lost"]:
			var finish := part.stream.get_length()+.18
			_caption.modulate.a *= 1.-smoothstep(finish,finish+.24,time)
		if index == 0:
			_visor.sample(part.id, at, _touch.safe_insets(), _camera)
			if part.id == "call":
				_call_caption(part, at, sound)
			if sound:
				_signals.frame(StringName(part.id), t)
		_radio.align_caption()
		return


# Delay both histories and the speaker credit until the second sentence.
func _call_caption(part: Story.Beat, at: float, sound: bool) -> void:
	var known: bool = at >= _visor.IDENTIFY
	var line := GameText.text("train.line.call",part.line,{})
	var cut := line.find("。" if line.contains("。") else ".")+1
	if cut > 0 and cut < line.length():
		_caption.get_node("Line").text = line.substr(cut).strip_edges() if known else line.left(cut)
	_caption.get_node("Index").text = Story.title(part.role) if known else GameText.text("visor.unknown","UNKNOWN SIGNAL",{})
	if sound and known and not _identified:
		_identified = true
		transmission.remember(part)
		_radio.current(part,true)


# Dialogue owns subtitles and audio only. Never seek a rig or reframe here.
func _begin_beat(part: Story.Beat, sound: bool) -> void:
	_beat = part
	_identified = false
	_refresh_caption()
	if sound:
		_voice.stop()
		_next_voice = true
		if index == 0 and part.id != "call":
			transmission.remember(part)
		_rail.cue(part.cue)
	else:
		_beat = null


func _direct_scene(at: float, progress: float, sound: bool) -> void:
	if index == 0:
		_front_frame(at, sound)
		# The matte retracts over the actual spawn view before input returns.
		var edge := 43.0 * (1.0 - smoothstep(_duration - 2.2, _duration - 0.15, at))
		$HudLayer/Film/Upper.offset_bottom = edge
		$HudLayer/Film/Lower.offset_top = -edge
		_shade.modulate.a = clampf(edge / 43.0, 0.0, 1.0)
		return
	_station.show()
	var fade_in := smoothstep(0.0, 0.52, at)
	var fade_out := smoothstep(0.0, 1.4, _duration - at)
	$HudLayer/Film/Shutter.color.a = 1.0 - fade_in * fade_out
	_station.frame(_camera, &"passenger", progress)
	_stage.sample(_camera, _station, at, progress)
	if sound:
		_signals.frame(&"home", clampf(at / 6.0, 0.0, 1.0))
