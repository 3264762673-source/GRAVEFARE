extends SceneTree
## IMP-08 chapter-1 lighting captures: opening and the static like-statue hall used for the
## target-A comparison. Run at 1280x720:
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_c1_light_look.gd --label IMP-08

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(25)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.set(&"invulnerable", true)
	u.data["opening"] = await u.screenshot("c1_opening")
	var statue := _decor(level, "k")
	if statue != null:
		_place_in_front(player, statue, 5.5, 1.7)
		await u.frames(6)
		u.data["statue_transform"] = str(statue.global_transform)
		u.data["camera_transform"] = str(player.get_node("Head/Camera").global_transform)
		u.data["statue"] = await u.screenshot("c1_statue")
	u.finish("M1_C1_LIGHT_LOOK_RESULT")


func _decor(level: Node3D, symbol: String) -> Node3D:
	var actors := level.get_node_or_null("Generated/Actors")
	if actors == null:
		return null
	for child in actors.get_children():
		if child is Node3D and str(child.get_meta(&"symbol", "")) == symbol:
			return child as Node3D
	return null


func _place_in_front(player: Node3D, target: Node3D, distance: float, look_height: float) -> void:
	var front := -target.global_basis.z
	if front.length_squared() < 0.01:
		front = Vector3.FORWARD
	player.global_position = target.global_position + front.normalized() * distance + Vector3(0, 0.1, 0)
	var eye: Vector3 = player.call(&"eye_position")
	var to := target.global_position + Vector3(0, look_height, 0) - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
