extends Node2D
## A single burst of brass and ceramic under the HUD. Light hits and the low
## preset keep the original hit marker. Only an active burst updates or draws.

enum Pattern { BRASS, PRECISION, SHEAR, RELEASE }

const CLEAR_RADIUS: float = 56.0
# Angles in screen space. The finisher opens two swept wings, the melee cut
# throws chips along one diagonal and precision splits the cool enamel.
const BRASS: Array[float] = [-0.30, -2.91, 0.56, 2.48]
const PRECISION: Array[float] = [0.0, PI, -0.36, -PI + 0.36]
const SHEAR: Array[float] = [-0.82, PI - 0.82, -0.51, PI - 0.51, -1.24, PI - 1.24]
const RELEASE: Array[float] = [-0.68, -PI + 0.68, -0.34, -PI + 0.34, -0.06, -PI + 0.06]
const HOT: Color = Color(1.0, 0.99, 0.89)
const OXIDE: Color = Color(0.24, 0.065, 0.018)
const PATINA: Color = Color(0.025, 0.16, 0.22)

@export var enabled: bool = true
@export_range(0.08, 0.24, 0.01) var duration: float = 0.14
@export var edge: Color = Color(1.0, 0.88, 0.59)
@export var face: Color = Color(0.92, 0.48, 0.12)
@export var enamel: Color = Color(0.26, 0.91, 1.0)

@onready var _player: FpsPlayer = get_node_or_null("../../../Player") as FpsPlayer
@onready var _feel: FeedbackDirector = get_node_or_null("../../../FeedbackDirector") as FeedbackDirector
@onready var _settings: Node = get_node_or_null("../../../GameSettings")
@onready var _fx: EffectsDirector = EffectsDirector.find(self)
var _contact: Vector3
var _age: float = 0.0
var _strength: int = 0
var _fresh: bool = false
var _pattern: Pattern = Pattern.BRASS
var _execution_id: int = 0
var _turn: float = 1.0
var _gain: float = 0.0
var _prior_scale: float = 1.0

# One unindexed canvas triangle batch per burst. No particle nodes, viewports,
# per-chip draw calls, new textures or animation clocks.
var _points: PackedVector2Array
var _colors: PackedColorArray


func _ready() -> void:
	visibility_changed.connect(_sync_activity)
	# Standalone level previews have no player settings or contact layer.
	if _settings != null:
		_settings.changed.connect(_changed)
	_sync_activity()
	CombatEvents.hit_landed.connect(_on_hit)
	CombatEvents.execution_started.connect(_on_execution_started)
	CombatEvents.execution_finished.connect(_on_execution_finished)


func _sync_activity() -> void:
	# A clipped contact may return while the scene is still visible.
	set_process(is_visible_in_tree())


func _on_execution_started(enemy: Node3D) -> void:
	_execution_id = enemy.get_instance_id() if is_instance_valid(enemy) else 0


func _on_execution_finished(_enemy: Node3D) -> void:
	_execution_id = 0


func _allowed() -> bool:
	return enabled and is_inside_tree() and not get_tree().paused \
			and _player != null and _player.alive and _player.camera.is_current() \
			and is_instance_valid(_settings) and _settings.impact_detail and _settings.flash_strength > 0.0 \
			and _feel != null and _feel.camera_strength > 0.0 \
			and _fx != null and _fx.quality_level != &"low"


func _changed(key: StringName) -> void:
	if not visible or key not in [&"impact_detail", &"camera_strength", &"flash_strength"]:
		return
	if not _allowed():
		hide()
		return
	# An in-flight contact may be dimmed, never relit.
	_gain = minf(_gain, minf(_feel.camera_strength, _settings.flash_strength))
	queue_redraw()


func _classify(info: HitInfo) -> Pattern:
	# Overkill can receive the same tier as an execution. Only the matching
	# victim between the two execution signals earns the wing silhouette.
	if info.is_melee:
		if info.killed and is_instance_valid(info.target) and info.target.get_instance_id() == _execution_id:
			return Pattern.RELEASE
		return Pattern.SHEAR
	return Pattern.PRECISION if info.is_weakpoint else Pattern.BRASS


func _lifetime() -> float:
	return duration * (1.30 if _pattern == Pattern.RELEASE else 1.0)


func _on_hit(info: HitInfo) -> void:
	if info.tier < HitInfo.TIER_HEAVY or info.attacker != _player or not _allowed():
		return
	var power: int = (3 if info.is_melee else 2) if info.killed else 1
	var kind: Pattern = _classify(info)
	# Merge a sweep in favour of the strongest contact. A later equal beat
	# can replace the cooling tail, but never stack another burst on top.
	if visible:
		var priority: int = (power - _strength) * Pattern.size() + kind - _pattern
		if priority <= 0 and _age < _lifetime() * (0.26 if priority == 0 else 0.56):
			return
	if not _project_contact(info.position).is_finite():
		return
	if not visible or not _fresh:
		_turn = -_turn
	_contact = info.position
	_strength = power
	_pattern = kind
	_age = 0.0
	_gain = minf(_feel.camera_strength, _settings.flash_strength)
	_prior_scale = Engine.time_scale
	_fresh = true
	show()
	queue_redraw()
	if not RenderingServer.frame_pre_draw.is_connected(_present):
		RenderingServer.frame_pre_draw.connect(_present, CONNECT_ONE_SHOT)


func _present() -> void:
	# The last beat of a cinematic can arrive after our process callback.
	# The following draw still needs to age, at the rate left by this one.
	_fresh = false
	_prior_scale = Engine.time_scale


