extends Node3D

## Optional presentation only. Delivery order and deduplication belong to the SDK.
const Projectile := preload("projectile_model.gd")
var played_count := 0
var _session: GameSession

func bind(session: GameSession) -> void:
	if is_instance_valid(_session) and _session.event_received.is_connected(_show_event):
		_session.event_received.disconnect(_show_event)
	_session = session
	if is_instance_valid(_session): _session.event_received.connect(_show_event)

func _show_event(event: SimEvent) -> void:
	if not event is Projectile.Impact: return
	played_count += 1
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.2
	sphere.height = 0.4
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.7, 0.1)
	sphere.material = material
	flash.mesh = sphere
	add_child(flash)
	flash.global_position = event.position
	var fade := flash.create_tween()
	fade.tween_property(flash, "scale", Vector3.ZERO, 0.2)
	fade.tween_callback(flash.queue_free)

func _exit_tree() -> void:
	bind(null)
