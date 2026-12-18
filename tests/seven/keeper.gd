extends "res://tests/induction/field_phone.gd"
## Use a real touch shot on each mission's own actors. Only the two lethal
## follow-ups use the CombatRules fixture. The test ticket isolates the Host.

const Route = preload("res://game/greyline/wayfinding/route_tag.gd")
const TITLES: Array[String] = ["bell", "kiln", "post", "lift", "tower", "dawn"]
const SEALS = preload("res://assets/client/greyline/controls/keeper_seals.png")
# Bell, gear, letter, hoist, and the crown shared by both final encounters.
const SEAL_ROWS: Array[int] = [21, 117, 213, 309, 405, 405]
const SEGMENTS: Array[StringName] = [
	&"hold",
	&"second_guard_low",
	&"s2",
	&"lift",
	&"lever",
	&"horde",
]

var _bar: Control
var _meter: Control
var _names: Dictionary
var _seen: Array[String] = []


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	var catalog: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://localization/messages.json")
	)
	_names = catalog.messages
	for station in range(1, 6):
		if not await _arrive(station):
			break
		await _encounter(station - 1)
		if station == 5:
			await _encounter(5)
	u.data["titles"] = _seen
	u.check(_seen.size() == 6, "six distinct encounters")
	game.open_main_menu()
	await u.frames(4)
	u.check(is_instance_valid(_bar) and not _bar.is_visible_in_tree(), "no keeper in menu")
	u.finish("KEEPER_RESULT")


func _arrive(station: int) -> bool:
	if station > 1:
		game.start_induction(station)
		for frame in 360:
			await process_frame
			if game.field_chapter() != station:
				continue
			level = game.level
			film = level.get_node("Orders")
			if not film.preparing and film.elapsed > 0.22:
				film.skip()
				break
		await u.frames(6)
	var reached: bool = game.field_chapter() == station and not paused and pad.visible
	u.check(reached, "active chapter %d" % station)
	if not reached:
		return false
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	mission.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(3)
	_bar = game.v2_hud.get_node("KeeperBar")
	_meter = _bar.get_node("Meter")
	u.check(not _bar.visible and _meter.ratio < 0.0, "fresh station %d" % station)
	return true


func _encounter(index: int) -> void:
	var key: String = "keeper." + TITLES[index]
	game.settings.set_value(&"flash_strength", 0.0 if index == 1 else 1.0)
	game.settings.set_value(&"impact_detail", index != 2)
	# The Registry faces a north wall. The last two marks share an overlook
	# with a railing directly ahead. Place each on the walkable side.
	var offset := Vector3(0.0, 0.0, -4.7)
	match index:
		3:
			offset = Vector3(3.6, 0.0, 3.0)
		4:
			offset = Vector3(4.4, 0.0, -1.8)
		5:
			offset = Vector3(-4.4, 0.0, -1.8)
	var mark: Vector3 = player.global_position + offset
	var guard: Node3D = mission._spawn_enemy(mark, &"elite", SEGMENTS[index], false)
	guard.set_physics_process(false)
	_face(guard.get_node("TorsoHitbox").global_position)
	await u.frames(3)
	var rounds: int = player.weapons.rounds()
	_press(&"fire")
	for frame in 30:
		await process_frame
		if guard.health < guard.data.max_health:
			break
	u.check(player.weapons.rounds() == rounds - 1, key + " one live shot")
	var ratio: float = guard.health / guard.data.max_health
	u.check(_bar.is_visible_in_tree() and _meter.is_visible_in_tree(), key + " revealed")
	u.check(ratio < 1.0 and is_equal_approx(_meter.ratio, ratio), key + " true health")
	if index in [1, 2]:
		u.check(_meter._pulse == 0.0 and _meter.tail == ratio, key + " reduced flash")
	else:
		u.check(_meter.tail > ratio and _meter._pulse > 0.0, key + " visible loss")
	var label: Label = _bar.get_node("Title")
	var names: Dictionary = _names[key].translations
	u.check(label.text == names.get(i18n.language(), names.en), key + " translated title")
	u.check(not _seen.has(label.text), key + " distinct name")
	_seen.append(label.text)
	if index == 0:
		game.v2_hud.show_streak(10)
	await u.frames(2)
	var zone: Rect2 = game.v2_hud._objective_zone.get_global_rect()
	var band: Rect2 = _bar.get_global_rect()
	u.check(band.position.y >= zone.end.y, key + " clears objective")
	await _station_seal(index, key, label, band)
	if index == 0:
		var streak: Label = game.v2_hud._streak_label
		u.check(streak.get_global_rect().position.y >= band.end.y, "streak clears keeper")
	if "eyes" in OS.get_cmdline_user_args():
		await u.screenshot(TITLES[index])
	if index == 0:
		await _scan_guard(guard)
	if index in [0, 4]:
		_kill(guard)
		u.check(_bar.visible and _meter.ratio == 0.0, key + " empty on defeat")
		if index == 0:
			await create_timer(_bar.empty_seconds + 0.2, true, false, true).timeout
			u.check(not _bar.visible, "empty hold expires")
	elif index == 1:
		guard.queue_free()
		await u.frames(3)
		u.check(not _bar.visible, "despawn clears without kill")
	elif index == 2:
		await _guard_markers(guard)


