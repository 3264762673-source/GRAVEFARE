extends Node3D
## One reusable pressure release. Geometry, light and clock belong to this slot.
## No gameplay event, push, cue, damage or physics is produced here.

const Clock := preload("res://effects/grey_blast/cinder/clock.gd")
const Receivers := preload("res://effects/grey_blast/cinder/receivers.gd")
## The hottest fold ends 213 ms after its last 33 ms launch delay.
const HOT_END := 0.25

@export var thin: ShaderMaterial
@export var deep: ShaderMaterial
@export var light_colour: Color = Color("ffb565")
@export_range(0.0, 3.0) var pulse_energy: float = 1.45
@export_range(0.06, 0.32) var pulse_seconds: float = 0.18
@export_range(0.0, 1.34, 0.01) var reflection_rise: float = 1.34
@export var low_mesh: ArrayMesh
@export var medium_mesh: ArrayMesh
@export var high_mesh: ArrayMesh

var take_pulse: Callable
var take_scan: Callable
var read_flash: Callable
var pulse_started: Callable
var cloud: ShaderMaterial
var _clock := Clock.new()
var _room := Receivers.new()
var _patches: int
var _age: float = -1.0
var _speed: float = 1.0
var _energy: float
var _radius: float
var _turn: float
var _reach: float = 30.0
var _flash: float = -1.0
var _flare: float = 1.0
var _drop: float = 0.0
var _wall: bool = false
var _retired: bool = false
var _start_frame: int
var _halo: float = 1.0
var _halo_eye: Camera3D
var _base_energy: float

@onready var _sheet: MeshInstance3D = $Sheet
@onready var _pulse: OmniLight3D = $Pulse
@onready var _material: ShaderMaterial = _sheet.material_override as ShaderMaterial
@onready var _contact: MultiMeshInstance3D = $Contact
@onready var _salt: ShaderMaterial = _contact.material_override as ShaderMaterial


func _ready() -> void:
	top_level = true
	# Allocate after scene-local duplication so the dummy renderer never
	# needs to read back and copy a live GPU instance buffer.
	_contact.multimesh.instance_count = 3
	cloud = thin
	_contact.multimesh.visible_instance_count = 0
	stop()


func quality(tier: StringName, allow_depth: bool = true) -> void:
	cloud = thin if tier == &"low" or not allow_depth else deep
	match tier:
		&"low":
			_sheet.mesh = low_mesh
			_energy = 0.0
			_reach = 22.0
		&"medium":
			_sheet.mesh = medium_mesh
			_energy = pulse_energy * 0.68
			_reach = 28.0
		_:
			_sheet.mesh = high_mesh
			_energy = pulse_energy
			_reach = 35.0
	if has_pulse():
		_use_cloud()
	if is_active():
		_draw_at(_age)


func is_active() -> bool:
	return _age >= 0.0


func has_pulse() -> bool:
	return is_active() and _flash >= 0.0


func retire_light() -> void:
	_retired = true
	_clock.yield_light(_age)
	_draw_at(_age)


func play(at: Vector3, radius: float, _duration: float, _share: float, seed_value: int) -> void:
	_reset_halo()
	_flash = take_pulse.call(at) if take_pulse.is_valid() else -1.0
	_retired = false
	_clock.reset()
	_room.clear()
	_start_frame = Engine.get_frames_drawn()
	global_position = at
	_radius = radius
	_turn = float(seed_value & 65535) / 65536.0
	_pulse.light_color = light_colour
	_pulse.omni_range = clampf(radius * 0.88, 1.0, 3.8)
	_contact.hide()
	if _flash >= 0.0:
		_find_receivers(at)
		_use_cloud()
	else:
		# A negative _flash selects the ordinary 740 ms sheet. Its own
		# peak is independent of any previous scan occupying this slot.
		_flare = clampf(read_flash.call(), 0.0, 1.0) if read_flash.is_valid() else 1.0
		_material.set_shader_parameter(&"flare", _flare)
		set_deck(0.66)
		_sheet.material_override = _material
	_age = 0.0
	_draw_at(_age)
	if has_pulse() and pulse_started.is_valid():
		pulse_started.call(self)
	show()
	set_process(true)


## Static deck measured by the director's existing scorch query. Direct
## previews retain their old 66 cm reference. Never borrow a pulse receiver.
func set_deck(drop: float) -> void:
	if _flash < 0.0:
		_material.set_shader_parameter(&"deck_drop", drop if drop <= 1.34 else -1.0)


func _use_cloud() -> void:
	_sheet.material_override = cloud
	cloud.set_shader_parameter(&"cuts", _room.cuts)


func set_speed(multiplier: float) -> void:
	_speed = multiplier


func stop() -> void:
	_base_energy = 0.0
	_reset_halo()
	hide()
	_contact.hide()
	_age = -1.0
	_room.clear()
	_clock.reset()
	_contact.multimesh.visible_instance_count = 0
	_pulse.hide()
	_pulse.light_energy = 0.0
	set_process(false)


## Dim the existing halo without changing the physical core, floor, dust
## or shared clock. A late receipt must not replay the first draw.
func shade_halo(eye: Camera3D, strength: float) -> void:
	if _flash <= 0.0 or _retired or _halo < 1.0 or strength >= 1.0:
		return
	_halo_eye = eye
	_apply_halo(clampf(strength, 0.0, 1.0))
	RenderingServer.frame_pre_draw.connect(_check_eye)


