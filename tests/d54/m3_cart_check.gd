extends SceneTree
## D54-M3 shared transport cart unit check (game/d54/common/TransportCart.tscn, interface used by
## M3 and M5). Builds a small test world (floor, an L-shaped Path3D), then checks: start / stop_at /
## arrived / waiting_at / resume, a stop thrown away before the cart comes (clear_stop) is driven
## through without stopping, progress_ratio grows with travel, heading follows the curve, damage to
## 0 disables + smokes + stops, auto repair after the area is clear, repaired resumes travel, bites
## (decoy contract), the end stop, snap_to / restore_state, and a CharacterBody3D standing on the
## deck rides along (M5 boarding).
##   engine-cli check run --project <game> --script <game>/tests/d54/m3_cart_check.gd --headless

const CART := "res://game/d54/common/TransportCart.tscn"
const RIDER_SRC := """
extends CharacterBody3D
func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 24.0 * delta
	else:
		velocity.y = 0.0
	velocity.x = 0.0
	velocity.z = 0.0
	move_and_slide()
"""

var passes: int = 0
var failures: Array[String] = []
var arrived_ids: Array[StringName] = []
var disabled_count: int = 0
var repaired_count: int = 0
var world: Node3D


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	check(ResourceLoader.exists(CART), "TransportCart.tscn exists")
	world = Node3D.new()
	root.add_child(world)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	floor_body.add_child(shape)
	world.add_child(floor_body)
	var path := Path3D.new()
	path.name = "Track"
	var curve := Curve3D.new()
	curve.add_point(Vector3(0, 0, 0))
	curve.add_point(Vector3(0, 0, -30), Vector3(0, 0, 4), Vector3(0, 0, -4))
	curve.add_point(Vector3(-20, 0, -40))
	path.curve = curve
	world.add_child(path)
	var cart := (load(CART) as PackedScene).instantiate() as Node3D
	cart.set(&"speed", 6.0)
	cart.set(&"acceleration", 6.0)
	cart.set(&"braking", 6.0)
	cart.set(&"repair_delay", 0.5)
	cart.set(&"repair_seconds", 0.5)
	world.add_child(cart)
	cart.call(&"set_path", path)
	cart.connect(&"arrived", func(id: StringName) -> void: arrived_ids.append(id))
	cart.connect(&"disabled", func() -> void: disabled_count += 1)
	cart.connect(&"repaired", func() -> void: repaired_count += 1)
	for m in [
		"start",
		"resume",
		"halt",
		"stop_at",
		"clear_stop",
		"progress_ratio",
		"aim_point",
		"take_damage",
		"take_bite",
		"accepts_bites",
		"repair",
		"snap_to",
		"restore_state",
		"waiting_at",
		"track_length",
		"nose_point",
	]:
		check(cart.has_method(m), "cart method %s()" % m)
	for s in ["arrived", "disabled", "repaired"]:
		check(cart.has_signal(s), "cart signal %s" % s)
	check(cart is AnimatableBody3D, "cart root is an AnimatableBody3D")
	check(cart.is_in_group(&"d54_cart"), "cart in group d54_cart")
	var length: float = cart.call(&"track_length")
	check(length > 45.0, "track length read from the Path3D (%.1f m)" % length)
	check(is_zero_approx(float(cart.call(&"progress_ratio"))), "progress 0 at the start")

	# Rider on the deck.
	var rider := CharacterBody3D.new()
	var script := GDScript.new()
	script.source_code = RIDER_SRC
	script.reload()
	rider.set_script(script)
	rider.collision_mask = 1
	var rshape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	rshape.shape = cap
	rshape.position = Vector3(0, 0.9, 0)
	rider.add_child(rshape)
	world.add_child(rider)
	rider.global_position = (cart as Node3D).global_transform * Vector3(0, 1.15, 1.8)
	await frames(20)
	check(rider.is_on_floor(), "rider stands on the cart deck")
	var rider_start := rider.global_position

	# Stop A at 12 m: the cart parks there and emits arrived(&"a").
	check(bool(cart.call(&"stop_at", 12.0, &"a")), "stop_at(12, a) accepted")
	cart.call(&"stop_at", 20.0, &"b")
	cart.call(&"start")
	await frames(240)
	check(arrived_ids.has(&"a"), "arrived(a) emitted")
	check(
			absf(float(cart.get("progress_m")) - 12.0) < 0.05,
			"parked exactly at 12 m (%.3f)" % float(cart.get("progress_m"))
	)
	check(cart.call(&"waiting_at") == &"a" and cart.get("state") == &"waiting", "waiting at a")
	check(not bool(cart.call(&"is_moving")), "speed 0 while waiting")
	var rider_moved := rider.global_position.distance_to(rider_start)
	check(
			rider_moved > 10.0 and rider.is_on_floor(),
			"rider carried along on the deck (%.1f m)" % rider_moved
	)
	await frames(60)
	check(absf(float(cart.get("progress_m")) - 12.0) < 0.05, "still waiting after 1 s")
	# Stop B is cleared before the cart reaches it (switch thrown early): no stop there.
	cart.call(&"clear_stop", &"b")
	check(not bool(cart.call(&"has_stop", &"b")), "clear_stop drops b")
	cart.call(&"resume")
	await frames(150)
	check(not arrived_ids.has(&"b"), "cleared stop b is driven through")
	check(
			float(cart.get("progress_m")) > 21.0,
			"past 20 m without stopping (%.1f)" % float(cart.get("progress_m"))
	)
	check(not bool(cart.call(&"stop_at", 5.0, &"behind")), "a stop behind the cart is rejected")
	var ratio: float = cart.call(&"progress_ratio")
	check(ratio > 0.4 and ratio < 1.0, "progress_ratio grows (%.2f)" % ratio)

	# Damage: bites until disabled.
	check(bool(cart.call(&"accepts_bites")), "accepts bites while healthy")
	cart.call(&"take_bite", 50.0, null)
	check(float(cart.call(&"health_ratio")) < 1.0, "bite lowers health")
	cart.call(&"take_damage", 10000.0, null)
	check(disabled_count == 1 and bool(cart.call(&"is_disabled")), "disabled at 0 health")
	var smoke := cart.get_node("Smoke") as CPUParticles3D
	check(smoke.emitting, "smoke on while disabled")
	var at_disable: float = cart.get("progress_m")
	# An enemy-group body nearby blocks the repair.
	var foe := Node3D.new()
	foe.add_to_group(&"enemy")
	world.add_child(foe)
	foe.global_position = (cart as Node3D).global_position + Vector3(3, 0, 0)
	await frames(90)
	check(
			cart.get("state") == &"disabled" and repaired_count == 0,
			"no repair while an enemy is near"
	)
	check(absf(float(cart.get("progress_m")) - at_disable) < 0.01, "disabled cart does not move")
	foe.queue_free()
	await frames(100)
	check(repaired_count == 1 and not smoke.emitting, "auto repair once the area is clear")
	check(is_equal_approx(float(cart.call(&"health_ratio")), 1.0), "full health after repair")
	await frames(30)
	check(float(cart.get("progress_m")) > at_disable + 0.2, "travel resumes after repair")

	# Heading follows the curve on the bend.
	await frames(160)
	var fwd := -(cart as Node3D).global_basis.z
	check(fwd.x < -0.3, "heading turns with the curve (fwd %s)" % str(fwd))
	for i in 600:
		if arrived_ids.has(&"end"):
			break
		await physics_frame
	check(arrived_ids.has(&"end") and bool(cart.call(&"at_end")), "arrived(end) at the path end")
	check(not bool(cart.call(&"accepts_bites")), "no bites at the end")

	# Checkpoint restore.
	cart.call(&"restore_state", 12.0, false)
	await frames(5)
	check(
			absf(float(cart.get("progress_m")) - 12.0) < 0.01 and not bool(cart.call(&"at_end")),
			"restore_state back to 12 m"
	)
	var expected := path.global_transform * curve.sample_baked(12.0, true)
	check(
			(cart as Node3D).global_position.distance_to(expected) < 0.05,
			"pose matches the path after the snap"
	)
	check(cart.get("state") == &"idle", "idle after restore (not running)")
	await frames(30)
	check(absf(float(cart.get("progress_m")) - 12.0) < 0.01, "stays put until resume")
	cart.call(&"resume")
	await frames(30)
	check(float(cart.get("progress_m")) > 12.1, "resume after restore")

	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(
				JSON.stringify(
						{
							"ok": failures.is_empty(),
							"data": { "passes": passes, "failures": failures },
						}
				)
		)
		file.close()
	print("D54_M3_CART_RESULT checks=%d failures=%d" % [passes + failures.size(), failures.size()])
	quit(0 if failures.is_empty() else 1)
