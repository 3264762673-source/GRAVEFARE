extends Node3D
## Seven's exterior reverses and over-the-shoulder inserts. All motion comes
## from the same seekable clock as the turn of the helmet and the dialogue.

enum Light {
	RAIN,
	HEAT,
	DAWN,
	BELL,
	PUMP,
}

const Passenger = preload("res://game/greyline/through/passenger_detail.gd")
const RailSet = preload("res://game/induction/last_train/last_train.gd")
# Horizon, yaw, start and end distance, target heights, camera heights, drift.
const WALK: Dictionary[StringName, Array] = {
	&"call": [Light.RAIN, 4.0, 4.28, 3.02, 1.30, 1.49, 1.10, 1.32, -0.26],
	&"promise": [Light.RAIN, 1.0, 2.41, 1.91, 1.62, 1.76, 1.52, 1.72, 0.26],
	&"asking": [Light.RAIN, 9.0, 2.83, 3.69, 1.51, 1.45, 1.48, 1.41, 0.33],
	&"window": [Light.RAIN, 14.0, 2.64, 1.85, 1.57, 1.76, 1.73, 1.90, -0.19],
	&"rear": [Light.RAIN, -20.0, 2.64, 3.20, 1.52, 1.43, 1.36, 1.57, 0.08],
	&"correction": [Light.DAWN, -24.0, 2.25, 1.67, 1.62, 1.76, 1.58, 1.77, 0.09],
	&"terminus": [Light.DAWN, 18.0, 1.85, 3.38, 1.72, 1.38, 1.77, 1.15, -0.22],
	&"dark": [Light.HEAT, -25.0, 4.04, 2.71, 1.32, 1.60, 0.92, 1.42, 0.41],
	&"heat": [Light.HEAT, 4.0, 2.54, 2.01, 1.59, 1.70, 1.53, 1.57, -0.19],
	&"asks": [Light.HEAT, 17.0, 4.36, 2.62, 1.27, 1.54, 1.16, 1.44, -0.26],
	&"down": [Light.HEAT, -8.0, 2.89, 2.18, 1.48, 1.67, 1.41, 1.63, 0.19],
	&"above": [Light.HEAT, 26.0, 2.65, 3.35, 1.61, 1.38, 1.45, 1.11, 0.17],
	&"welcome": [Light.HEAT, -12.0, 2.21, 2.64, 1.65, 1.51, 1.65, 1.46, 0.21],
	&"returning": [Light.DAWN, -21.0, 4.06, 2.60, 1.30, 1.59, 1.05, 1.45, -0.22],
	&"late": [Light.DAWN, 13.0, 2.48, 1.82, 1.57, 1.72, 1.50, 1.76, -0.14],
}
const HANDS_FREE: Array[StringName] = [
	&"late",
	&"here",
	&"ticket",
	&"home",
	&"returning",
	&"flood",
	&"rising",
	&"call",
	&"asking",
	&"correction",
	&"count",
	&"window",
	&"terminus",
	&"dark",
	&"welcome",
	&"stairs",
]
@export var distant_views: Array[Material]
@export_range(0.22, 0.34, 0.005) var cab_side: float = 0.28
@export_range(184.0, 220.0, 1.0) var cab_yaw: float = 206.0
@onready var _quay: Node3D = $Quay
@onready var _signal: Node3D = $"../Stage/Marine/Model/Armature/Skeleton3D/Answer"
@onready var _fingers: Node3D = $"../Stage/Marine/Model/Armature/Skeleton3D/HandAct"
@onready var _ride: SkeletonModifier3D = $"../Stage/Marine/Model/Armature/Skeleton3D/Ride"
@onready var _furnace: Node3D = $Quay/PressureWalk
@onready var _jets: MultiMeshInstance3D = $Quay/Infinity/Spill
@onready var _foam: ShaderMaterial = _jets.material_override
@onready var _exhaust: Node3D = $Quay/FurnaceAir
@onready var _express: MeshInstance3D = $Quay/Crossing
@onready var _enamel: ShaderMaterial = _express.material_override
@onready var _weather: Node3D = $Quay/Weather
@onready var _walk: Node3D = $Quay/MaintenanceWalk
@onready var _city: MeshInstance3D = $Quay/Infinity
@onready var _actor: Node3D = $"../Stage"
@onready var _camera: Camera3D = $"../Camera"
@onready var _key: OmniLight3D = $"../Stage/Key"
@onready var _rim: OmniLight3D = $"../Stage/Rim"
@onready var _key_home: Color = _key.light_color
@onready var _rim_home: Color = _rim.light_color
@onready var _key_gain: float = _key.light_energy
@onready var _rim_gain: float = _rim.light_energy
@onready var _right: Node3D = $"../Stage/Marine/Model/Armature/Skeleton3D/BolterAttach"
@onready var _left: Node3D = $"../Stage/Marine/Model/Armature/Skeleton3D/SwordAttach"