## A pause-menu reduction takes effect on the displayed sample immediately.
## Raising the setting only applies to future releases.
func limit_flash(ceiling: float) -> void:
	if not is_active() or _retired:
		return
	if not has_pulse():
		if ceiling < _flare:
			_flare = maxf(0.0, ceiling)
			_material.set_shader_parameter(&"flare", _flare)
			_light()
		return
	if ceiling >= _flash:
		return
	var displayed: Vector4 = cloud.get_shader_parameter(&"burst")
	if displayed.x >= maxf(HOT_END, pulse_seconds):
		return
	_flash = maxf(0.0, ceiling)
	if _flash == 0.0:
		_base_energy = 0.0
		_reset_halo()
	_draw_at(displayed.x)


func _apply_halo(weight: float) -> void:
	_halo = weight
	thin.set_shader_parameter(&"halo", weight)
	deep.set_shader_parameter(&"halo", weight)
	_salt.set_shader_parameter(&"halo", weight)
	_light()


func _reset_halo() -> void:
	if _halo >= 1.0:
		return
	_halo_eye = null
	RenderingServer.frame_pre_draw.disconnect(_check_eye)
	_apply_halo(1.0)


func _check_eye() -> void:
	if not is_instance_valid(_halo_eye) or get_viewport().get_camera_3d() != _halo_eye:
		_reset_halo()


func _exit_tree() -> void:
	_reset_halo()


func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED and is_active():
		_clock.resume(Engine.time_scale)


func _process(delta: float) -> void:
	if _age < 0.0:
		return
	var step: float = _clock.step(delta, Engine.time_scale, _speed)
	if _speed <= 0.0:
		return
	# Hit holds freeze us explicitly. When the camera is in slow motion,
	# reopen the sight line on the same real clock as its damage feedback.
	# Ordinary and relay sheets see the same completed interval. Dividing
	# by the upcoming slow rate spent most of the ordinary life in one hit.
	_age += step
	if _age >= (1.5 if has_pulse() else 0.74):
		stop()
	elif _start_frame == Engine.get_frames_drawn() and _age < 0.14:
		# Physics may advance before the first draw. Preserve a single
		# subdued glint without extending the clock or replaying old cues.
		_draw_at(minf(_age, 0.018))
	else:
		_draw_at(_age)


func _draw_at(t: float) -> void:
	if _halo < 1.0:
		if t >= maxf(HOT_END, pulse_seconds):
			_reset_halo()
		else:
			_check_eye()
	var ink: ShaderMaterial = cloud if _flash >= 0.0 else _material
	ink.set_shader_parameter(&"burst", Vector4(t, _radius, _turn, _reach))
	var fade: float = maxf(0.0, 1.0 - t / pulse_seconds)
	if _flash >= 0.0:
		var weight: float = 0.0 if _retired else _flash
		ink.set_shader_parameter(&"pulse", Vector3(weight, _drop, _clock.density(t)))
		var batch: MultiMesh = _contact.multimesh
		var count: int = _patches
		if (
				weight > 0.0
				and t < 0.19
				and _room.glint(get_viewport().get_camera_3d(), batch, count, _turn)
		):
			count += 1
		if batch.visible_instance_count != count:
			batch.visible_instance_count = count
		if count > 0 and (_wall or t < 0.19):
			_contact.show()
			_salt.set_shader_parameter(&"pulse_contact", Vector2(t, weight))
		else:
			_contact.hide()
		fade *= sqrt(weight) * lerpf(1.27, 0.72, smoothstep(0.0, 0.055, t))
		_pulse.light_color = Color("ffe7b2").lerp(light_colour, smoothstep(0.0, 0.09, t))
	_base_energy = _energy * fade * fade
	_light()


func _light() -> void:
	var value: float = _base_energy * (_halo if _flash >= 0.0 else _flare)
	_pulse.visible = value > 0.0
	if _pulse.light_energy != value:
		_pulse.light_energy = value


## Static receivers and one moving fitting share a single draw. Probe
## the floor and the radial wall profile once per release.
func _find_receivers(at: Vector3) -> void:
	_drop = -1.0
	_wall = false
	var count: int = 0
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = at + Vector3.UP * 0.19
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			origin, at + Vector3.DOWN * 1.34, 1
	)
	var floor_hit: Dictionary = space.intersect_ray(query)
	if floor_hit.get("collider") is StaticBody3D:
		var floor_at: Vector3 = floor_hit["position"]
		var floor_normal: Vector3 = floor_hit["normal"]
		if floor_normal.y > 0.87:
			_drop = maxf(0.0, at.y - floor_at.y)
			_patch(count, floor_at, floor_normal, minf(2.4, _radius * 0.71), false)
			count += 1
	_room.measure(space, at, _radius)
	if _room.distance < minf(_radius * 0.64, 2.15):
		_wall = true
		_patch(count, _room.foot + Vector3.UP * 0.31, _room.normal, 1.34, true)
		count += 1
	_patches = count
	# Keep the existing warm light inside the near bank of a station pier.
	_pulse.omni_range = minf(_pulse.omni_range, _room.distance + 0.74)
	if take_scan.is_valid():
		var masks: Array[Node3D] = take_scan.call(at)
		if _flash > 0.0:
			_room.select(get_viewport().get_camera_3d(), masks)


func _patch(index: int, point: Vector3, normal: Vector3, width: float, wall: bool) -> void:
	var up: Vector3 = Vector3.UP if wall else Vector3.FORWARD
	var facing: Basis = Basis.looking_at(-normal, up).scaled(Vector3.ONE * width)
	# A stone lower moulding projects 14 cm in front of its collision
	# plane. Keep the warm response on the raised trim, above the cloth.
	var offset: Vector3 = point - global_position + normal * (0.146 if wall else 0.026)
	var rise: float = 0.0
	if wall and _flash > 0.0 and _room.supports_rise(point, width, reflection_rise):
		rise = reflection_rise / width
	_contact.multimesh.set_instance_transform(index, Transform3D(facing, offset))
	_contact.multimesh.set_instance_custom_data(index, Color(_turn, float(wall), 0.0, rise))
