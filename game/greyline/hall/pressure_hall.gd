extends Node3D
## Only observes the siblings owned by the mission. The old visual shell is
## parked for this scene's lifetime. Its colliders, tags and navmesh stay live.

@export var machine_path: NodePath = ^"../Machines"
@export var air_path: NodePath = ^"../Suspension"
@export var cladding: ShaderMaterial
## Depth of the ram shoe in the underside of the structural plate, in metres.
@export_range(0.0, 0.03, 0.001) var shoe_seat: float = 0.014
@export var mission_path: NodePath = ^"../Mission"
@export var core_path: NodePath = ^"../Generated/Navigation/Structure/Core"

var _door: Node3D
var _deck: Node3D
var _underside: float
var _high: Node3D
var _low: Node3D
var _turn: Control
var _order: Node
var _last_deck: float = -1.0
var _last_gate: float = -1.0
var _last_pair: Vector2 = -Vector2.ONE
var _retired: Array[MeshInstance3D] = []
var _clock: float = 0.0
var _fan: float = 0.0
var _source_materials: Dictionary[MeshInstance3D, Material] = {}
var _air: ShaderMaterial
var _heat: float = -1.0
var _cheap: bool = false
var _room: Dictionary[MeshInstance3D, AABB] = {}
var _last_eye: Vector3 = Vector3.INF
var _pending: Array[MeshInstance3D] = []
var _opening: bool = true

@onready var _mission: Node = get_node_or_null(mission_path)
@onready var _machines: Node3D = get_node_or_null(machine_path)
@onready var _cast: ShaderMaterial = $Kiln.material_override
@onready var _drives: MeshInstance3D = $Drives
@onready var _ram_alloy: ShaderMaterial = _drives.material_override


func _ready() -> void:
	if _mission == null or _machines == null:
		set_process(false)
		return
	# Resolve the actual per-instance material after child scenes are localized.
	var air_mesh := get_node_or_null(air_path) as MeshInstance3D
	if air_mesh != null:
		_air = air_mesh.material_override as ShaderMaterial
	_door = _machines.get_node("CoreDoor")
	_deck = _machines.get_node("MaintDeck")
	var plate: MeshInstance3D = _deck.get_node("Plate")
	_underside = (plate.transform * plate.get_aabb()).position.y
	_high = _machines.get_node("Valve_high")
	_low = _machines.get_node("Valve_low")
	_order = get_parent().get_node("Orders")
	_turn = _order.get_node("HudLayer/Turn")
	# The raised upper pipe carries the effect while leaving the original
	# Flow parent and route control under Mission's ownership.
	for piece: MeshInstance3D in get_parent().get_node(
			"Pipes/High"
	).find_children("*", "MeshInstance3D", true, false):
		if piece.visible:
			_retired.append(piece)
			piece.hide()
	var shell: Node = get_node(core_path)
	if cladding != null:
		for instance: MeshInstance3D in shell.get_parent().find_children(
				"*",
				"MeshInstance3D",
				true,
				false
		):
			if instance.get_parent() != shell and instance.mesh is BoxMesh:
				_skin(instance)
		_skin(get_parent().get_node("Unbaked/FloorSteam"))
		_skin(plate)
	for panel: Node in shell.get_children():
		if panel is MeshInstance3D and panel.visible and panel.name != &"ChamberFloor":
			_retired.append(panel)
			panel.hide()
	for panel: MeshInstance3D in _machines.get_node("CoreGlow").get_children():
		if panel.visible:
			_retired.append(panel)
			panel.hide()

	# The cut's existing depth ramp will prime the room behind the title.
	# The five heaviest single-material props enter on consecutive frames.
	for prop: Node in get_children():
		if not prop is MeshInstance3D or not prop.visible or prop == _drives:
			continue
		var mesh: MeshInstance3D = prop as MeshInstance3D
		var volume: AABB = mesh.transform * mesh.get_aabb()
		if prop == $Platform or prop == $Latch:
			volume.size.y += 5.5
		_room[mesh] = volume.grow(0.24)
	var director: EffectsDirector = EffectsDirector.find(self)
	if director != null:
		director.quality_changed.connect(_apply_quality)
		_apply_quality(director.quality_level, director.budget_scale)


