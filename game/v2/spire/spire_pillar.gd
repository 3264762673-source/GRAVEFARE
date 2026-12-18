extends Node3D
## M5 arena cover pillar (docs/design_v2.md §18.3): a hive-grown stone column that the witch's red
## nova breaks into a stump (group "witch_pillar"; XenoWitch calls shatter()). The column's
## collision goes away with it; the stump keeps a low collider.

signal shattered()

var broken: bool = false

@onready var _column: Node3D = $Column
@onready var _column_body: CollisionShape3D = $Column/Collision/Shape
@onready var _stump: Node3D = $Stump


func _ready() -> void:
	add_to_group(&"witch_pillar")
	reset_pillar()


func shatter() -> void:
	if broken:
		return
	broken = true
	_column.visible = false
	_column_body.set_deferred(&"disabled", true)
	_stump.visible = true
	CombatEvents.explosion.emit(global_position + Vector3(0, 1.5, 0), 2.0)
	shattered.emit()


func reset_pillar() -> void:
	broken = false
	_column.visible = true
	_column_body.set_deferred(&"disabled", false)
	_stump.visible = false
