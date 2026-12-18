extends "res://tests/induction/field_foundry_run.gd"
## Keep the established intent pilot and outcome marker, adding observation only.

var _ledger: RefCounted


func _pilot(dt: float) -> void:
	if _ledger == null:
		_ledger = preload("res://tests/induction/field_economy_log.gd").new(
				u,
				player,
				mission,
				root.get_node("CombatEvents")
		)
	super._pilot(dt)
