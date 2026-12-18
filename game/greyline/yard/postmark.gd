extends MeshInstance3D
## Mirror the existing lever without owning the interaction or its prompt.
@onready var _lever: D54LeverSwitch = get_parent() as D54LeverSwitch
@onready var _glass: ShaderMaterial = material_override as ShaderMaterial
var _setting: int = -1


func _process(_delta: float) -> void:
	var state: int = 2 if _lever.used else (1 if _lever.enabled else 0)
	if state == _setting:
		return
	_setting = state
	_glass.set_shader_parameter(&"trouble", 0.66 if state == 0 else 0.0)
	_glass.set_shader_parameter(&"ready", 1.0 if state == 2 else 0.0)
	if state == 2:
		set_process(false)
