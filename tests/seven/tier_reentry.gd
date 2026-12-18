extends "res://tests/induction/field_phone.gd"
## Destroy one group immediately, detach another, and leave a new one
## in the level. Only the last may consume the deferred quality change.

const TIER_FIXTURE: PackedScene = preload("res://tests/seven/tier_fixture.tscn")


func _run() -> void:
	await _enter_phone()
	var quality: Node = game.graphics
	for cycle: int in 24:
		var low: bool = cycle % 2 == 0
		quality.apply(&"low" if low else &"medium")
		var gone: Node3D = _new_group()
		gone.free()
		var detached: Node3D = _new_group()
		level.remove_child(detached)
		var present: Node3D = _new_group()
		var retiring: Node3D = _new_group()
		retiring.queue_free()
		await process_frame
		await process_frame
		u.check(not is_instance_valid(retiring), "queued group retired")
		u.check(not detached.get_node("Key").has_meta(&"shadow_default"), "skip detached key")
		u.check(detached.get_node("Dust").amount == 40, "skip detached CPU dust")
		u.check(is_equal_approx(detached.get_node("Vapour").amount_ratio, 0.8), "skip detached GPU")
		u.check(present.get_node("Key").shadow_enabled == not low, "live key by tier")
		u.check(present.get_node("Dust").amount == (12 if low else 24), "live dust by tier")
		u.check(
				is_equal_approx(present.get_node("Vapour").amount_ratio, 0.24 if low else 0.48),
				"live vapour by tier"
		)
		u.check(present.get_node("Cue").amount == 10, "action cue keeps original count")
		quality.apply(&"high")
		u.check(present.get_node("Key").shadow_enabled, "key restored")
		u.check(present.get_node("Dust").amount == 40, "dust restored")
		u.check(is_equal_approx(present.get_node("Vapour").amount_ratio, 0.8), "vapour restored")
		detached.free()
		present.free()
	game.open_main_menu()
	await u.frames(3)
	u.finish("TIER_REENTRY_RESULT")


func _new_group() -> Node3D:
	var group: Node3D = TIER_FIXTURE.instantiate()
	level.add_child(group)
	# The level takes ownership after the engine already emitted node_added.
	for item: Node in group.get_children():
		item.owner = level
	return group