func reset() -> void:
	_quay.hide()
	_ride.pose(false, 0.0)
	_fingers.reset()
	_signal.reset()
	_actor.scale = Vector3.ONE
	_restore_light()
	_left.show()
	_right.show()


func _restore_light() -> void:
	_key.light_color = _key_home
	_rim.light_color = _rim_home
	_key.light_energy = _key_gain
	_rim.light_energy = _rim_gain


func frame(id: StringName, t: float, insert: bool, travel: float, coach: Node3D = null) -> void:
	var voiced: bool = not String(id).begins_with("order_")
	_left.visible = not voiced
	_right.visible = id not in HANDS_FREE and not Passenger.CUES.has(id)
	_actor.scale = Vector3.ONE
	_quay.visible = WALK.has(id)
	_restore_light()
	_ride.pose(id == &"home", t)
	_fingers.frame(id, t)
	_signal.frame(id, t)
	if id in [&"here", &"ticket", &"home"] and coach != null:
		coach.pass_fare(_fingers, id, t)
	if id == &"home":
		_board(coach, t)
	elif id in [&"lastcall", &"answerme", &"fortyeight", &"spring"]:
		_sunrise(id, t)
	elif _quay.visible:
		_exterior(id, t, travel)
	elif insert:
		_shoulder(id, t)


# The train clears the last overhead truss. Move from the cold carriage
# lamps to the colour of the window, using the existing two actor lights.
func _sunrise(id: StringName, t: float) -> void:
	var sun: float = 0.0
	match id:
		&"lastcall":
			sun = 0.18 * smoothstep(0.12, 0.81, t)
		&"answerme":
			sun = 0.18 + 0.12 * smoothstep(0.51, 0.98, t)
		&"fortyeight":
			sun = 0.30 + 0.45 * smoothstep(0.07, 0.96, t)
		&"spring":
			sun = 0.75 + 0.25 * smoothstep(0.06, 0.6, t)
	_key.light_color = Color("ccdfed").lerp(Color("ffe1b5"), sun)
	_key.light_energy = _key_gain * lerpf(0.82, 1.18, sun)
	_rim.light_color = _rim_home.lerp(Color("ffba72"), smoothstep(0.06, 0.81, sun))
	_rim.light_energy = _rim_gain * lerpf(0.71, 0.94, sun)


func _board(coach: Node3D, t: float) -> void:
	var lean: float = smoothstep(0.0, 0.32, t)
	var narrow: float = (
			1.0
			- smoothstep(1.20, 1.88, _camera.get_viewport().get_visible_rect().size.aspect())
	)
	_camera.rotate_object_local(Vector3.UP, -0.124 * narrow)
	_camera.fov += 4.0 * narrow
	_actor.global_position = coach.to_global(Vector3(0.33, 0.0, 0.35))
	_actor.scale = Vector3.ONE * 0.83
	_actor.rotation.y = deg_to_rad(168.0)
	_key.light_color = Color("ffdec2")
	_key.light_energy = 1.36 + 0.7 * lean
	_rim.light_color = Color("ffc377")
	_rim.light_energy = 3.7 + 2.6 * lean