func _process(delta: float) -> void:
	if _opening or not _pending.is_empty():
		_prime()
	if _pending.is_empty():
		_refresh_view()
	if not get_tree().paused or (_order.active and not _turn.visible):
		_clock = fmod(_clock + delta, 1800.0)
		_cast.set_shader_parameter(&"clock", _clock)
		if cladding != null and not _cheap:
			cladding.set_shader_parameter(&"clock", _clock)
		_fan = fmod(_fan + delta * lerpf(2.17, 0.25, _low.progress), TAU * 10.0)
		if $WestFan.visible:
			$WestFan.rotation.z = _fan
		if $EastFan.visible:
			$EastFan.rotation.z = _fan * -1.1
	var quench: float = 1.0
	if _mission.core_state == &"hot":
		quench = 0.0
	elif _mission.core_state == &"cooling":
		quench = smoothstep(0.0, _mission.core_cool_seconds, _mission._core_t)
	if _heat != quench:
		_heat = quench
		if _air != null:
			_air.set_shader_parameter(&"quench", quench)
		_cast.set_shader_parameter(&"quench", quench)
		_ram_alloy.set_shader_parameter(&"quench", quench)
		if cladding != null:
			cladding.set_shader_parameter(&"quench", quench)
	if $Latch.transform != _door.transform:
		$Latch.transform = _door.transform
	var gate: float = _door.progress()
	if gate != _last_gate:
		if (gate > 0.0) != (_last_gate > 0.0):
			_last_eye = Vector3.INF
		_last_gate = gate
		_cast.set_shader_parameter(&"gate", gate)
	var rise: float = _deck.progress()
	if _last_deck != rise or $Platform.transform != _deck.transform:
		_last_deck = rise
		$Platform.transform = _deck.transform
		# The deck turns about Z. Its two rams share one vertical line in
		# this cross section. Intersect that line with the tilted shoe seat.
		var normal: Vector3 = _deck.basis.y
		var reach: float = normal.dot(_deck.position - _drives.position) + _underside + shoe_seat
		var height: float = reach / normal.y
		_drives.scale.y = maxf(0.02, height)
		_drives.visible = height > 0.02
		_ram_alloy.set_shader_parameter(&"tilt", Vector2(normal.y, -normal.x))
		_cast.set_shader_parameter(&"rise", rise)
	var pair: Vector2
	pair.x = _high.progress
	pair.y = _low.progress
	if pair != _last_pair:
		_last_pair = pair
		_cast.set_shader_parameter(&"opened", pair)
		$UpperWheel.transform = _high.transform * _high.get_node("Wheel").transform
		$LowerWheel.transform = _low.transform * _low.get_node("Wheel").transform
		$UpperDial.rotation.z = lerpf(PI * 1.22, PI * -0.22, pair.x)
		$LowerDial.rotation.z = lerpf(PI * 1.22, PI * -0.22, pair.y)


func _exit_tree() -> void:
	for prop: MeshInstance3D in _room:
		if is_instance_valid(prop):
			prop.show()
	_room.clear()
	for panel: MeshInstance3D in _retired:
		if is_instance_valid(panel):
			panel.show()
	_retired.clear()
	for instance: MeshInstance3D in _source_materials:
		if is_instance_valid(instance):
			instance.material_override = _source_materials[instance]
	_source_materials.clear()


func _apply_quality(tier: StringName, _budget: float) -> void:
	_cheap = tier == &"low"
	_cast.set_shader_parameter(&"economy", _cheap)
	_ram_alloy.set_shader_parameter(&"economy", _cheap)
	if cladding != null:
		cladding.set_shader_parameter(&"economy", _cheap)
	_last_eye = Vector3.INF


func _prime() -> void:
	if _opening:
		_opening = false
		if _order.preparing:
			for prop: MeshInstance3D in [$Kiln, $Clerestory, $Branches, $Arcade, $Derricks]:
				if _room.has(prop):
					_pending.append(prop)
					prop.hide()
	if not _pending.is_empty():
		while not _pending.is_empty():
			_pending.pop_front().show()
			if _order.preparing:
				break
		_last_eye = Vector3.INF


