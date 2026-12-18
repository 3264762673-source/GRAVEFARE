class_name D54FinisherOutline
extends Node
## D54-VFX finisher-ready highlight. Subscribes to CombatEvents.enemy_cue: on &"finisher_ready"
## it puts a pulsing violet inverted-hull outline (effects/d54/materials/finisher_outline.tres) on
## that enemy's meshes as material_overlay, and removes it as soon as the enemy is no longer
## executable (window closed, executed, dead or freed). Ordinary hits never get a full-body
## highlight in D54 chapters (game/feedback/placeholder_hit_fx.gd), so the outline means only
## "F executes this one". Presentation only: Enemy decides is_executable().
## Lives under effects/v2_defence/DefenceFX.tscn (V2 missions only).

const OUTLINE: Material = preload("res://effects/d54/materials/finisher_outline.tres")

## Seconds between executable re-checks of outlined enemies.
@export_range(0.02, 0.5, 0.01) var poll_seconds: float = 0.05

## instance id -> enemy (Node3D) currently outlined.
var _outlined: Dictionary = {}
var _poll_left: float = 0.0
## Total outlines applied (checks).
var applied: int = 0


func _ready() -> void:
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		bus.connect(&"enemy_cue", _on_enemy_cue)
		bus.connect(&"level_started", _on_level_started)
	set_process(false)


func _exit_tree() -> void:
	for id: int in _outlined.keys():
		_clear(_outlined[id])
	_outlined.clear()


## True while `enemy` wears the finisher outline (checks).
func is_outlined(enemy: Node) -> bool:
	return enemy != null and _outlined.has(enemy.get_instance_id())


## The overlay material used for the outline (checks compare against hit flashes).
static func outline_material() -> Material:
	return OUTLINE


func _on_enemy_cue(enemy: Node3D, cue: StringName) -> void:
	if cue != &"finisher_ready" or enemy == null or not is_instance_valid(enemy):
		return
	_apply(enemy)


func _on_level_started(_level_id: StringName, _chapter: int) -> void:
	for id: int in _outlined.keys():
		_clear(_outlined[id])
	_outlined.clear()
	set_process(false)


func _apply(enemy: Node3D) -> void:
	var model: Node = enemy.get_node_or_null(^"Model")
	if model == null:
		model = enemy
	for mi: Node in model.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi as MeshInstance3D
		if m.is_in_group(&"no_hit_flash") or not m.visible:
			continue
		# Never stack over another overlay (a classic hit flash); the poll re-applies it after.
		if m.material_overlay == null:
			m.material_overlay = OUTLINE
	if not _outlined.has(enemy.get_instance_id()):
		applied += 1
	_outlined[enemy.get_instance_id()] = enemy
	set_process(true)


func _clear(enemy: Variant) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	var node: Node = enemy as Node
	for mi: Node in node.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi as MeshInstance3D
		if m.material_overlay == OUTLINE:
			m.material_overlay = null


func _process(delta: float) -> void:
	_poll_left -= delta
	if _poll_left > 0.0:
		return
	_poll_left = poll_seconds
	for id: int in _outlined.keys():
		var raw: Variant = _outlined[id]
		if raw == null or not is_instance_valid(raw):
			_outlined.erase(id)
			continue
		var enemy: Node3D = raw as Node3D
		var keep: bool = enemy.is_inside_tree() and enemy.has_method(&"is_executable") \
				and bool(enemy.call(&"is_executable"))
		if &"state" in enemy and enemy.get(&"state") == &"executed":
			keep = false
		if keep:
			_apply(enemy)
		else:
			_clear(enemy)
			_outlined.erase(id)
	if _outlined.is_empty():
		set_process(false)
