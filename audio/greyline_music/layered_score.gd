extends AudioStreamPlayer

@onready var _band: Array[AudioStreamPlayer] = [$Kit, $Bass, $Riff]
var _blend := 0.0
var _hold := 0.0
var _scan := 0.0


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	var dt := minf(delta / maxf(Engine.time_scale, 0.001), 0.1)
	_scan -= dt
	if _scan <= 0.0:
		_scan = 0.1
		var camera := get_viewport().get_camera_3d()
		for enemy in get_tree().get_nodes_in_group(&"enemy"):
			if not enemy is Node3D or not enemy.can_process() or enemy.is_queued_for_deletion():
				continue
			if camera and camera.global_position.distance_squared_to(enemy.global_position) > 1600.0:
				continue
			if enemy.get(&"state") in [&"alert", &"chase", &"windup", &"attack", &"lunge", &"recover"]:
				_hold = 3.5
				break
	_hold = maxf(0.0, _hold - dt)
	var target := 1.0 if _hold > 0.0 else 0.0
	if _blend == target:
		return
	_blend = move_toward(_blend, target, dt / (0.55 if target > _blend else 1.8))
	for part in _band:
		part.volume_db = maxf(-80.0, volume_db + linear_to_db(smoothstep(0.0, 1.0, _blend)))


func stop_layers() -> void:
	set_process(false)
	_blend = 0.0
	_scan = 0.0
	_hold = 0.0
	for part in _band:
		part.stop()
		part.volume_db = -80.0
	stop()


func start_layers() -> void:
	# All four loops share frame count and launch frame. Combat only changes gains.
	play()
	for part in _band:
		part.play()
	set_process(true)