## Project the entire box onto a door in the x-plane, including the
## back corners. A box straddling the threshold must always be drawn.
func _sees_opening(eye: Vector3, volume: AABB, plane: float, entry: float, end: float) -> bool:
	var a: Vector3 = volume.position
	var b: Vector3 = volume.end
	if (a.x - plane) * (eye.x - plane) >= 0.0 or (b.x - plane) * (eye.x - plane) >= 0.0:
		return true
	var t0: float = (plane - eye.x) / (a.x - eye.x)
	var t1: float = (plane - eye.x) / (b.x - eye.x)
	var foot: float = minf(lerpf(eye.y, a.y, t0), lerpf(eye.y, a.y, t1))
	if foot > 3.48:
		return false
	var left: float = minf(lerpf(eye.z, a.z, t0), lerpf(eye.z, a.z, t1))
	var right: float = maxf(lerpf(eye.z, b.z, t0), lerpf(eye.z, b.z, t1))
	return right > entry - 0.25 and left < end + 0.25


func _visible_through_wall(eye: Vector3, prop: MeshInstance3D, volume: AABB) -> bool:
	if prop == $Chamber and (_last_gate <= 0.0 or eye.z < 10.5):
		return false
	# Lintel and jamb thickness matters when looking almost along a wall.
	# The southwest door leads to the entry and the north door to the pump.
	if eye.x < -1.0 or (prop == $Tunnel and eye.x > 0.0):
		for plane: float in [-0.88, -0.12]:
			if (
					not _sees_opening(eye, volume, plane, 6.0, 10.0)
					and not _sees_opening(eye, volume, plane, 38.0, 41.0)
			):
				return false
	if (
			prop == $Pump
			or prop == $WestFan
			or prop == $EastFan
			or prop == $LowerWheel
			or prop == $LowerDial
	):
		if eye.y > 4.92 or (eye.x < 9.40 and eye.z > 14.7):
			return false
		if eye.x > 9.62 and not _sees_opening(eye, volume, 9.50, 5.0, 9.0):
			return false
	if eye.x > 0.0 and eye.x < 8.96 and eye.z < 13.98 and eye.y < 4.48:
		if volume.position.x > 9.60 and not _sees_opening(eye, volume, 9.2, 5.0, 9.0):
			return false
	return true


func _refresh_view() -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye: Vector3 = to_local(camera.global_position)
	if eye.distance_squared_to(_last_eye) < 0.0081:
		return
	_last_eye = eye
	for prop: MeshInstance3D in _room:
		# Only the upper maintenance lattice disappears in economy mode.
		# Do not cull any status marker, actuator or gauge by tier.
		var drawn: bool = not (_cheap and prop == $Arcade)
		if drawn:
			drawn = _visible_through_wall(eye, prop, _room[prop])
		if prop.visible != drawn:
			prop.visible = drawn


func _skin(instance: MeshInstance3D) -> void:
	_source_materials[instance] = instance.material_override
	instance.material_override = cladding


# The two faces are in one baked Tracks surface. Project just the luminous
# area of each live board, not that mesh's hall-sized bounds. Match the
# landing centres and yaw in tools/field/hall_routes.py (tracks).
func reserve_signs(eye: Camera3D, blocks: Array[Rect2]) -> void:
	if not $Tracks.visible or eye.global_position.z < 41.0:
		return
	for index in 2:
		if _last_pair[index] >= 0.999:
			continue
		var center := Vector3(23.21 if index == 0 else 16.49, 4.906, 40.41)
		var yaw := -0.39 if index == 0 else 0.409
		var face := Vector3.BACK.rotated(Vector3.UP, yaw)
		if face.dot(eye.global_position - center) < 1.3:
			continue
		var width := Vector3.RIGHT.rotated(Vector3.UP, yaw) * 1.09
		var height := Vector3.UP * 0.46
		center += face * 0.18
		var first := center - width - height
		if eye.is_position_behind(first):
			continue
		var bounds := Rect2(eye.unproject_position(first), Vector2.ZERO)
		for corner: Vector3 in [center + width - height,
				center + width + height, center - width + height]:
			if eye.is_position_behind(corner):
				bounds = Rect2()
				break
			bounds = bounds.expand(eye.unproject_position(corner))
		if bounds.has_area() and bounds.intersects(get_viewport().get_visible_rect()):
			blocks.append(bounds.grow(6.0))
