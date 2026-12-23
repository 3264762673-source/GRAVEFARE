extends Control
## A passive check on the first live walk. Orders owns the clock, camera handoff
## and radio priority. This display only observes the player and weapon system.

const CUES: Array[StringName] = [&"move", &"aim", &"swap", &"vitals", &"ready"]
const MIN_SECONDS: Array[float] = [0.75, 1.3, 1.3, 5.0, 3.0]
const AIM_RADIUS := 32.0

@export_range(0.5, 2.0, 0.1) var walk_metres := 1.0
@export_range(6.0, 30.0, 1.0) var request_seconds := 14.0

var cue: StringName
var target: Vector2

var _game: Node
var _player: FpsPlayer
var _previous: Vector2
var _travel := 0.0
var _bearing: Vector3
var _aligned := false
var _first_gun: WeaponData
var _swapped := false
var _step: int
var _age: float
var _mobile: bool
var _line: String
var _instruction: String
var _needs_voice := false

@onready var _panel: Control = $Panel
@onready var _voice: AudioStreamPlayer = $Voice
@onready var _focus: Node = $"../../MissionFocus"
@onready var _copy: Script = load("res://game/seven/lesson/echo_copy.gd")


func _ready() -> void:
	CombatEvents.weapon_fired.connect(cancel.unbind(2))
	CombatEvents.melee_swung.connect(cancel.unbind(1))
	CombatEvents.player_damaged.connect(cancel.unbind(3))
	CombatEvents.player_died.connect(cancel.unbind(1))
	CombatEvents.execution_started.connect(cancel.unbind(1))
	CombatEvents.enemy_state_changed.connect(_enemy_state)
	CombatEvents.weapon_switched.connect(_check_swap)
	GameText.language_changed.connect(_language_changed)


func _exit_tree() -> void:
	cancel()
	GameText.language_changed.disconnect(_language_changed)


func begin(player: FpsPlayer, game: Node) -> void:
	_player = player
	_game = game
	_previous = Vector2(player.global_position.x, player.global_position.z)
	_travel = 0.0
	_aligned = false
	_first_gun = player.weapons.cycle_target(0)
	_swapped = false
	_mobile = game.touch._touch_enabled()
	_start(0)


func suspend() -> void:
	if visible:
		hide()
		_voice.stream_paused = true


func cancel() -> void:
	if cue == &"":
		return
	hide()
	cue = &""
	_voice.stop()
	_voice.stream_paused = false
	_voice.stream = null
	_player = null
	_game = null


func _enemy_state(enemy: Node3D, state: StringName) -> void:
	if cue != &"" and (state == &"chase" or state == &"windup" or state == &"attack"):
		if _game.level.is_ancestor_of(enemy):
			cancel()


func _check_swap(_id: StringName) -> void:
	if cue == &"" or _swapped:
		return
	var gun := _player.weapons.cycle_target(0)
	_swapped = gun != null and gun != _first_gun and gun.kind == WeaponData.Kind.FIREARM


func movement_instruction() -> String:
	return _copy.instruction(&"move", true)


func _language_changed() -> void:
	if cue == &"":
		return
	_voice.stop()
	_needs_voice = true
	_line = _copy.line(cue)
	_instruction = _copy.instruction(cue, _mobile)


func _speak() -> void:
	_needs_voice = false
	var path := "res://audio/echo/%s/%s.wav" % [GameText.language(), cue]
	if ResourceLoader.exists(path):
		_voice.stream = load(path) as AudioStream
		if _voice.stream != null:
			_voice.play()


func _start(step: int) -> void:
	_step = step
	cue = CUES[step]
	_age = 0.0
	_language_changed()
	if cue == &"aim":
		_bearing = Vector3.ZERO


func _project() -> void:
	var camera := _player.camera
	var view := camera.get_camera_transform()
	if _bearing == Vector3.ZERO:
		# A fixed world direction stays reachable after walking or turning away.
		_bearing = view.basis * Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(14.0))
	var local := view.basis.inverse() * _bearing
	var center := get_viewport_rect().get_center()
	var limit := 135.0 if _mobile else 235.0
	if local.z < -0.001:
		var point := camera.unproject_position(view.origin + _bearing * 10.0)
		# Only the actual projection can satisfy the check. The clamped marker
		# stays in the clear lane and gives directions even outside the frustum.
		_aligned = _aligned or point.distance_to(center) <= AIM_RADIUS
		target = point
	else:
		var turn := -1.0 if local.x < 0.0 else 1.0
		target = center + Vector2(turn * limit, -local.y * 110.0)
	var safe: Vector4 = _game.touch.safe_insets()
	target.x = clampf(target.x, center.x - limit, center.x + limit)
	target.y = clampf(target.y, center.y - 155.0 + safe.y, center.y + 53.0 - safe.w)


func tick(delta: float, live: bool, mobile: bool) -> void:
	if _focus.guiding():
		# The map can steer the camera through the target. Re-anchor when
		# control returns so the assisted turn cannot earn an alignment.
		_bearing = Vector3.ZERO
		suspend()
		return
	if not live or _game.desktop_input.blocked or _game.touch._blocked() or not _player.camera.current:
		suspend()
		return
	if not visible or _mobile != mobile:
		# The player can rebind actions while this display is suspended.
		_mobile = mobile
		_instruction = _copy.instruction(cue, mobile)
	if not visible:
		show()
		_voice.stream_paused = false
	_age += minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	var complete := true
	match cue:
		&"move":
			var here := Vector2(_player.global_position.x, _player.global_position.z)
			_travel += here.distance_to(_previous)
			_previous = here
			complete = _travel >= walk_metres
		&"aim":
			_project()
			complete = _aligned
		&"swap":
			complete = _swapped
	if not complete and _age >= request_seconds:
		cancel()
		return
	if complete and _age >= MIN_SECONDS[_step] and not _voice.playing and not _needs_voice:
		if cue == &"ready":
			cancel()
			return
		# An early firearm switch has already satisfied the next request.
		_start(_step + (2 if cue == &"aim" and _swapped else 1))
		if cue == &"aim":
			_project()
	if _needs_voice:
		_speak()
	# The mobile movement instruction lives in the original thumb-aware strip.
	var instruction := "" if mobile and cue == &"move" else _instruction
	_panel.present(cue, _line, instruction, _step + 1, _age, target, _game.touch,
			_game.v2_hud._vitals_zone, _voice.playing)
