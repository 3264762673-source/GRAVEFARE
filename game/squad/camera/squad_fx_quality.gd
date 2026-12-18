extends Node
## Squad-mode graphics-tier hook (SQ-FX-INT). SquadRoot has no classic GameRoot, so the shared
## GraphicsQuality node there would never be asked to apply. This node lives beside the shoulder
## camera's feedback code and:
##   1. reads the saved tier from the shared GameSettings node and asks the existing, unmodified
##      GraphicsQuality node to apply it at start and on every change (graphics-quality.md §4: one
##      graphics node decides the tier and applies MSAA / render scale / light shadows);
##   2. joins the "effects_director" group, so when GraphicsQuality resolves the tier it pushes
##      set_quality() back here, and this node forwards it to every squad effect module under the
##      sibling Effects node (SQ-FX-A hit/death/telegraph, SQ-FX-B skills/world).
## Only decorative budgets move with the tier: the modules keep their ground rings, boss-phase bar
## and objective markers (graphics-quality.md §2).

signal quality_changed(level: StringName, budget_scale: float)

## Shared settings node (group "game_settings"); defaults to SquadRoot/GameSettings.
@export var settings_path: NodePath = ^"../../GameSettings"
## The tier decider; defaults to SquadRoot/GraphicsQuality. Left empty falls back to the local
## coarse rule below (kept identical to graphics_quality.gd's auto rule).
@export var graphics_path: NodePath = ^"../../GraphicsQuality"

var quality_level: StringName = &"high"
var budget_scale: float = 1.0

var _settings: Node = null
var _graphics: Node = null


func _ready() -> void:
	add_to_group(&"effects_director")
	_settings = get_node_or_null(settings_path)
	if _settings == null and is_inside_tree():
		_settings = get_tree().get_first_node_in_group(&"game_settings")
	_graphics = get_node_or_null(graphics_path)
	if _settings != null and not _settings.is_connected(&"changed", _on_setting_changed):
		_settings.connect(&"changed", _on_setting_changed)
	_apply_current()


## Apply the saved setting (resolving "auto" through GraphicsQuality when it is present).
func _apply_current() -> void:
	var setting: StringName = &"auto"
	if _settings != null:
		setting = StringName(String(_settings.get(&"quality")))
	if _graphics != null and _graphics.has_method(&"apply"):
		_graphics.call(&"apply", setting)
	else:
		set_quality(_resolve(setting))


func _on_setting_changed(key: StringName) -> void:
	if key == &"quality":
		_apply_current()


## Sets the tier (&"high" / &"medium" / &"low") and forwards it to every squad effect module.
## Also called by the shared GraphicsQuality node through the "effects_director" group.
func set_quality(level: StringName) -> void:
	var resolved: StringName = level
	match level:
		&"low":
			budget_scale = 0.5
		&"medium":
			budget_scale = 0.75
		_:
			resolved = &"high"
			budget_scale = 1.0
	quality_level = resolved
	_forward_to_modules(resolved)
	quality_changed.emit(quality_level, budget_scale)


## Coarse fallback when no GraphicsQuality node is in the scene (mirrors graphics_quality.gd).
func _resolve(setting: StringName) -> StringName:
	match setting:
		&"low":
			return &"low"
		&"medium":
			return &"medium"
		&"high":
			return &"high"
		_:
			return &"medium" if OS.has_feature("mobile") or OS.has_feature("web_android") \
					or OS.has_feature("web_ios") else &"high"


func _forward_to_modules(level: StringName) -> void:
	var effects: Node = get_parent()
	if effects == null:
		return
	for child: Node in effects.get_children():
		if child != self and child.has_method(&"set_quality"):
			child.call(&"set_quality", level)


## Tier plus the modules it reached, for checks and debug overlays.
func stats() -> Dictionary:
	var modules: Array[String] = []
	var effects: Node = get_parent()
	if effects != null:
		for child: Node in effects.get_children():
			if child != self and child.has_method(&"set_quality"):
				modules.append(String(child.name))
	return {"quality": quality_level, "budget_scale": budget_scale, "modules": modules}