func _exterior(id: StringName, t: float, travel: float) -> void:
	var path: Array = WALK[id]
	var mood: int = path[0]
	var across: bool = id in [&"asking", &"window", &"rear"]
	var lower: bool = id in [&"down", &"welcome"]
	var view: int = Light.BELL if across else mood
	_city.material_override = distant_views[Light.PUMP if lower else view]
	_jets.visible = lower
	if lower:
		var restored: bool = id == &"welcome"
		_foam.set_shader_parameter(&"seconds", 29.2 + 3.6 * t if restored else 3.8 * t)
		_foam.set_shader_parameter(&"current", 1.0 if restored else 0.8)
	_express.visible = id == &"rear"
	if _express.visible:
		var transit: float = 28.0 * t + 1.6 * t * t
		_express.position.x = -8.9 + transit
		_enamel.set_shader_parameter(&"clock", 10.9 + 3.3 * t)
		_enamel.set_shader_parameter(&"distance_run", transit / _express.scale.x)
	_furnace.visible = mood == Light.HEAT
	_exhaust.visible = _furnace.visible
	_walk.visible = not _furnace.visible
	_weather.visible = _walk.visible
	if _furnace.visible:
		_furnace.frame(id, t)
		_exhaust.frame(id, t)
	else:
		_walk.frame(id, t, mood == Light.DAWN)
		_weather.frame(id, t, mood == Light.DAWN)
	var k: float = 0.35 * t + 0.65 * smoothstep(0.0, 1.0, t)
	var yaw: float = deg_to_rad(path[1])
	_actor.rotation.y = yaw
	var stride: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, yaw) * travel
	_actor.global_position = _quay.global_position + stride
	var depth: float = lerpf(path[2], path[3], k)
	var height: float = lerpf(path[4], path[5], k)
	var lens_y: float = lerpf(path[6], path[7], k)
	var arc: float = path[8] * (k - 0.5)
	var aspect: float = _camera.get_viewport().get_visible_rect().size.aspect()
	var offset: float = 0.056 + 0.167 * smoothstep(1.07, 2.05, aspect)
	# Open the negative space on the glove side before the fingers unfurl.
	if id in [&"promise", &"late", &"window"]:
		var reach: float = smoothstep(0.02, 0.36, t) * (1.0 - smoothstep(0.78, 1.0, t))
		if id == &"window":
			# Already listening at the cut. Hold the axis through the nod
			# instead of swinging the lens back while the glove descends.
			reach = 0.68 + 0.32 * smoothstep(0.02, 0.48, t)
		offset = lerpf(0.105, -0.066, reach)
		depth += 0.15 + 0.26 * reach
		height -= 0.15 * reach
	var side: float = depth * offset
	var target: Vector3 = _actor.global_position + Vector3(side, height, 0.0)
	var eye: Vector3 = _actor.global_position + Vector3(side + arc, lens_y, -depth)
	_camera.look_at_from_position(eye, target)
	_camera.fov = lerpf(44.0, 42.0, k)
	# Keep the tower clear of the frame edge, including on a wide phone.
	var factor: float = maxf(1.015, aspect * 0.448)
	_city.scale = Vector3(factor, factor, 1.0)
	_city.position.x = -2.2 if mood != Light.HEAT else 1.0
	_city.position.y = 1.15 if mood == Light.DAWN else 1.34
	if across:
		_city.position.x = lerpf(-6.9, -3.3, smoothstep(1.55, 2.18, aspect))
		_city.position.y = 1.34
	if lower:
		_city.position.x = lerpf(-8.2, -5.65, smoothstep(1.55, 2.23, aspect))
		_city.position.y = 3.55
		_key.light_color = Color("e7ecff")
		_key.light_energy = 3.5
		_rim.light_color = Color("5fceff")
		_rim.light_energy = 5.0
	elif mood == Light.HEAT:
		_key.light_color = Color("b6e7ff")
		_rim.light_color = Color("ff7c3d")
		_rim.light_energy = 6.2
		if id == &"dark":
			var blackout: float = smoothstep(0.12, 0.24, t) - 0.47 * exp(-pow((t - 0.30) * 37.0, 2))
			_rim.light_energy = lerpf(5.0, 1.5, blackout)
			_key.light_energy = lerpf(3.5, 1.9, blackout)
	elif mood == Light.DAWN:
		_key.light_color = Color("ffe4c7")
		_key.light_energy = 3.85
		_rim.light_color = Color("ffbb72")
	else:
		_key.light_color = Color("ffcea0")
		_rim.light_color = Color("66bdff")


