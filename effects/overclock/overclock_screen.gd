class_name OverclockScreen
extends CanvasLayer
## Overclock full-screen effect (FX-02). Driven only by CombatEvents.overclock_started /
## overclock_ended (through EffectsDirector when present). Real-time clock: slow motion does not
## stretch the 0.3 s start flash. Layer 0 = above the 3D view, below HudLayer (layer 1).

@export var flash_time: float = 0.3
## Peak of the start flash; matches ShotPunch.big_flash so T4 and overclock flashes look alike.
## The peak is held for flash_hold seconds (one or two frames), then fades over flash_time.
@export var flash_peak: float = 0.85
@export var flash_hold: float = 0.05
@export var wave_time: float = 0.55
@export var fade_in_time: float = 0.25
@export var fade_out_time: float = 0.5
@export var pulse_rate_hz: float = 1.6
@export var chapter_colors: Array[Color] = [Color("#35e8ff"), Color("#ff2ad6"), Color("#7dff5a"), Color("#ffb432")]

var active: bool = false
var level: float = 0.0
## White start-flash strength last drawn (0..1); read by gore stars for the peak budget (FXT-04).
var flash_level_now: float = 0.0
var _flash_t: float = 99.0
var _wave_t: float = 99.0
var _pulse_t: float = 0.0
var _director: Node = null
var _last_ms: int = 0

@onready var _rect: ColorRect = $Effect
@onready var _mat: ShaderMaterial = _rect.material as ShaderMaterial


func _ready() -> void:
	_rect.visible = false
	_last_ms = Time.get_ticks_msec()
	add_to_group(&"effects_module")
	add_to_group(&"screen_flash")
	var dir_script: Script = load("res://effects/effects_director.gd") as Script
	var director: Node = dir_script.call(&"find", self) if dir_script != null else null
	if director != null:
		effects_director_ready(director)
	else:
		var bus: Node = get_node_or_null(^"/root/CombatEvents")
		if bus != null:
			bus.connect(&"overclock_started", start)
			bus.connect(&"overclock_ended", stop)


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director):
		_director.call(&"unregister_owner", self)


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		if bus.is_connected(&"overclock_started", start):
			bus.disconnect(&"overclock_started", start)
		if bus.is_connected(&"overclock_ended", stop):
			bus.disconnect(&"overclock_ended", stop)
	director.call(&"register_handler", &"overclock_started", start)
	director.call(&"register_handler", &"overclock_ended", stop)
	director.connect(&"chapter_changed", set_chapter)
	director.connect(&"cleared", reset)
	set_chapter(int(director.get(&"chapter")))
	if bool(director.get(&"overclock_active")) and not active:
		start()


func set_chapter(chapter: int) -> void:
	var i: int = 0 if chapter <= 1 else 2
	if chapter_colors.size() >= i + 2:
		_mat.set_shader_parameter(&"color_a", chapter_colors[i])
		_mat.set_shader_parameter(&"color_b", chapter_colors[i + 1])


func start() -> void:
	active = true
	_flash_t = 0.0
	_wave_t = 0.0
	_pulse_t = 0.0
	_rect.visible = true
	_mat.set_shader_parameter(&"time_seed", randf() * 100.0)


func stop() -> void:
	active = false


## Immediate hide (level restart).
func reset() -> void:
	active = false
	level = 0.0
	flash_level_now = 0.0
	_flash_t = 99.0
	_wave_t = 99.0
	_rect.visible = false


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var dt: float = minf(float(now - _last_ms) / 1000.0, 0.1)
	_last_ms = now
	if get_tree().paused:
		return
	if not _rect.visible:
		return
	var target: float = 1.0 if active else 0.0
	var rate: float = 1.0 / maxf(fade_in_time if active else fade_out_time, 0.01)
	level = move_toward(level, target, dt * rate)
	_flash_t += dt
	_wave_t += dt
	_pulse_t += dt
	# Start flash and shockwave are camera feedback: scaled by FeedbackDirector.camera_strength
	# (FXT-02). The edge bands show the overclock state and stay at full strength.
	var cam_k: float = _camera_strength()
	var flash: float = 1.0 if _flash_t < flash_hold else clampf(1.0 - (_flash_t - flash_hold) / flash_time, 0.0, 1.0)
	flash = flash * flash * flash_peak * cam_k
	flash_level_now = clampf(flash, 0.0, 1.0)
	var wave_k: float = _wave_t / wave_time
	var pulse: float = pow(0.5 + 0.5 * sin(_pulse_t * TAU * pulse_rate_hz), 3.0)
	_mat.set_shader_parameter(&"level", level)
	_mat.set_shader_parameter(&"flash", flash)
	_mat.set_shader_parameter(&"wave_radius", lerpf(0.05, 1.1, wave_k) if wave_k < 1.0 else -1.0)
	_mat.set_shader_parameter(&"wave_strength", ((1.0 - wave_k) if wave_k < 1.0 else 0.0) * cam_k)
	_mat.set_shader_parameter(&"pulse", pulse)
	if not active and level <= 0.0 and flash <= 0.0 and wave_k >= 1.0:
		_rect.visible = false
		flash_level_now = 0.0


## Current white start-flash strength (FXT-04 peak budget for other effect layers).
func flash_level() -> float:
	return flash_level_now


var _feedback: Node = null
var _feedback_lookup_at: int = -100000


## FeedbackDirector.camera_strength (settings "镜头反馈强度"), 1 when there is no director.
func _camera_strength() -> float:
	if _feedback == null or not is_instance_valid(_feedback):
		_feedback = null
		var now: int = Time.get_ticks_msec()
		if now - _feedback_lookup_at > 1000:
			_feedback_lookup_at = now
			var tree: SceneTree = get_tree()
			_feedback = tree.get_first_node_in_group(&"feedback_director")
			if _feedback == null:
				_feedback = tree.root.find_child("FeedbackDirector", true, false)
	if _feedback == null:
		return 1.0
	var v: Variant = _feedback.get(&"camera_strength")
	return clampf(float(v), 0.0, 1.0) if v != null else 1.0
