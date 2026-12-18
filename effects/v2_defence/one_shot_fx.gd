extends Node3D
## D40-FX one-shot presentation burst: emits every CPUParticles3D child, grows and fades the
## `Core*` billboard sprites, decays the `Light` and frees itself after `lifetime`. `play(variant)`
## picks a variant row (amount scale, tint, light scale, core scale) so one scene covers e.g. parry
## and block. Optional `follow` keeps the burst on a moving node (telegraph glint on a claw).

@export var lifetime: float = 0.7
@export var core_time: float = 0.14
@export var light_time: float = 0.12
## variant -> {"amount": float, "tint": Color, "light": float, "core": float}
@export var variants: Dictionary = {}

var variant: StringName = &""
var _age: float = 0.0
var _light_energy: float = 0.0
var _core_scales: Dictionary = {}
var _follow: Node3D
var _follow_offset: Vector3 = Vector3.ZERO

@onready var _light: OmniLight3D = get_node_or_null(^"Light") as OmniLight3D


func play(what: StringName = &"", follow: Node3D = null) -> void:
	variant = what
	var row: Dictionary = variants.get(what, {})
	var amount_k: float = float(row.get("amount", 1.0))
	var tint: Color = row.get("tint", Color.WHITE)
	var core_k: float = float(row.get("core", 1.0))
	for child in get_children():
		var p := child as CPUParticles3D
		if p != null:
			p.amount = maxi(1, int(round(float(p.amount) * amount_k)))
			p.color = p.color * tint
			p.restart()
			p.emitting = true
		var core := child as MeshInstance3D
		if core != null and String(core.name).begins_with("Core"):
			_core_scales[core] = core.scale * core_k
			core.scale = Vector3.ONE * 0.01
			var mat := core.get_surface_override_material(0) as StandardMaterial3D
			if mat != null:
				mat = mat.duplicate() as StandardMaterial3D
				mat.albedo_color = mat.albedo_color * tint
				core.set_surface_override_material(0, mat)
	if _light != null:
		_light.light_color = _light.light_color * tint
		_light_energy = _light.light_energy * float(row.get("light", 1.0))
		_light.light_energy = _light_energy
		_light.visible = _light_energy > 0.0
	if follow != null and follow.is_inside_tree() and is_inside_tree():
		_follow = follow
		_follow_offset = global_position - follow.global_position
	_age = 0.0
	set_process(true)


func _ready() -> void:
	set_process(false)


func _exit_tree() -> void:
	# Detach the per-burst tint while the meshes still own valid rendering
	# handles. A temporary removal for reparenting must preserve the tint.
	if not is_queued_for_deletion():
		return
	for core: MeshInstance3D in _core_scales:
		if is_instance_valid(core) and core.get_surface_override_material_count() > 0:
			core.set_surface_override_material(0, null)


func _process(delta: float) -> void:
	_age += delta
	if _follow != null:
		if is_instance_valid(_follow) and _follow.is_inside_tree() and _follow.is_visible_in_tree():
			global_position = _follow.global_position + _follow_offset
		else:
			_follow = null
	for core: MeshInstance3D in _core_scales:
		if not is_instance_valid(core):
			continue
		var k := clampf(_age / maxf(core_time, 0.01), 0.0, 1.0)
		var grow := 1.0 - pow(1.0 - minf(k * 2.0, 1.0), 3.0)
		core.scale = (_core_scales[core] as Vector3) * maxf(grow, 0.01)
		var mat := core.get_surface_override_material(0) as StandardMaterial3D
		if mat != null:
			mat.albedo_color.a = 1.0 - smoothstep(0.35, 1.0, k)
		core.visible = k < 1.0
	if _light != null and _light.visible:
		var lk := clampf(_age / maxf(light_time, 0.01), 0.0, 1.0)
		_light.light_energy = _light_energy * (1.0 - lk)
		_light.visible = lk < 1.0
	if _age >= lifetime:
		queue_free()
