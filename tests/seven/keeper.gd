extends "res://tests/induction/field_phone.gd"
## Use a real touch shot on each mission's own actors. Only the two lethal
## follow-ups use the CombatRules fixture. The test ticket isolates the Host.

const Route = preload("res://game/greyline/wayfinding/route_tag.gd")
const KEEPER_VISOR: String = "res://game/hud/visor/keeper.gd"
const KEEPER_TRACK: String = "res://game/hud/visor/track.gd"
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
var _keeper_actor_ids: Array[int] = []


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
	u.check(_keeper_actor_ids.size() == 6 and _seen.size() == 6, "six distinct encounters")
	game.open_main_menu()
	await u.frames(4)
	u.check(is_instance_valid(_bar) and not _bar.is_visible_in_tree(), "no keeper in menu")
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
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
	# Both tower guards use one rifle in the same chapter. A tap inside its
	# recovery window expires before the next shot, especially at high FPS.
	var weapon: Node = player.weapons
	for tick in 120:
		if weapon._cooldown <= 0.0 and not weapon.busy() and not weapon.reloading:
			break
		await physics_frame
	u.check(weapon._cooldown <= 0.0 and not weapon.busy() and not weapon.reloading,
			key + " weapon ready before tap")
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
	var actor_id: int = guard.get_instance_id()
	u.check(not _keeper_actor_ids.has(actor_id) and _bar._heavy == guard
			and guard.get_meta(&"segment", &"") == SEGMENTS[index]
			and _bar._at_tower == (index == 4), key + " new wounded keeper owns the band")
	_keeper_actor_ids.append(actor_id)
	var ratio: float = guard.health / guard.data.max_health
	u.check(_bar.is_visible_in_tree() and _meter.is_visible_in_tree(), key + " revealed")
	u.check(ratio < 1.0 and is_equal_approx(_meter.ratio, ratio), key + " true health")
	if index in [1, 2]:
		u.check(_meter._pulse == 0.0 and _meter.tail == ratio, key + " reduced flash")
	else:
		u.check(_meter.tail > ratio and _meter._pulse > 0.0, key + " visible loss")
	var label: Label = _bar.get_node("Title")
	_check_keeper_titles(key, label)
	# The lever and horde are distinct actors with the same station title.
	if index == 5:
		u.check(_seen.size() == 5 and _seen[4] == label.text, "shared East Tower title")
	else:
		u.check(not _seen.has(label.text), key + " distinct station name")
	_seen.append(label.text)
	if index == 0:
		game.v2_hud.show_streak(10)
	await u.frames(2)
	var zone: Rect2 = game.v2_hud._objective_zone.get_global_rect()
	var band: Rect2 = _bar.get_global_rect()
	u.check(band.position.y >= zone.end.y, key + " clears objective")
	_check_keeper_layout(key)
	u.check(_bar.ticket_seal(guard) == Rect2(31, SEAL_ROWS[index] + 11, 66, 66),
			key + " station mark follows the wounded guard")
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
		await create_timer(_bar.empty_seconds + 0.2, true, false, true).timeout
		u.check(not _bar.visible and _meter.ratio < 0.0, key + " empty hold expires")
	elif index == 1:
		guard.queue_free()
		# The guard leaves at frame end. The bar dismisses in its next _process.
		await process_frame
		await process_frame
		u.check(not _bar.visible, "despawn clears without kill")
	elif index == 2:
		await _guard_markers(guard)


func _check_keeper_titles(key: String, label: Label) -> void:
	var names: Dictionary = _names[key].translations
	var active: String = GameText.language()
	u.check(names.has(active) and label.text == names[active] and not label.text.is_empty(),
			key + " translated title " + active)
	if not OS.is_debug_build():
		return
	# Trigger the live language signal. Do not recreate the bar or re-hit the actor.
	var prior_preview: String = GameText.language()
	var owner_before: Node = _bar._heavy
	var health_before: float = _meter.ratio
	var font: Font = label.get_theme_font(&"font")
	var px: int = label.get_theme_font_size(&"font_size")
	for code: String in JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json")).game.supported_languages:
		i18n.set_language(code)
		var title: String = label.text.to_upper() if label.uppercase else label.text
		var extent: Vector2 = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
		u.check(GameText.language() == code and names.has(code) and label.text == names[code]
				and not title.is_empty() and extent.x <= label.size.x + 1.0,
				key + " live title fits " + code)
	i18n.set_language(prior_preview)
	u.check(GameText.language() == active and label.text == names.get(active, "")
			and _bar._heavy == owner_before and is_equal_approx(_meter.ratio, health_before),
			key + " preview restores language and keeps target health")


func _keeper_safe_rect() -> Rect2:
	var inset: Vector4 = pad.safe_insets()
	return Rect2(Vector2(inset.x, inset.y),
			pad.size - Vector2(inset.x + inset.z, inset.y + inset.w))


func _check_keeper_layout(tag: String) -> void:
	var band: Rect2 = _bar.get_global_rect()
	var label: Label = _bar.get_node("Title")
	var title: Rect2 = label.get_global_rect()
	var life: Rect2 = _meter.get_global_rect()
	u.check(_keeper_safe_rect().encloses(band) and label.is_visible_in_tree()
			and band.encloses(title) and band.encloses(life)
			and not title.intersects(life), tag + " safe title above health")
	var reserved: Array[Control] = [game.v2_hud._objective_zone, game.v2_hud._streak_label,
			film.transmission, pad.pause_button(), game.v2_hud._quest_tab]
	for action: StringName in pad.SLOTS:
		reserved.append(pad.button(action))
	for node: Control in reserved:
		if node != null and node.is_visible_in_tree():
			u.check(not band.intersects(node.get_global_rect()), tag + " clears " + str(node.name))


