extends Node3D
## The witch's red nova warning (docs/design_v2.md §18.3): a flat red ring on the ground at the
## nova radius that fills inward over the windup, then flashes when it lands. Presentation only.

@export var warn_color: Color = Color(1.0, 0.12, 0.06, 0.55)
@export var burst_color: Color = Color(1.0, 0.45, 0.2, 0.9)

var _mat: StandardMaterial3D
var _tween: Tween

@onready var _disc: MeshInstance3D = $Disc
@onready var _edge: MeshInstance3D = $Edge


func _ready() -> void:
	_mat = (_disc.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
	_disc.material_override = _mat


func show_warning(radius: float, seconds: float) -> void:
	if _tween != null:
		_tween.kill()
	# Stay level on the floor under the hovering witch.
	global_rotation = Vector3.ZERO
	position.y = 0.06
	_edge.scale = Vector3(radius, 1.0, radius)
	_disc.scale = Vector3(0.1, 1.0, 0.1)
	_mat.albedo_color = warn_color
	_tween = create_tween()
	_tween.tween_property(_disc, ^"scale", Vector3(radius, 1.0, radius), maxf(seconds, 0.05))


func burst() -> void:
	if _tween != null:
		_tween.kill()
	_mat.albedo_color = burst_color
	_tween = create_tween()
	_tween.tween_property(_mat, ^"albedo_color:a", 0.0, 0.5)
