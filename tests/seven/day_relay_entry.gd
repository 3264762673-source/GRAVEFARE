extends "res://tests/seven/live_arrivals.gd"
## Track the two distant silhouettes on the covered title and their live relay cost.
## Run one real pilot with seed=7311 skip=1, and repeat with far=off as a control.

var _proof: Node
var _covered: Array[String] = []
var _restored: Array[String] = []
var _field: Array[Dictionary] = []


func _arrived(node: Node) -> void:
	if node.name == &"MonsterPrewarm" and node.get_parent().name == &"FieldBelfry":
		_proof = node
		if _arg("far", "on") == "off":
			_proof.prime_distant_scout = false
			_proof.prime_distant_elite = false
	super(node)


func _opening() -> void:
	super()
	if not (_timing and is_instance_valid(_proof) and _stage.active and _stage.preparing):
		return
	for actor: Node3D in _proof._spawned:
		var family: String = actor.scene_file_path.get_file().get_basename()
		if family not in ["FieldXeno", "FieldElite"] or actor.get_node("SilhouetteFill").visible:
			continue
		var shutter: ColorRect = _stage.get_node("HudLayer/Film/Shutter")
		var offset: Vector3 = _proof._camera.to_local(actor.global_position)
		_covered.append(family)
		u.check(paused and shutter.color.a >= 0.999, "title conceals " + family)
		u.check(
				not actor.can_process() and not actor.is_in_group(&"enemy"),
				"no live target " + family
		)
		u.check(
				_proof.drawn.size() == (8 if family == "FieldXeno" else 9),
				"reuse existing draw " + family
		)
		u.check(offset.is_equal_approx(Vector3(-7, -2, -18)), "distant sample " + family)
		u.check(not actor.get_node("TelegraphGlow/GlowLight").visible, "cue light hidden " + family)
		_check_restore(actor, family, actor.global_position)


func _check_restore(actor: Node3D, family: String, far_position: Vector3) -> void:
	await process_frame
	if (
			is_instance_valid(actor)
			and not actor.global_position.is_equal_approx(far_position)
			and actor.get_node("SilhouetteFill").visible
	):
		_restored.append(family)


func _frame() -> void:
	if _timing and _enforce_draw and _last_us > 0 and not _stage.active:
		if (18.5 < _game_t and _game_t < 21.1) or (36.3 < _game_t and _game_t < 37.1):
			var now: int = Time.get_ticks_usec()
			_field.append(
					{
						"s": snappedf(_game_t, 0.001),
						"gap": _interval(now, _last_us),
						"draw": _interval(now, _before_draw_us),
						"p": str(player.global_position),
						"events": _events.duplicate(),
						"joined": _joins.duplicate(),
					}
			)
	super()


func _attempt(i: int, aim_seed: int, tier: StringName) -> Dictionary:
	_covered.clear()
	_restored.clear()
	_field.clear()
	var row: Dictionary = await super(i, aim_seed, tier)
	var expected: Array[String] = []
	if _arg("far", "on") != "off":
		expected.assign(["FieldXeno", "FieldElite"])
	u.check(_covered == expected, "distant draws in order")
	u.check(_restored == expected, "position and light restored before retirement")
	u.check(
			not _field.is_empty() and _field.front().s < 18.98 and _field.back().s > 36.92,
			"both relay windows timed"
	)
	u.data["field"] = _field
	return row
