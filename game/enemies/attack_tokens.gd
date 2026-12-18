class_name AttackTokens
extends Node
## Attack permission pool (design.md 规则与状态: melee 2, ranged 2, heavy 1). An enemy must hold
## a token to start an attack. Enemies on screen may take a token from an off-screen holder.
## Paused during executions.

@export var capacity: Dictionary = {&"melee": 2, &"ranged": 2, &"heavy": 1}

var paused: bool = false
var _holders: Dictionary = {}


func _ready() -> void:
	add_to_group(&"attack_tokens")
	CombatEvents.execution_started.connect(func(_e: Node3D) -> void: paused = true)
	CombatEvents.execution_finished.connect(func(_e: Node3D) -> void: paused = false)


static func find(from: Node) -> AttackTokens:
	return from.get_tree().get_first_node_in_group(&"attack_tokens") as AttackTokens


func holders(kind: StringName) -> Array:
	var list: Array = _holders.get(kind, [])
	list = list.filter(func(h: Object) -> bool: return is_instance_valid(h) and bool(h.call(&"can_hold_token")))
	_holders[kind] = list
	return list


## Try to take a token. `on_screen` lets the caller steal from an off-screen holder.
func acquire(enemy: Node3D, kind: StringName, on_screen: bool) -> bool:
	if paused:
		return false
	var list := holders(kind)
	if list.has(enemy):
		return true
	if list.size() < int(capacity.get(kind, 1)):
		list.append(enemy)
		return true
	if on_screen:
		for holder in list:
			if not bool(holder.call(&"is_on_screen")):
				list.erase(holder)
				holder.call(&"token_revoked")
				list.append(enemy)
				return true
	return false


func release(enemy: Node3D, kind: StringName) -> void:
	var list: Array = _holders.get(kind, [])
	list.erase(enemy)


func count(kind: StringName) -> int:
	return holders(kind).size()


func reset() -> void:
	_holders.clear()
	paused = false
