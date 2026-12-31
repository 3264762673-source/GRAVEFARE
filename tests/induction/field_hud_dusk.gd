extends "res://tests/induction/field_actions.gd"
## Real touch presses, including both edges of a one-frame tap. Run once per
## language. The normal camera, shot logic and HUD remain live throughout.

const Mark = preload("res://game/hud/visor/weapon_mark.gd")
const Dials = preload("res://game/greyline/dials/phone_dial.gd")

var _prompt: Label
var _language: String


func _run() -> void:
	u = Util.new(self)
	_language = GameText.language()
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/hud/" + _language)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	_prompt = game.hud.prompt_label
	var original_width: float = _prompt.size.x
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	film = level.get_node("Orders")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	events.execution_started.connect(func(_enemy: Node3D) -> void: _executions += 1)
	await u.frames(24)
	film.skip()
	await u.frames(8)
	u.check(pad.visible and not paused and pad.field_mode, "touch field ready")
	await _resize(Vector2i(844, 390))
	_check_inlays()
	await _check_controls()
	await _resize(Vector2i(640, 360))
	await _check_held_offer()
	await _check_lever()
	await _enter(false)
	await u.frames(6)
	u.check(not pad.field_mode and not game.hud.field_mode, "campaign settings restored")
	u.check(
			_prompt.label_settings == null
			and not _prompt.has_theme_stylebox_override(&"normal")
			and is_equal_approx(_prompt.size.x, original_width),
			"campaign prompt restored"
	)
	for action: StringName in pad.SLOTS:
		var b: Button = pad.button(action)
		u.check(
				not b._field_face
				and b._preview == null
				and b._field_status == &""
				and b._field_fill == 0.0
				and b._field_pulse == 0.0,
				"no leftover face " + action
		)
	u.finish("FIELD_HUD_DUSK_RESULT")


func _resize(screen: Vector2i) -> void:
	pad.safe_insets_override = Vector4(68, 0, 68, 24) if screen.x == 640 else Vector4.ZERO
	root.size = screen
	pad.refresh_layout()
	await u.frames(8)


func _check_inlays() -> void:
	var canvas := Rect2(Vector2.ZERO, Dials.EQUIPMENT.get_size())
	var regions: Array[Rect2] = []
	for id: StringName in pad.SWAP_NAMES:
		u.check(pad.SWAP_ICONS.has(id), "preview for " + id)
		if not pad.SWAP_ICONS.has(id):
			continue
		var name: String = "wpn_" + pad.SWAP_ICONS[id]
		var icon := Mark.new(name)
		u.check(not icon.indices.is_empty() and icon.indices.size() == 3 * (icon.outline.size() - 2),
				"complete silhouette " + id)
		u.check(icon.bounds.size.aspect() > 2 and Rect2(-27, -10, 54, 20).encloses(icon.bounds),
				"fits between arrows " + id)
		var atlas: AtlasTexture = Dials.offer(name)
		u.check(atlas.atlas == Dials.EQUIPMENT and atlas.filter_clip, "painted inlay " + id)
		u.check(canvas.encloses(atlas.region), "inlay inside atlas " + id)
		u.check(atlas.get_size().aspect() > 2.0 and atlas.get_size().aspect() < 4.0, "inlay aspect " + id)
		u.check(atlas == Dials.offer(name), "inlay reused " + id)
		if not regions.has(atlas.region):
			for other: Rect2 in regions:
				u.check(not other.intersects(atlas.region), "travel between crops " + id)
			regions.append(atlas.region)
	u.check(regions.size() == Dials.SLOTS.size() and regions.size() >= 13, "every inlay used")
	var unknown: AtlasTexture = Dials.offer("unknown")
	u.check(
			unknown.atlas == Dials.GLYPHS
			and unknown.region == Dials._source_rect(Dials.GLYPHS, Dials.GLASS[Dials.Glyph.SWAP - Dials.Glyph.TRIGGER]),
			"unknown id uses the painted exchange arrows"
	)