func _station_seal(index: int, key: String, label: Label, band: Rect2) -> void:
	var frame: NinePatchRect = _bar.get_node("Seals")
	var row := Rect2(0, SEAL_ROWS[index], 768, 90)
	u.check(
			frame.is_visible_in_tree() and frame.texture == SEALS and frame.region_rect == row,
			key + " correct station artwork"
	)
	# Rebuilding a localized title must not advance to the next seal.
	_bar._refresh()
	u.check(frame.region_rect == row, key + " stable seal on refresh")
	var outer: Rect2 = frame.get_global_rect()
	var left: float = frame.patch_margin_left * frame.scale.x
	var right: float = frame.patch_margin_right * frame.scale.x
	var inside: Rect2 = outer.grow_individual(-left, 0, -right, 0)
	u.check(
			outer.is_equal_approx(band) and minf(left, right) >= band.size.y
			and inside.encloses(label.get_global_rect())
			and inside.encloses(_meter.get_global_rect()),
			key + " title and health between complete seals"
	)
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var scale: Vector2 = Vector2(image.get_size()) / pad.size
	for x: float in [outer.position.x + left * 0.5, outer.end.x - right * 0.5]:
		var center := Vector2i((Vector2(x, outer.get_center().y) * scale).round())
		var reach := Vector2i((outer.size.y * scale * 0.33).floor())
		var brass: int = 0
		var ruby: int = 0
		for y in range(center.y - reach.y, center.y + reach.y):
			for column in range(center.x - reach.x, center.x + reach.x):
				var ink: Color = image.get_pixel(column, y)
				brass += int(ink.r > 0.45 and ink.g > 0.3 and ink.r - ink.b > 0.08)
				ruby += int(ink.r > 0.34 and ink.r - ink.g > 0.16 and ink.g < ink.r * 0.66)
		u.check(brass >= 12 and ruby >= 3, key + " lit seal at " + str(center))


## Sweep the marker from the open world through both bands during a real
## Relay ping. A hidden chevron is valid at the header, never everywhere.
func _scan_guard(guard: Node3D) -> void:
	var scan: Control = game.get_node("HudLayer/ImpactReadout")
	var button: Vector2 = _point(&"throw")
	_face(player.global_position + Vector3.FORWARD * 4.2)
	_tap(3, button, true)
	await u.frames(8)
	_tap(3, button, false)
	for tick in 200:
		await physics_frame
		if scan._ping > 0.0:
			break
	u.check(scan._targets.has(guard) and scan._ping > 0.0, "relay located wounded keeper")
	game.v2_hud.show_streak(10)
	var streak: Label = game.v2_hud._streak_label
	var shown: int = 0
	var on_bar: int = 0
	var on_streak: int = 0
	var blocked: int = 0
	for pose in 15:
		_face(guard.aim_point() - Vector3.UP * float(pose) * 0.12)
		await process_frame
		if scan._ping <= 0.0 or not scan._targets.has(guard):
			break
		scan._reserve_markers()
		var tip: Vector3 = guard.aim_point() + Vector3.UP * 0.82
		var focus: Vector2 = player.camera.unproject_position(tip)
		var marker: Vector2 = scan._marker_position(focus)
		var band: Rect2 = _bar.get_global_rect()
		var callout: Rect2 = streak.get_global_rect()
		on_bar += int(_bar.is_visible_in_tree() and band.has_point(focus))
		on_streak += int(streak.is_visible_in_tree() and callout.has_point(focus))
		if marker.is_finite():
			shown += 1
			var ink := Rect2(marker - Vector2(26, 14), Vector2(52, 18))
			blocked += int(ink.intersects(band) or ink.intersects(callout))
	u.data["relay"] = [shown, on_bar, on_streak, blocked]
	u.check(shown > 0 and on_bar > 0 and on_streak > 0, "open, title and streak sightlines")
	u.check(blocked == 0, "relay clears keeper and streak")


## The east switch displays a distance ticket over the elite, with the
## mail cart's two progress tracks already above the encounter gauge.
func _guard_markers(guard: Node3D) -> void:
	var hud: Control = game.hud
	var task: Node = game.objective
	var previous: Node3D = task.target
	var original: Vector2i = root.size
	var start: Vector3 = guard.global_position
	task.set_process(false)
	task.target = guard
	var margin: Vector2 = Vector2.ONE * Route.REACH
	for shape: Vector2i in [Vector2i(844, 390), Vector2i(640, 360)]:
		root.size = shape
		await u.frames(5)
		for reach: float in [2.0, 4.0, 8.0, 12.0]:
			guard.global_position = player.global_position + Vector3.FORWARD * reach
			for rise: float in [-0.20, 0.0, 0.15, 0.35]:
				_face(guard.aim_point() + Vector3.UP * reach * rise)
				await u.frames(3)
				var view: Dictionary = hud.objective_screen_state()
				var at: Vector2 = Route.anchor(hud, view, view.point, &"threat")
				var gauge: Rect2 = _bar.get_global_rect()
				var visible: bool = view.on_screen and _bar.is_visible_in_tree() and at.is_finite()
				u.check(
						visible and not gauge.intersects(Rect2(at - margin, margin * 2.0)),
						"keeper ticket clear at %s %.1fm %.2f" % [shape, reach, rise]
				)
	guard.global_position = start
	root.size = original
	task.target = previous
	task.set_process(true)