func _process(delta: float) -> void:
	# A slow-motion transition must not consume the first rendered flash.
	if not _fresh:
		_age += minf(0.05, delta / maxf(_prior_scale, 0.001))
	_prior_scale = Engine.time_scale
	_fresh = false
	if not visible or _age >= _lifetime() or not _allowed() or _player.camera.is_position_behind(_contact):
		hide()
		return
	queue_redraw()


func _project_contact(point: Vector3) -> Vector2:
	# A melee contact may pass through the camera between physics and draw.
	var camera: Camera3D = _player.camera
	if not point.is_finite() or camera.is_position_behind(point) or camera.to_local(point).z >= -camera.near:
		return Vector2.INF
	var projected: Vector2 = camera.unproject_position(point)
	if not projected.is_finite() or not get_viewport_rect().grow(200.0).has_point(projected):
		return Vector2.INF
	return projected


func _draw() -> void:
	# A redraw can outlive its effect while a window is covered.
	if not visible or _age >= _lifetime() or not _allowed():
		return
	var impact: Vector2 = _project_contact(_contact)
	if not impact.is_finite():
		return
	_points.clear()
	_colors.clear()
	var angles: Array[float] = BRASS
	match _pattern:
		Pattern.PRECISION:
			angles = PRECISION
		Pattern.SHEAR:
			angles = SHEAR
		Pattern.RELEASE:
			angles = RELEASE
	var high: bool = _fx.quality_level == &"high"
	var count: int = angles.size() if high else mini(4, angles.size())
	if _strength == 1:
		count = 2
	var t: float = _age / _lifetime()
	_gain = minf(_gain, minf(_feel.camera_strength, _settings.flash_strength))
	var opacity: float = (1.0 - smoothstep(0.18, 1.0, t)) * _gain
	for i in count:
		_chip(impact, angles[i], i, high, t, opacity)
	if not _points.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), PackedInt32Array(), _points, _colors)


func _chip(impact: Vector2, angle: float, i: int, high: bool, t: float, opacity: float) -> void:
	var release: bool = _pattern == Pattern.RELEASE
	var cool: bool = _pattern == Pattern.PRECISION and i < 2
	var side: float = 1.0 if i % 2 == 0 else -1.0
	var rank: float = float(i >> 1)
	var axis: Vector2 = Vector2.from_angle(angle)
	# Decelerating flight and independent fall let the impulse peel away
	# before the heavier end tumbles. The phase alternates on rapid hits.
	var drift: float = side * _turn
	var travel: float = t * (2.0 - t)
	var fall: float = (25.0 + rank * 5.0) * t * t
	var reach: float = 44.0 + 7.0 * _strength - 9.0 * rank + 5.0 * drift
	var origin: Vector2 = impact + axis * (65.0 + reach * travel) + Vector2.DOWN * fall
	# Preserve both the impact and the HUD ring during view recoil. Translate
	# only near the rim and cull chips pointing through the reticle.
	var margin: float = axis.dot(origin - get_viewport_rect().get_center())
	if margin < CLEAR_RADIUS - 13.0:
		return
	origin += axis * maxf(0.0, CLEAR_RADIUS + 5.0 - margin)
	var scale_factor: float = (1.0 - 0.19 * rank) * (1.0 - 0.66 * t)
	if _strength == 1:
		scale_factor *= 0.74
	var length: float = 31.0 * scale_factor
	var width: float = 6.5 * scale_factor
	if release:
		length *= 1.74
		width *= 1.30
	elif cool:
		length *= 1.29
	if _pattern == Pattern.SHEAR:
		length *= 1.74 if i < 2 else 0.80
		length *= 1.0 + drift * 0.17
	var spin: float = drift * (0.65 + rank * 0.22) * t * t
	var forward: Vector2 = axis.rotated(spin)
	var across: Vector2 = Vector2(-forward.y, forward.x) * side
	var tip: Vector2 = origin + forward * length
	var elbow: Vector2 = origin + forward * (length * 0.32)
	var upper: Vector2 = elbow - across * width
	var lower: Vector2 = elbow + across * width * 0.70
	var light: Color = Color(enamel if cool else edge, opacity)
	var bright: Color = Color(HOT, opacity)
	var body: Color = Color(enamel if cool else face, opacity)
	var dark: Color = Color(PATINA if cool else OXIDE, opacity)
	if high:
		# Transparent vertex falloff around the bevel, never a screen flash.
		var halo: Color = Color(body, 0.0)
		_triangle(origin, elbow - across * width * 2.6, tip, Color(body, opacity * 0.52), halo, halo)
		_triangle(origin, elbow + across * width * 2.2, tip, Color(body, opacity * 0.48), halo, halo)
	# A dark lower bevel stays legible against furnace lights.
	_triangle(origin, lower, tip, body, dark, body)
	_triangle(origin, upper, tip, light, bright, body)
	_triangle(origin, elbow - across * width * 0.47, tip, bright, bright, light)
	if high:
		# A smaller incandescent splinter takes a faster, diverging path.
		var chip: Vector2 = tip + axis * (7.0 + travel * 14.0) + across * (width + travel * 15.0)
		_triangle(chip, chip + axis * (12.0 * scale_factor), chip + across * width * 0.74, bright, body, light)


func _triangle(a: Vector2, b: Vector2, c: Vector2, ca: Color, cb: Color, cc: Color) -> void:
	_points.append(a)
	_points.append(b)
	_points.append(c)
	_colors.append(ca)
	_colors.append(cb)
	_colors.append(cc)
