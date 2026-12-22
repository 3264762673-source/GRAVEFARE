extends Camera3D
## First-person camera. Keeps the base horizontal field of view when the window is narrower than
## the 1280x720 base (camera-and-controls.md); wider windows show more at the sides.
## Edit base_fov in the inspector, not fov: fov is recomputed at runtime.

## Vertical field of view at the 1280x720 base. D54-FEEL (委托 B §二): 63 degrees vertical = about
## 95 degrees horizontal at 16:9. GameSettings `[video] fov` overrides it at runtime (55-80).
@export var base_fov: float = 63.0
const Pulse = preload("res://game/seven/impact/camera_pulse.gd")
var field_mode: bool = false:
	set(enabled):
		field_mode = enabled
		# Field hands and weapons take their light from the level. The same
		# camera is reused when switching back to the other campaigns.
		for path: NodePath in [^"ViewFill", ^"ViewRim"]:
			var lamp := get_node_or_null(path) as OmniLight3D
			if lamp != null:
				lamp.visible = not enabled
var field_pulse: Pulse = Pulse.new()
var _prior_rate: float = 1.0
## The vertical FOV the weapons' aim FOV, the sprint boost and the view-model poses were authored
## against. Aim/sprint offsets scale by base_fov / reference_fov, and the view model is squeezed in
## camera x/y so it keeps its on-screen size whatever the world FOV setting is.
@export var reference_fov: float = 70.0
## Never exceed this vertical field of view on very narrow windows.
@export var max_fov: float = 100.0
## Extra vertical FOV while sprinting forward on the ground (design.md 冲刺 FOV).
@export var sprint_fov_boost: float = 4.0
## Seconds for the sprint FOV to settle in and out.
@export var sprint_fov_time: float = 0.3
## Forward lean (degrees, positive = look down) while sprinting: the heavy body drives the view.
@export var sprint_lean_degrees: float = 1.0
## Reserve room for the direction of an incoming hit during a sprint.
@export_range(0.0, 0.6, 0.01) var field_lean_degrees: float = 0.28
## Total extra field of view at the crest of a dash, including sprint.
@export_range(0.0, 8.0, 0.1) var dash_fov_boost: float = 6.4
@export_range(0.0, 0.6, 0.01) var dash_bank_degrees: float = 0.48
## Fraction of the walking motion retained during a burst.
@export_range(0.0, 1.0, 0.01) var firing_stride: float = 0.24
## Subtle head bob at walking speed; scaled up while sprinting and faded out while aiming.
@export var bob_height: float = 0.016
## Side-to-side sway and roll of the heavy stride (metres / degrees).
## D54-FEEL: less side-to-side head sway while strafing (was 0.007 m / 0.22 degrees).
@export var bob_lateral: float = 0.003
@export var bob_roll_degrees: float = 0.08
## D54-FEEL landing: one short dip with no rebound (critically damped spring).
@export var land_stiffness: float = 160.0
@export var land_damping: float = 26.0
## The helmet settles ahead of the hands. The same rate sets both the
## initial downward speed and the return, preserving peak travel.
@export_range(16.0, 28.0, 0.5) var field_landing_rate: float = 21.0

## Extra pitch/yaw kick from presentation (recoil, melee, kick), in radians, driven by a damped
## spring. Written by FpsPlayer; never changes the player's aim state.
var kick_offset: Vector2 = Vector2.ZERO
## Kick target/impulse from FeedbackDirector (hits, shakes) in radians. It sets this each frame and
## never writes rotation: this camera is the only writer of its own rotation.
var feedback_kick: Vector2 = Vector2.ZERO
var _kick_velocity: Vector2 = Vector2.ZERO
var _kick_stiffness: float = 180.0
var _kick_damping: float = 18.0
## Short camera roll around the view axis (design.md HUD v2 镜头倾斜): damage, T4 hits and
## explosions add a small angle; a spring returns it to zero. Scaled by camera_strength.
var _roll: float = 0.0
var _roll_velocity: float = 0.0
var _roll_stiffness: float = 110.0
var _roll_damping: float = 13.0
var _roll_toggle: float = 1.0
## Aim-down-sights blend (0 = hip, 1 = fully aimed) and the per-weapon target.
var aim_blend: float = 0.0
var _aim_target: float = 0.0
var _aim_fov: float = 70.0
var _aim_time: float = 0.18
## Sprint FOV blend and landing dip (both presentation-only).
var _sprint_target: float = 0.0
var _sprint_mix: float = 0.0
var _dash_phase: float = 1.0
var _dash_duration: float = 0.32
var _dash_direction: Vector3 = Vector3.ZERO
var _dash_widening: float = 0.0
var _brace_left: float = 0.0
var _brace: float = 0.0
var _land_dip: float = 0.0
var _land_velocity: float = 0.0
var _bob_t: float = 0.0
var _bob_amount: float = 0.0
var _bob_roll: float = 0.0
## Temporary field-of-view reduction in degrees (execution punch-in), written by FeedbackDirector.
var punch_fov: float = 0.0:
	set(value):
		punch_fov = value
		_apply_fov()
