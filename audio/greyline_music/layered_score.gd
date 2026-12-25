extends AudioStreamPlayer

@onready var _band: Array[AudioStreamPlayer] = [$Kit, $Bass, $Riff]
var mobile_band: AudioStream
const HOLD := 1.5
const RANGE_METERS := 18.0
var _blend := 0.0
var _hold := 0.0
var _scan := 0.0


func _ready() -> void:
	CombatEvents.player_damaged.connect(_damaged)
	set_physics_process(false)


func _damaged(amount: float, _direction: Vector3, _source: StringName) -> void:
	if amount > 0.0 and is_physics_processing() and not get_tree().paused:
		_hold = HOLD


func _threat(camera: Camera3D, enemy: Node3D) -> bool:
	if not camera or not enemy.can_process() or enemy.is_queued_for_deletion():
		return false
	if camera.global_position.distance_squared_to(enemy.global_position) > RANGE_METERS * RANGE_METERS:
		return false
	if enemy.get(&"state") not in [&"chase", &"windup", &"attack", &"lunge", &"recover"]:
		return false
	var point: Vector3 = enemy.call(&"aim_point") if enemy.has_method(&"aim_point") else enemy.global_position + Vector3.UP
	var ray := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1)
	ray.hit_from_inside = true
	return camera.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	var dt := minf(delta / maxf(Engine.time_scale, 0.001), 0.1)
	_scan -= dt
	if _scan <= 0.0:
		_scan = 0.1
		var camera := get_viewport().get_camera_3d()
		for enemy in get_tree().get_nodes_in_group(&"enemy"):
			if enemy is Node3D and _threat(camera, enemy):
				_hold = HOLD
				break
	var fade_dt := dt if _hold > dt else dt - _hold
	_hold = maxf(0.0, _hold - dt)
	var target := 1.0 if _hold > 0.0 else 0.0
	if _blend == target:
		return
	_blend = move_toward(_blend, target, fade_dt / (0.8 if target > _blend else 1.8))
	for part in _band:
		if not part.playing:
			continue
		part.volume_db = maxf(-80.0, volume_db + linear_to_db(smoothstep(0.0, 1.0, _blend)))


func stop_layers() -> void:
	set_physics_process(false)
	_blend = 0.0
	_scan = 0.0
	_hold = 0.0
	for part in _band:
		part.stop()
		part.volume_db = -80.0
	stop()


func start_layers() -> void:
	# The three combat stems always share a gain. Android decodes their sum.
	var compact := mobile_band != null and mobile_band.resource_path == stream.resource_path.get_basename() + "_band.ogg"
	if compact:
		$Kit.stream = mobile_band
	play()
	for part in _band:
		if not compact or part == $Kit:
			part.play()
	set_physics_process(true)
