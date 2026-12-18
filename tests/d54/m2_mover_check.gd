extends SceneTree
## D54-M2: shared mover (game/d54/common/mover.gd) unit check. Builds an AnimatableBody3D deck with
## the mover script, tweens it open and closed, checks the poses, the `finished` signal, snaps,
## and that a CharacterBody3D standing on the deck rides up with it.
##   engine-cli check run --project <game> --script <game>/tests/d54/m2_mover_check.gd --label D54-M2-mover --headless

const MOVER := "res://game/d54/common/mover.gd"

var failures: Array[String] = []
var passes: int = 0
var finished_count: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var deck := AnimatableBody3D.new()
	deck.name = "Deck"
	deck.position = Vector3(2, 0, 0)
	deck.set_script(load(MOVER))
	deck.set(&"open_offset", Vector3(0, 3, 0))
	deck.set(&"open_rotation_degrees", Vector3(0, 90, 0))
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 0.4, 4)
	shape.shape = box
	deck.add_child(shape)
	world.add_child(deck)
	deck.connect(&"finished", func() -> void: finished_count += 1)
	await _frames(2)
	check(not bool(deck.call(&"is_open")), "starts closed")
	check(deck.position.is_equal_approx(Vector3(2, 0, 0)), "closed pose kept")
	var open_xf: Transform3D = deck.call(&"open_global_transform")
	check(open_xf.origin.is_equal_approx(Vector3(2, 3, 0)), "open_global_transform origin")

	var rider := CharacterBody3D.new()
	var rshape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	rshape.shape = cap
	rider.add_child(rshape)
	rider.position = Vector3(2, 1.2, 0)
	world.add_child(rider)
	var ride := func() -> void:
		rider.velocity.y -= 9.8 * (1.0 / 60.0)
		rider.move_and_slide()
	physics_frame.connect(ride)
	await _frames(30)
	var rider_y0: float = rider.global_position.y

	deck.call(&"move_to_open", 1.0)
	check(bool(deck.call(&"is_moving")), "moving after move_to_open")
	await _frames(30)
	var mid: float = deck.position.y
	check(mid > 0.5 and mid < 2.5, "half-way pose (y %.2f)" % mid)
	check(not bool(deck.call(&"is_open")), "not open while moving")
	await _frames(40)
	check(bool(deck.call(&"is_open")), "open after the tween")
	check(finished_count == 1, "finished emitted once (%d)" % finished_count)
	check(
			deck.position.is_equal_approx(Vector3(2, 3, 0)),
			"open position (%s)" % str(deck.position)
	)
	check(
			absf(deck.rotation_degrees.y - 90.0) < 0.1,
			"open rotation (%.1f)" % deck.rotation_degrees.y
	)
	await _frames(10)
	check(
			rider.global_position.y > rider_y0 + 2.5,
			"rider carried up (%.2f -> %.2f)" % [rider_y0, rider.global_position.y]
	)
	physics_frame.disconnect(ride)

	deck.call(&"move_to_open", 1.0)
	check(finished_count == 2, "move_to_open when already open emits finished at once")
	deck.call(&"snap_closed")
	check(
			deck.position.is_equal_approx(Vector3(2, 0, 0)) and not bool(deck.call(&"is_open")),
			"snap_closed"
	)
	deck.call(&"snap_open")
	check(bool(deck.call(&"is_open")) and finished_count == 2, "snap_open, no signal")
	await _frames(5)
	check(
			deck.position.is_equal_approx(Vector3(2, 3, 0)),
			"snapped pose holds after physics frames (%s)" % str(deck.position)
	)
	deck.call(&"move_to_closed", 0.5)
	await _frames(40)
	check(
			not bool(deck.call(&"is_open")) and deck.position.is_equal_approx(Vector3(2, 0, 0)),
			"move_to_closed"
	)
	check(finished_count == 3, "finished after move_to_closed")
	deck.call(&"move_to_open", 0.0)
	check(bool(deck.call(&"is_open")) and finished_count == 4, "zero-second move snaps and signals")

	# A plain Node3D works too (gate, bridge without collision).
	var gate := Node3D.new()
	gate.set_script(load(MOVER))
	gate.set(&"open_offset", Vector3(0, -4, 0))
	gate.set(&"start_open", true)
	world.add_child(gate)
	check(
			bool(gate.call(&"is_open")) and gate.position.is_equal_approx(Vector3(0, -4, 0)),
			"start_open on a Node3D"
	)

	print("D54_M2_MOVER_RESULT checks=%d failures=%d" % [passes + failures.size(), failures.size()])
	var out := OS.get_environment("CHECK_OUT")
	if out != "":
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(
				JSON.stringify({ "ok": failures.is_empty(), "data": { "failures": failures } })
		)
		f.close()
	quit(0 if failures.is_empty() else 1)
