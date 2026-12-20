extends "res://tests/induction/field_phone.gd"
## Fixed production camera positions for reviewing sign sightlines. This
## supplements the real chapter pilots; it does not test level traversal.


const Signs = preload("res://game/greyline/wayfinding/route_tag.gd")


func _run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	await _enter_phone()
	player.set_input_owner(&"script")
	mission.set_physics_process(false)
	var boards := level.get_node("Gallery/Return")
	var west := level.get_node("Gallery/Hall/West")
	u.check(not boards.visible and west.visible, "approach only before winch")
	await _stand(Vector3(15.0, 0, 25.5), Vector3(16.9, 1.25, 25.5))
	mission.lever.set_enabled(true)
	u.check(mission.lever.interact(player), "winch pulled")
	mission._begin(5)
	await u.frames(12)
	u.check(boards.visible and not west.visible, "single return direction")
	await u.screenshot("winch")
	await _stand(Vector3(13.7, 0, 25.5), Vector3(15.6, 1.58, 28.0))
	await u.screenshot("leave_winch")
	await _stand(Vector3(11.0, 0, 33.8), Vector3(11.0, 1.54, 41.8))
	await u.screenshot("gallery_return")
	mission._set_bridge(true)
	mission._set_phase(&"relay")
	u.check(boards.visible and not west.visible, "return signs stay up when bridge locks")
	mission._set_phase(&"hold")
	u.check(not boards.visible and not west.visible, "retire signs at relay")
	await game.start_induction(2)
	level = game.level
	mission = level.get_node("Mission")
	film = level.get_node("Orders")
	player = game.player
	player.set_input_owner(&"script")
	await u.frames(35)
	var lanes: Node = film.get_node("RouteLights")
	u.check(lanes.fork and not lanes.trails[0].is_empty() and not lanes.trails[1].is_empty(), "fork")
	var chart: Control = film.get_node("HudLayer/Minimap")
	var left: Vector2 = chart._project(lanes.stops[0].global_position)
	var right: Vector2 = chart._project(lanes.stops[1].global_position)
	u.check(left.x < chart._center.x and right.x > chart._center.x, "map and world agree at fork")
	u.check(chart.visible and not chart.get_global_rect().intersects(film.transmission.get_global_rect()), "clear radio")
	await u.screenshot("fork")
	game._set_gameplay_hud_visible(false)
	await u.frames(2)
	await u.screenshot("no_hud")
	game._set_gameplay_hud_visible(true)
	mission._shut_valve(&"high")
	await u.frames(19)
	u.check(level.get_node("PressureHall")._last_pair == Vector2(1, 0), "high complete, low still available")
	u.check(not lanes.fork and lanes.stops[1] == null and film.transmission.current_key() == "vent", "follow remaining valve")
	var banners: Array[Rect2] = []
	level.get_node("PressureHall").reserve_signs(player.camera, banners)
	var state: Dictionary = game.hud.objective_screen_state()
	var tag := Signs.anchor(game.hud, state, state.point, &"track")
	u.check(banners.size() == 1, "only the live board reserves space")
	u.check(tag.is_finite() and not banners.is_empty() and not banners[0].grow(37).has_point(tag), "readable sign and distance")
	await u.screenshot("one_done")
	await game.start_induction(2)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	player.set_input_owner(&"script")
	await u.frames(24)
	mission.set_physics_process(false)
	await _stand(Vector3(23.0, 2, 46.0), Vector3(29.0, 3.93, 46.0))
	await u.screenshot("ramp")
	await _stand(Vector3(9, 0, 39.55), Vector3(0, 1.65, 39.48))
	await u.screenshot("tunnel")
	game.open_main_menu()
	await u.frames(4)
	u.finish("STATION_WALK_RESULT")


func _stand(at: Vector3, toward: Vector3) -> void:
	player.global_position = at + Vector3.UP * 0.05
	player.velocity = Vector3.ZERO
	var delta := toward - at - Vector3.UP * 1.65
	player.rotation.y = atan2(-delta.x, -delta.z)
	player.pitch = atan2(delta.y, Vector2(delta.x, delta.z).length())
	player.reset_physics_interpolation()
	await u.frames(6)