func _check_controls() -> void:
	var weapons: Node = player.weapons
	var gun: Resource = weapons.current
	var refill: Button = pad.button(&"reload")
	var scope: Button = pad.button(&"aim")
	var swap: Button = pad.button(&"swap")
	u.check(refill._field_status == &"idle" and scope.visible and not player.can_use_scope(), "full rifle with iron sights")
	_preview_is(swap, &"rail")
	await u.screenshot("rifle")
	weapons.magazine[gun.id] = 2
	weapons.reserve[gun.caliber] = 0
	await u.frames(4)
	u.check(refill._field_status == &"idle", "no false refill offer without reserve")
	weapons.reserve[gun.caliber] = 48
	await u.frames(4)
	u.check(refill._field_status == &"low", "offer when low with reserve")
	await u.screenshot("low")
	_press(&"reload")
	u.check(
			refill._field_pulse > 0.0 and not refill._pressed_visual,
			"short tap still gives feedback"
	)
	await u.frames(16)
	var first: float = refill._field_fill
	u.check(first > 0.0 and refill._field_status == &"loading", "reload progress begins")
	await u.frames(20)
	var expected: float = 1.0 - weapons.reload_left / weapons._reload_total
	u.check(
			refill._field_fill > first and absf(refill._field_fill - expected) < 0.04,
			"button follows current reload, including low frame rates"
	)
	u.check(refill._field_pulse == 0.0, "tap pulse finishes")
	await u.screenshot("reload")
	_press(&"swap")
	await u.frames(24)
	u.check(
			refill._field_fill == 0.0 and refill._field_status != &"loading",
			"swap cancels progress"
	)
	u.check(scope.visible and scope._field_status == &"", "sniper ready")
	_preview_is(swap, &"chainsword")
	var at: Vector2 = scope.get_global_rect().get_center()
	_tap(2, at, true)
	await u.frames(16)
	u.check(
			scope._field_status == &"focused" and film.get_node("HudLayer/FieldOptic").visible,
			"scope readout matches optic"
	)
	await u.screenshot("focus")
	_tap(2, at, false, true)
	await u.frames(5)
	u.check(scope._field_status == &"" and not intent.aim, "cancellation clears focus")
	_press(&"swap")
	await u.frames(24)
	u.check(not scope.visible and refill._field_status == &"idle", "blade cannot reload or scope")
	_preview_is(swap, &"bolter")
	await u.screenshot("blade")
	u.check(pad.button(&"fire")._field_icon_name == &"wpn_axe", "single-swing blade keeps melee icon")
	pad._show_execution(true)
	u.check(pad.button(&"melee")._field_icon_name == &"hand", "execution uses hand icon")
	pad._show_execution(false)
	_press(&"swap")
	await u.frames(24)
	u.check(weapons.current == gun, "back to rifle")
	weapons.magazine[gun.id] = 1
	_press(&"fire")
	await u.frames(30)
	u.check(
			weapons.reloading and refill._field_status == &"loading" and refill._field_fill > 0.0,
			"last round starts automatic refill readout"
	)
	await u.frames(180)
	u.check(
			weapons.rounds() == gun.magazine_size
			and refill._field_status == &"idle"
			and refill._field_fill == 0.0,
			"automatic refill finishes cleanly"
	)


func _preview_is(swap: Button, id: StringName) -> void:
	var image: Mark = swap._preview
	u.check(pad._preview == id and player.weapons.cycle_target().id == id, "cycle preview " + id)
	u.check(image != null and image.kind == StringName("wpn_" + pad.SWAP_ICONS[id]) and image.bounds.size.aspect() > 2.0, "wide silhouette " + id)


func _check_held_offer() -> void:
	var fire: Button = pad.button(&"fire")
	var at: Vector2 = fire.get_global_rect().get_center()
	_tap(1, at, true)
	await u.frames(3)
	var before: int = _shots
	var foe: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 1.9,
			&"xeno",
			&"gallery",
			false
	)
	_face(foe.aim_point())
	foe.stagger_for(6.0)
	await u.frames(3)
	u.check(_shots == before and _executions == 0, "held fire does not confirm execution")
	u.check(pad.button(&"melee")._field_status == &"execute" and fire._field_status == &"", "held finish face")
	u.check(
			_prompt.text == GameText.text("field.execute", "Tap Melee to finish"),
			"held instruction in selected language"
	)
	_check_prompt("held")
	await u.screenshot("held")
	_tap(1, at, false)
	await u.frames(5)
	u.check(not pad.execution_needs_lift() and _executions == 0, "lift arms without executing")
	u.check(
			_prompt.text == GameText.text("field.execute", "Tap Melee to finish"),
			"fresh tap instruction"
	)
	_check_prompt("offer")
	await u.screenshot("offer")
	_press(&"melee")
	await u.frames(5)
	u.check(
			_executions == 1 and _shots == before and not _prompt.visible,
			"one finisher on new press"
	)
	await u.frames(90)
	u.check(
			fire._field_status == &"" and not player.locked and not _prompt.visible,
			"finisher cleared"
	)


func _check_lever() -> void:
	# Isolate the two prompts without starting another encounter or cinematic.
	mission.set_physics_process(false)
	var lever: Node3D = level.get_node("Belfry/BridgeLever")
	await _teleport(LEVER_STAND, lever.aim_point())
	for enabled: bool in [false, true]:
		lever.set_enabled(enabled)
		await u.frames(6)
		var tag: String = "lever" if enabled else "locked"
		u.check(
				_prompt.text == lever.interact_prompt()
				and pad.button(&"interact").visible == enabled,
				tag + " action matches prompt"
		)
		if lever.interact_prompt().is_empty():
			u.check(not _prompt.visible, "no action for a locked lever")
		else:
			_check_prompt(tag)
		await u.screenshot(tag)


func _check_prompt(tag: String) -> void:
	var rect: Rect2 = _prompt.get_global_rect()
	u.data[tag] = { "rect": str(rect), "message": _prompt.text }
	u.check(
			_prompt.visible
			and _prompt.get_line_count() == 1
			and _prompt.get_visible_line_count() == 1,
			tag + " readable on one line"
	)
	u.check(
			rect.position.y > game.hud.reload_ring.get_global_rect().end.y
			and rect.end.y < pad.size.y - 160.0,
			tag + " clear of reload ring and lesson"
	)
	u.check(pad.get_global_rect().encloses(rect), tag + " within viewport")
	for action: StringName in pad.SLOTS:
		var b: Button = pad.button(action)
		if b.visible:
			u.check(not b.get_global_rect().intersects(rect.grow(6.0)), tag + " clear of " + action)
