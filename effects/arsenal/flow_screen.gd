extends ColorRect
## D-29 flow edge glow: a thin screen-edge frame in the archetype colour that brightens with the
## flow stacks and flashes when the chain reaches five. Pure presentation: listens to
## FlowSystem.flow_changed through the HUD-owned player reference; never writes gameplay state.

@export var max_alpha: float = 0.55
@export var pulse_seconds: float = 0.5

const ARCH_COLOR: Dictionary = {
	&"blood": Color("#ff3b4e"), &"marksman": Color("#45e6fa"),
	&"barrage": Color("#ffb43a"), &"demolition": Color("#ff7a2a"),
}

var flow: FlowSystem
var _stacks: int = 0
var _archetype: StringName = &""
var _pulse: float = 0.0
var _strength: float = 1.0
var _material: ShaderMaterial


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = material as ShaderMaterial
	visible = false


func bind(new_flow: FlowSystem) -> void:
	if flow == new_flow:
		return
	flow = new_flow
	flow.flow_changed.connect(_on_flow_changed)


func glow_alpha() -> float:
	return _material.get_shader_parameter(&"alpha") if _material != null else 0.0


func _on_flow_changed(archetype: StringName, stacks: int) -> void:
	if stacks > _stacks and stacks >= 3:
		_pulse = 1.0
	_archetype = archetype
	_stacks = stacks


func _process(delta: float) -> void:
	_pulse = maxf(0.0, _pulse - delta / maxf(pulse_seconds, 0.05))
	var target: float = 0.0
	if _stacks >= 3 and flow != null and flow.time_left > 0.0:
		target = clampf(float(_stacks - 2) / 3.0, 0.0, 1.0) * 0.45
	var alpha: float = clampf((target + _pulse * 0.55) * _strength * max_alpha / 0.55, 0.0, max_alpha)
	visible = alpha > 0.005
	if _material != null:
		_material.set_shader_parameter(&"alpha", alpha)
		_material.set_shader_parameter(&"tint", ARCH_COLOR.get(_archetype, Color.WHITE))