var _fitted_fov: float = 70.0
var _settings: Node


func _ready() -> void:
	keep_aspect = Camera3D.KEEP_HEIGHT
	get_viewport().size_changed.connect(_fit)
	_bind_settings()
	CombatEvents.player_damaged.connect(_on_player_damaged)
	CombatEvents.hit_landed.connect(_on_hit_landed)
	CombatEvents.explosion.connect(_on_explosion)
	CombatEvents.level_started.connect(_on_level_started)
	_fit()


func _on_level_started(_id: StringName, _chapter: int) -> void:
	if not field_mode:
		return
	# Only bind the newly installed level. The old mission can still be in
	# the group until the end of this frame on checkpoint recovery.
	var host: Node = get_node_or_null("../../..")
	var level: Node = host.get(&"level") if host != null and &"level" in host else null
	var mission: Node = level.get_node_or_null("Mission") if level != null else null
	if mission != null and mission.has_signal(&"staging") and not mission.is_connected(&"staging", _on_staging):
		mission.connect(&"staging", _on_staging)


func _on_staging(_active: bool) -> void:
	if not field_mode:
		return
	# A film pauses the tree around a camera handoff. Discard both the
	# pose on entry and contacts queued while another camera owned the shot.
	reset_view()
	var view: Node = get_node_or_null("ViewModel")
	if view != null and view.has_method(&"clear_field_motion"):
		view.call(&"clear_field_motion")


## Second-order kick: `degrees` is (horizontal, vertical), vertical negative = view kicks up.
func add_spring_kick(degrees: Vector2, stiffness: float, damping: float) -> void:
	if field_mode:
		field_pulse.request(degrees, 0.24, 0.14)
		return
	_kick_stiffness = maxf(stiffness, 1.0)
	_kick_damping = maxf(damping, 0.5)
	# The shot offsets the view immediately, then the spring pulls it back (weighty recoil).
	var impulse := Vector2(deg_to_rad(degrees.x), deg_to_rad(degrees.y))
	kick_offset += impulse
	_kick_velocity += impulse * 4.0


## Short roll impulse around the view axis, in degrees (positive = counter-clockwise).
func add_roll_kick(degrees: float, stiffness: float = 110.0, damping: float = 13.0) -> void:
	if field_mode:
		return
	_roll_stiffness = maxf(stiffness, 1.0)
	_roll_damping = maxf(damping, 0.5)
	var impulse := deg_to_rad(degrees)
	_roll += impulse
	_roll_velocity += impulse * 4.0


func roll_degrees() -> float:
	return rad_to_deg(_roll)


## Aim target, updated by FpsPlayer each physics tick. `fov_degrees` is the weapon's vertical FOV
## at the 1280x720 base; `seconds` comes from the weapon's ergonomics.
func set_aim(active: bool, fov_degrees: float, seconds: float) -> void:
	_aim_target = 1.0 if active else 0.0
	# Finish easing out through the outgoing scope even if the next
	# weapon has already been equipped.
	if field_mode and not active and aim_blend > 0.0:
		return
	_aim_fov = fov_degrees
	_aim_time = maxf(seconds, 0.01)


## Eased 0..1 aim amount for sensitivity and wobble decisions.
func aim_amount() -> float:
	return aim_blend * aim_blend * (3.0 - 2.0 * aim_blend)


func set_sprint(active: bool) -> void:
	_sprint_target = 1.0 if active else 0.0


func start_field_dodge(seconds: float, direction: Vector3) -> void:
	if not field_mode or _camera_strength() <= 0.0:
		return
	_dash_direction = direction.normalized()
	_dash_duration = maxf(seconds, 0.05)
	_dash_phase = 0.0


func field_shot(direction: Vector2, heavy: bool) -> void:
	# Only an accepted shot settles the stride. Repeated shots extend the
	# hold without restarting its attack or changing the zoom.
	_brace_left = 0.22 if heavy else 0.16
	field_pulse.request(direction, 0.45 if heavy else 0.15, 0.22 if heavy else 0.09)