func _check_keeper_visor(key: String, label: Label, frame: NinePatchRect) -> void:
	# The visor has no decorative backing. Its contrasting edge must survive
	# both bright sky and dark machinery, even when pixel readback is unavailable.
	var face: Color = label.get_theme_color(&"font_color") * label.self_modulate
	var stroke: Color = label.get_theme_color(&"font_outline_color") * label.self_modulate
	var ratio: float = (face.srgb_to_linear().get_luminance() + 0.05) / (
			stroke.srgb_to_linear().get_luminance() + 0.05)
	u.check(not frame.visible and frame.texture == null and _meter.get_script() == load(KEEPER_TRACK),
			key + " frameless visor track")
	u.check(face.a >= 0.9 and stroke.a >= 0.8 and ratio >= 4.5
			and label.get_theme_constant(&"outline_size") >= 2,
			key + " readable visor title and dark keyline")
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var scale: Vector2 = Vector2(image.get_size()) / pad.size
	for part: Control in [label, _meter]:
		var bounds: Rect2 = part.get_global_rect()
		var sample := Rect2i(Vector2i((bounds.position * scale).floor()), Vector2i((bounds.size * scale).ceil()))
		sample = sample.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
		var pixels: int = 0
		for y in range(sample.position.y, sample.end.y):
			for x in range(sample.position.x, sample.end.x):
				var ink: Color = image.get_pixel(x, y)
				if part == label:
					pixels += int(ink.r > 0.65 and ink.g > 0.5 and ink.r - ink.b > 0.12)
				else:
					pixels += int(ink.r > 0.65 and ink.r - ink.g > 0.24)
		u.check(pixels >= 8, key + " visible visor ink " + str(part.name))


func _station_seal(index: int, key: String, label: Label, band: Rect2) -> void:
	var frame: NinePatchRect = _bar.get_node("Seals")
	var row := Rect2(0, SEAL_ROWS[index], 768, 90)
	if _bar.get_script() == load(KEEPER_VISOR):
		_bar._refresh()
		u.check(frame.region_rect == row, key + " stable station on visor refresh")
		await _check_keeper_visor(key, label, frame)
		return
	# The classic scene still paints the full pair of embossed station seals.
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
	# The visor streak is beside the lower-left vitals, outside a centred
	# pitch sweep. Project the frozen target into each actual HUD rectangle
	# before the original live sweep, then restore it within the same frame.
	var eye: Camera3D = player.camera
	for pose in range(-2, 15):
		if pose >= 0:
			_face(guard.aim_point() - Vector3.UP * float(pose) * 0.12)
			await process_frame
		if scan._ping <= 0.0 or not scan._targets.has(guard):
			break
		var band: Rect2 = _bar.get_global_rect()
		var callout: Rect2 = streak.get_global_rect()
		var origin: Vector3 = guard.global_position
		if pose < 0:
			var target: Rect2 = band if pose == -2 else callout
			var point: Vector3 = eye.project_position(target.get_center(), 4.7)
			guard.global_position += point - (guard.aim_point() + Vector3.UP * 0.82)
		scan._reserve_markers()
		var tip: Vector3 = guard.aim_point() + Vector3.UP * 0.82
		var focus: Vector2 = eye.unproject_position(tip)
		var marker: Vector2 = scan._marker_position(focus)
		if pose < 0:
			guard.global_position = origin
		on_bar += int(_bar.is_visible_in_tree() and band.has_point(focus))
		on_streak += int(streak.is_visible_in_tree() and callout.has_point(focus))
		if marker.is_finite():
			shown += 1
			var ink := Rect2(marker - Vector2(26, 14), Vector2(52, 18))
			blocked += int(not _keeper_safe_rect().encloses(ink)
					or ink.intersects(band) or ink.intersects(callout))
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
	var prior_insets: Vector4 = pad.safe_insets_override
	var start: Vector3 = guard.global_position
	task.set_process(false)
	task.target = guard
	var margin: Vector2 = Vector2.ONE * Route.REACH
	for shape: Vector2i in [Vector2i(844, 390), Vector2i(640, 360)]:
		pad.safe_insets_override = Vector4(68, 8, 42, 24) if shape.x == 844 else Vector4(42, 8, 68, 24)
		root.size = shape
		pad.refresh_layout()
		await u.frames(5)
		_check_keeper_layout("keeper at " + str(shape))
		for reach: float in [2.0, 4.0, 8.0, 12.0]:
			guard.global_position = player.global_position + Vector3.FORWARD * reach
			for rise: float in [-0.20, 0.0, 0.15, 0.35]:
				_face(guard.aim_point() + Vector3.UP * reach * rise)
				await u.frames(3)
				var view: Dictionary = hud.objective_screen_state()
				var at: Vector2 = Route.anchor(hud, view, view.point, &"threat")
				var gauge: Rect2 = _bar.get_global_rect()
				var ticket := Rect2(at - margin, margin * 2.0)
				var visible: bool = view.on_screen and _bar.is_visible_in_tree() and at.is_finite()
				u.check(
						visible and _keeper_safe_rect().grow(0.5).encloses(ticket)
						and not gauge.intersects(ticket),
						"keeper ticket clear at %s %.1fm %.2f" % [shape, reach, rise]
				)
	guard.global_position = start
	pad.safe_insets_override = prior_insets
	root.size = original
	pad.refresh_layout()
	task.target = previous
	task.set_process(true)