func _shoulder(id: StringName, t: float) -> void:
	# Place the eye line in the foreground, leaving the center clear for
	# the actual moving train, child, lever or pressure return.
	if id == &"here":
		# Dip with Seven's gaze as the satchel clears the last fare. The
		# reverse keeps the glove in view above the lower dialogue strip.
		var read: float = smoothstep(0.25, 0.51, t) * (1.0 - smoothstep(0.74, 1.0, t))
		_camera.rotate_object_local(Vector3.UP, -0.244)
		_camera.rotate_object_local(Vector3.RIGHT, 0.14 - 0.166 * read)
		_camera.fov += 5.0
	elif id in [&"order_4", &"order_11", &"route", &"arrival"]:
		_camera.rotate_object_local(Vector3.UP, -0.215)
	var lens: Basis = _camera.global_basis
	var to_view: Vector3 = -lens.z
	var forward: Vector3 = Vector3(to_view.x, 0.0, to_view.z).normalized()
	var yaw: float = atan2(-forward.x, -forward.z)
	var side: float = 0.755
	var aim: float = 0.357
	var arc: float = 42.0
	var span: float = 1.68
	var aspect: float = _camera.get_viewport().get_visible_rect().size.aspect()
	var close_cab: bool = id == &"flood" and t >= RailSet.CAB_CUT
	match id:
		&"flood", &"rising", &"count":
			arc = 102.0 if id == &"count" else 166.0
			side = 0.767
			span = 1.78
			if close_cab:
				# The driver speaks through the right window. Cross to the
				# empty pane on the cut and keep the raised hand in frame.
				var narrow: float = 1.0 - smoothstep(1.33, 1.96, aspect)
				side = cab_side + 0.05 * narrow
				arc = cab_yaw
				span += 0.14 * narrow
		&"ticket", &"here":
			arc = 142.0
			span = 1.64
			side = 0.768
			if id == &"here":
				arc = 130.0
				span = 1.97
				aim = 0.210
				side = 0.673
			elif id == &"ticket":
				var bow: float = smoothstep(0.26, 0.76, t)
				arc = 114.0 + 17.0 * bow
				span = 2.15 - 0.34 * bow
				aim = 0.205 + 0.07 * bow
				side = 0.706 + 0.04 * bow
		&"steel", &"cool", &"vent":
			arc = 116.0 if id == &"cool" else 88.0
			span = 1.74
		&"listen", &"stairs", &"order_11":
			arc = 19.0
			span = 1.92
		&"escape":
			arc = 37.0 + 42.0 * smoothstep(0.27, 0.95, t)
			span = 1.83
		&"order_4", &"arrival":
			arc = 29.0
			span = 1.77
	var depth: float = span / (2.0 * tan(deg_to_rad(_camera.fov) * 0.5))
	var x: float = minf(2.30, aspect) * (side - 0.5) * span
	if id == &"here":
		# The seat insert is composed at a fixed vertical FOV. Match it in
		# metres across tablet and phone widths as the thumb covers the die.
		x = 2.164 * (side - 0.5) * span
	var head: Vector3 = (
			_camera.global_position
			+ to_view * depth
			+ lens.x * x
			+ lens.y * span * (0.5 - aim)
	)
	# Inside the cab, compose a separate near plane in the tight space
	# between the shoulder camera and the actual passenger seat. A uniform
	# projection keeps the perspective and the animated silhouette intact.
	var ratio: float = 1.0
	match id:
		&"here":
			ratio = 0.285
		&"ticket", &"rising":
			ratio = 0.47
		&"flood":
			ratio = 0.41 if close_cab else 1.0
		&"order_4", &"order_11", &"route":
			ratio = 0.66
	_actor.scale = Vector3.ONE * ratio
	_actor.global_position = _camera.global_position.lerp(head - Vector3.UP * 1.99, ratio)
	_actor.rotation.y = yaw + deg_to_rad(arc)