func _clear_stride() -> void:
	_dash_phase = 1.0
	_dash_widening = 0.0
	_brace_left = 0.0
	_brace = 0.0


## Small downward camera dip after a landing (impact 0.2..1.5).
func add_landing(impact: float) -> void:
	var strength: float = _camera_strength()
	if strength <= 0.0:
		return
	# Field shake is mixed at presentation, so a slider change also
	# attenuates an impact already in flight.
	var amount: float = clampf(impact, 0.0, 1.5) * (1.0 if field_mode else strength)
	if amount <= 0.0:
		return
	if field_mode:
		# At the default rate the single trough is at 36 ms. Even the
		# strongest landing stays below 89 mm with no hard clip or bounce.
		var start: float = 0.03125 * amount
		if start > _land_dip:
			_land_dip = start
			_land_velocity = 3.0 * field_landing_rate * start
		return
	_land_dip = minf(_land_dip + 0.050 * amount, 0.095)
	_land_velocity += 0.80 * amount


## Clear every presentation offset (death, respawn, level restart) and return to hip FOV.
func reset_view() -> void:
	_prior_rate = Engine.time_scale
	_clear_stride()
	field_pulse.clear()
	kick_offset = Vector2.ZERO
	_kick_velocity = Vector2.ZERO
	feedback_kick = Vector2.ZERO
	_roll = 0.0
	_roll_velocity = 0.0
	punch_fov = 0.0
	aim_blend = 0.0
	_aim_target = 0.0
	_aim_fov = reference_fov
	_sprint_target = 0.0
	_sprint_mix = 0.0
	_land_dip = 0.0
	_land_velocity = 0.0
	_bob_t = 0.0
	_bob_amount = 0.0
	_bob_roll = 0.0
	position = Vector3.ZERO
	rotation = Vector3.ZERO
	_apply_fov()


func _on_player_damaged(amount: float, from_direction: Vector3, _source: StringName) -> void:
	var strength := _camera_strength()
	if strength <= 0.0 or from_direction.length() < 0.001:
		return
	var local := global_basis.inverse() * from_direction
	var side := -1.0 if local.x >= 0.0 else 1.0
	var degrees := 2.0 + clampf((amount - 10.0) / 20.0, 0.0, 1.0) * 2.0
	add_roll_kick(side * degrees * strength)


## T4+ impacts (execution, point-blank shotgun, overclock kill) add a stronger roll.
func _on_hit_landed(info: HitInfo) -> void:
	if info == null or info.tier < HitInfo.TIER_EXECUTION:
		return
	var strength := _camera_strength()
	if strength <= 0.0:
		return
	var side := _side_of(info.position)
	add_roll_kick(side * 3.5 * strength)


func _on_explosion(position: Vector3, _radius: float) -> void:
	var strength := _camera_strength()
	if strength <= 0.0:
		return
	var distance := global_position.distance_to(position)
	var degrees := 4.0 if distance <= 4.0 else (3.0 if distance <= 8.0 else 2.0)
	add_roll_kick(_side_of(position) * degrees * strength)


func _side_of(world_position: Vector3) -> float:
	var local := global_basis.inverse() * (world_position - global_position)
	if absf(local.x) < 0.05:
		_roll_toggle = -_roll_toggle
		return _roll_toggle
	return -1.0 if local.x >= 0.0 else 1.0


func _camera_strength() -> float:
	var scene := get_tree().current_scene
	var feedback := scene.get_node_or_null("GameRoot/FeedbackDirector") if scene != null else null
	if feedback == null:
		return 1.0
	var value: Variant = feedback.get(&"camera_strength")
	return float(value) if value != null else 1.0


## Read the player's FOV setting from GameRoot/GameSettings (systems read values there) and follow
## its `changed` signal. Fixtures without a GameRoot keep the inspector value.
func _bind_settings() -> void:
	if _settings != null and is_instance_valid(_settings):
		return
	var scene := get_tree().current_scene if is_inside_tree() else null
	var node := scene.get_node_or_null("GameRoot/GameSettings") if scene != null else null
	if node == null or not node.has_signal(&"changed"):
		return
	_settings = node
	node.connect(&"changed", _on_setting_changed)
	_on_setting_changed(&"fov")


