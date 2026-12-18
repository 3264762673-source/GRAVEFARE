extends SceneTree
## C3M1 enemy integration (INT-02): every map "1" is a playable ScrollerC3 wrapper around the
## delivered paper-doll model. The wrapper keeps the C2 skeleton/animations/anchors, the original
## Scroller data and collision, moves through the generated navigation, dies to real Glock rays,
## and leaves a paper-doll corpse. Enemy totals still match the character map.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c3_variant.gd --label INT-02 --headless

const Util = preload("res://tests/doom/check_util.gd")

var hits: Array = []
var kills: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.hit_landed.connect(func(info: Object) -> void: hits.append(info))
	bus.enemy_killed.connect(func(_enemy: Node3D, info: Object) -> void: kills.append(info))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.call(&"start_level", load("res://game/levels/C3M1.tscn") as PackedScene)
	await u.frames(6)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)

	var map_counts := _map_enemy_counts(level)
	var enemies: Array = level.call(&"members", &"enemy")
	u.check(enemies.size() == map_counts["1"] + map_counts["2"] + map_counts["3"],
		"enemy total matches the character map")
	var scrollers: Array = []
	for enemy in enemies:
		if String((enemy as Node).scene_file_path).ends_with("ScrollerC3.tscn"):
			scrollers.append(enemy)
	u.check(scrollers.size() == map_counts["1"], "every map '1' is a playable ScrollerC3")
	u.check(scrollers.size() >= 4, "the full C3 Scroller roster is present")
	if scrollers.is_empty():
		u.finish("M2_C3_VARIANT_RESULT")
		return

	var scroller: Node3D = scrollers[0]
	var data: Resource = (scroller as Node).get("data")
	u.check(String(data.get("id")) == "scroller" and is_equal_approx(float(data.get("max_health")), 45.0),
		"the wrapper keeps the original Scroller data")
	u.check(String(scroller.get("ragdoll_scene").resource_path).ends_with("ScrollerC3Corpse.tscn"),
		"the death scene is ScrollerC3Corpse")

	var model := scroller.get_node_or_null("Model") as Node3D
	u.check(model != null and String(model.scene_file_path).ends_with("ENM-SCROLLER-C3.tscn"),
		"the wrapper instances the C3 paper-doll model")
	var animation: AnimationPlayer = null
	if model != null:
		animation = model.get_node_or_null("AnimationPlayer") as AnimationPlayer
	u.check(animation != null and animation.get_animation_list().size() == 10,
		"the C3 wrapper keeps all ten C2 animation clips")
	u.check(animation != null and animation.autoplay == &"idle" and animation.is_playing(),
		"idle autoplays on the C3 wrapper")
	if model != null:
		u.check(model.find_child("HeadAnchor", true, false) != null, "HeadAnchor survives the wrapper")
		u.check(model.find_child("WeakpointMarker", true, false) != null, "WeakpointMarker survives the wrapper")
		u.check(model.find_child("PhoneAnchor", true, false) != null, "PhoneAnchor survives the wrapper")
		var paper := _paper_material(model)
		u.check(paper != null and String(paper.resource_path).ends_with("enm_scroller_c3_paper.tres"),
			"the model uses the C3 paper material")

	u.check((scroller.get_node_or_null("HeadHitbox") as Area3D) != null
		and (scroller.get_node("HeadHitbox") as Area3D).is_in_group(&"weakpoint"),
		"the weakpoint hitbox is preserved")
	u.check((scroller.get_node_or_null("TorsoHitbox") as Area3D) != null, "the torso hitbox is preserved")
	u.check((scroller.get_node_or_null("NavigationAgent3D") as NavigationAgent3D) != null,
		"the navigation agent is preserved")
	u.check((scroller.get_node_or_null("HeadPlaceholder") as Node3D) != null
		and (scroller.get_node_or_null("SilhouetteFill") as OmniLight3D) != null,
		"head placeholder and silhouette fill are preserved")
	var glitch_head := scroller.get("_glitch_head") as Node3D
	u.check(glitch_head != null and glitch_head.is_inside_tree(), "the glitch head is attached")

	# Park everyone else, then prove the wrapper still navigates and collides on generated ground.
	for enemy in enemies:
		if enemy == scroller:
			continue
		(enemy as Node3D).global_position = Vector3(90, 0, 90)
		(enemy as Node).set(&"target", null)
		(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
	scroller.process_mode = Node.PROCESS_MODE_INHERIT
	scroller.global_position = Vector3(37.5, 0.05, 11.5)
	scroller.rotation.y = PI
	scroller.set(&"velocity", Vector3.ZERO)
	player.global_position = Vector3(37.5, 0.1, 16.5)
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	scroller.set(&"target", player)
	scroller.call(&"hear_noise", player.global_position, player)
	await u.frames(4)
	var agent := scroller.get_node("NavigationAgent3D") as NavigationAgent3D
	u.check(agent.get_current_navigation_path().size() > 0, "the wrapper receives a navigation path")
	var start_pos := scroller.global_position
	await u.frames(24)
	u.check(_flat(start_pos, scroller.global_position) > 0.25, "the wrapper moves through the level")
	u.check(absf(scroller.global_position.y) < 0.3 and scroller.is_on_floor(),
		"the wrapper keeps its collision on the floor")

	# Real Glock fight: body shots, no synthetic damage.
	scroller.global_position = Vector3(37.5, 0.05, 11.5)
	scroller.rotation.y = PI
	scroller.set(&"velocity", Vector3.ZERO)
	scroller.set(&"health", 45.0)
	scroller.set(&"target", player)
	await u.frames(3)
	var health_before := float(scroller.get(&"health"))
	var intent: Object = player.get(&"intent")
	var kills_before := kills.size()
	for shot in 10:
		if kills.size() > kills_before:
			break
		_aim_at(player, scroller.global_position + Vector3(0, 1.1, 0))
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	u.check(float(scroller.get(&"health")) < health_before, "real Glock rays damage the C3 Scroller")
	u.check(not bool(scroller.call(&"is_alive")), "real Glock rays kill the C3 Scroller")
	u.check(kills.size() == kills_before + 1, "the C3 kill is counted once")
	await u.frames(3)

	var corpse := _find_corpse(level)
	u.check(corpse != null, "the killed C3 Scroller leaves a corpse")
	if corpse != null:
		var corpse_model := corpse.get_node_or_null("Model") as Node3D
		u.check(corpse_model != null and String(corpse_model.scene_file_path).ends_with("ENM-SCROLLER-C3.tscn"),
			"the corpse keeps the C3 paper-doll model")
		var paper := _paper_material(corpse_model) if corpse_model != null else null
		u.check(paper != null and String(paper.resource_path).ends_with("enm_scroller_c3_paper.tres"),
			"the corpse keeps the C3 paper material")
	u.finish("M2_C3_VARIANT_RESULT")


func _paper_material(model: Node3D) -> StandardMaterial3D:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var material := mesh.get_surface_override_material(0) as StandardMaterial3D
		if material != null and String(material.resource_name) == "ENM-SCROLLER-C3-PAPER":
			return material
	return null


func _find_corpse(level: Node3D) -> RigidBody3D:
	for node in level.find_children("*", "RigidBody3D", true, false):
		if String((node as Node).scene_file_path).ends_with("ScrollerC3Corpse.tscn"):
			return node as RigidBody3D
	return null


func _map_enemy_counts(level: Node3D) -> Dictionary:
	var counts := {"1": 0, "2": 0, "3": 0}
	for row in level.get(&"map_rows") as PackedStringArray:
		for symbol in counts:
			counts[symbol] += row.count(String(symbol))
	return counts


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var flat := Vector2(to.x, to.z).length()
	var pitch := atan2(to.y, flat)
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