func _on_setting_changed(key: StringName) -> void:
	if field_mode and key == &"camera_strength" and float(_settings.get(key)) <= 0.0:
		# Settings can be adjusted while paused. Never replay the old
		# jolt if strength goes back up before the next rendered frame.
		_quiet_view()
		_apply_fov()
		return
	if key != &"fov" or _settings == null:
		return
	var value: Variant = _settings.get(&"fov")
	if value == null:
		return
	set_base_fov(float(value))


## Apply a vertical base FOV (degrees, clamped 55-80) and refit the window.
func set_base_fov(degrees: float) -> void:
	base_fov = clampf(degrees, 55.0, 80.0)
	_fit()


## Horizontal FOV in degrees for a vertical FOV at an aspect ratio (settings label, checks).
static func horizontal_fov(vertical_degrees: float, aspect: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(vertical_degrees) * 0.5) * aspect))


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if _settings == null:
		_bind_settings()
	if field_mode:
		_field_frame(delta)
		return
	# The stiff automatic kick is unstable at a single 30 Hz Euler step.
	# Divide a slow frame into the same 60 Hz steps as the authored motion.
	var steps: int = maxi(1, ceili(delta * 60.0 - 0.0001))
	var dt: float = delta / float(steps)
	for step in steps:
		_kick_velocity += (-kick_offset * _kick_stiffness - _kick_velocity * _kick_damping) * dt
		kick_offset += _kick_velocity * dt
		_roll_velocity += (-_roll * _roll_stiffness - _roll_velocity * _roll_damping) * dt
		_roll += _roll_velocity * dt
		_land_velocity += (-_land_dip * land_stiffness - _land_velocity * land_damping) * dt
		_land_dip += _land_velocity * dt
	var offset: Vector2 = feedback_kick + kick_offset
	rotation = Vector3(offset.y - deg_to_rad(sprint_lean_degrees) * _sprint_mix,
		offset.x, _roll + _bob_roll)
	# Aim snap is a time-based blend (not an instant FOV cut); sprint settles a little slower.
	aim_blend = move_toward(aim_blend, _aim_target, delta / _aim_time)
	_sprint_mix = lerpf(_sprint_mix, _sprint_target, 1.0 - exp(-delta / maxf(sprint_fov_time * 0.4, 0.01)))
	_update_bob(delta, _camera_strength())
	_apply_fov()


func _quiet_view() -> void:
	field_pulse.step(0.0, 0.0)
	_clear_stride()
	_land_dip = 0.0
	_land_velocity = 0.0
	_sprint_mix = 0.0
	_bob_amount = 0.0
	_bob_roll = 0.0
	rotation = Vector3.ZERO
	position = Vector3.ZERO


func _field_frame(delta: float) -> void:
	# A contact can start or release slow motion during this physics tick.
	# The completed frame still belongs to the previous rate.
	var elapsed: float = delta / maxf(_prior_rate, 0.001)
	_prior_rate = Engine.time_scale
	aim_blend = move_toward(aim_blend, _aim_target, delta / _aim_time)
	var strength: float = clampf(_camera_strength(), 0.0, 1.0)
	var body: Node = get_parent().get_parent()
	if strength <= 0.0 or (body != null and body.get(&"alive") == false):
		_quiet_view()
		_apply_fov()
		return
	# Follow the physical dash, but let the trigger settle in real time.
	_dash_phase = minf(1.0, _dash_phase + delta / _dash_duration)
	var dash: float = smoothstep(0.0, 0.24, _dash_phase) - smoothstep(0.24, 1.0, _dash_phase)
	var holding: float = minf(elapsed, _brace_left)
	_brace_left -= holding
	_brace = move_toward(_brace, 1.0, holding / 0.045)
	_brace = move_toward(_brace, 0.0, (elapsed - holding) / 0.15)
	var stride: float = lerpf(1.0, firing_stride, smoothstep(0.0, 1.0, _brace)) * (1.0 - dash)
	var ease: float = 1.0 - exp(-delta / maxf(sprint_fov_time * 0.4, 0.01))
	var cap: float = strength * (1.0 - aim_amount())
	_sprint_mix = minf(lerpf(_sprint_mix, _sprint_target * cap, ease), cap)
	var widening: float = dash_fov_boost * (1.0 - 0.5 * maxf(_dash_direction.z, 0.0))
	_dash_widening = dash * maxf(0.0, widening * cap - sprint_fov_boost * _sprint_mix)
	_apply_fov()
	# Keep the displacement in screen space bounded under magnification.
	var offset: Vector2 = field_pulse.step(elapsed, strength)
	if fov < _fitted_fov:
		offset *= tan(deg_to_rad(fov) * 0.5) / tan(deg_to_rad(_fitted_fov) * 0.5)
	var budget: float = deg_to_rad(Pulse.LIMIT_DEGREES * strength)
	var lean: float = deg_to_rad(field_lean_degrees) * _sprint_mix * stride
	lean *= 1.0 - clampf(offset.length() / budget, 0.0, 1.0)
	offset.y -= lean
	offset = offset.limit_length(budget)
	# Rotation about the viewing ray leaves the reticle on the target.
	# A hard contact takes priority over banking.
	var bank: float = -_dash_direction.x * deg_to_rad(dash_bank_degrees) * dash * cap
	var room: float = sqrt(maxf(0.0, budget * budget - offset.length_squared()))
	rotation = Vector3(offset.y, offset.x, clampf(bank, -room, room))
	if _land_dip > 0.0:
		# Closed-form critically damped return, identical at phone and
		# desktop cadence. No Euler overshoot on a long display interval.
		var rate: float = field_landing_rate
		var decay: float = exp(-rate * elapsed)
		var shift: float = (_land_velocity + rate * _land_dip) * elapsed
		_land_dip = minf(0.095, (_land_dip + shift) * decay)
		_land_velocity = (_land_velocity - rate * shift) * decay
		if _land_dip < 0.0001:
			_land_dip = 0.0
			_land_velocity = 0.0
	_update_bob(delta, 1.0, stride)
	position *= cap


## Subtle vertical camera bob from ground speed; aiming steadies it.
func _update_bob(delta: float, strength: float, stride: float = 1.0) -> void:
	var body := get_parent().get_parent() as CharacterBody3D
	var speed := Vector2(body.velocity.x, body.velocity.z).length() if body != null else 0.0
	var moving := body != null and body.is_on_floor() and speed > 0.8
	var target := 0.0
	if moving:
		_bob_t += delta * (6.0 + speed * 1.6)
		target = bob_height * clampf(speed / 7.5, 0.0, 1.45) * (1.0 - aim_amount()) * strength
	var ease: float = 1.0 - exp(-9.75 * delta) if field_mode else clampf(delta * 9.0, 0.0, 1.0)
	_bob_amount = lerpf(_bob_amount, target, ease)
	_bob_roll = deg_to_rad(bob_roll_degrees) * sin(_bob_t * 0.5) * clampf(_bob_amount / maxf(bob_height, 0.0001), 0.0, 1.0) * (1.0 - aim_amount()) * strength
	var lateral: float = sin(_bob_t * 0.5) * bob_lateral * clampf(_bob_amount / maxf(bob_height, 0.0001), 0.0, 1.0)
	position = Vector3(lateral * stride, sin(_bob_t) * _bob_amount * stride - _land_dip, 0.0)


func _fit() -> void:
	var base_aspect: float = float(ProjectSettings.get_setting("display/window/size/viewport_width")) / float(ProjectSettings.get_setting("display/window/size/viewport_height"))
	var rect: Vector2 = get_viewport().get_visible_rect().size
	var ratio: float = maxf(base_aspect / maxf(rect.x / maxf(rect.y, 1.0), 0.01), 1.0)
	_fitted_fov = minf(rad_to_deg(2.0 * atan(tan(deg_to_rad(base_fov) * 0.5) * ratio)), max_fov)
	_fit_view_model()
	_apply_fov()


## The view model is drawn by this camera, so a wider or narrower world FOV would grow or shrink
## the weapon. Scaling its camera-space x/y by tan(base/2) / tan(reference/2) projects it exactly
## as at reference_fov (screen x = x / (z tan(fov/2))). Presentation only.
func _fit_view_model() -> void:
	var vm := get_node_or_null("ViewModel") as Node3D
	if vm == null:
		return
	var k := tan(deg_to_rad(base_fov) * 0.5) / maxf(tan(deg_to_rad(reference_fov) * 0.5), 0.001)
	vm.scale = Vector3(k, k, 1.0)


## Hip + aim delta + sprint boost - hit punch, all relative to the window-fitted base. Aim and sprint
## keep their authored ratio to reference_fov (an aim FOV of 54 at reference 70 zooms by 54/70).
func _apply_fov() -> void:
	var ratio := base_fov / maxf(reference_fov, 1.0)
	var aim_delta := (_aim_fov - reference_fov) * ratio * aim_amount()
	var widening: float = sprint_fov_boost * _sprint_mix + _dash_widening
	fov = clampf(_fitted_fov + aim_delta + widening * ratio - punch_fov, 20.0, max_fov)
