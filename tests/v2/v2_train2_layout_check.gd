extends SceneTree
## D40-TRAIN2 narrow-screen layout (docs/execution/D40-TRAIN2.md): at the run resolution (run it at
## 844x390 and 1280x720) every visible control of
##   - the training overlay in the new parry / dodge steps (big keycap, subtitle, step label, skip);
##   - the armour upgrade card when M2 starts at armor_tier 2 (first time: card shows);
##   - the V2 HUD vitals with the tier badge and the Mk.V zeal gauge (M1 at armor_tier 5, full);
## lies inside the viewport, and the upgrade card / big keycap do not overlap the objective line.
## Settings: an isolated file under user://d40_train2_fixture/ (the real file is never written).
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_train2_layout_check.gd \
##       --resolution 844x390 --label D40-TRAIN2-narrow
## Prints V2_TRAIN2_LAYOUT_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const SettingsScript := preload("res://game/hud/game_settings.gd")
const FIXTURE := "user://d40_train2_fixture"

var u: Util
var game: Node
var settings: Node
var player: CharacterBody3D
var tag: String = ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	settings = game.get_node("GameSettings")
	player = game.get("player")
	var view := root.get_visible_rect()
	tag = "%dx%d" % [int(view.size.x), int(view.size.y)]
	u.data["viewport"] = tag
	DirAccess.make_dir_recursive_absolute(FIXTURE)
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	cfg.set_value("progress", "training_done", true)
	cfg.save(FIXTURE.path_join("layout.cfg"))
	settings.set("path", FIXTURE.path_join("layout.cfg"))
	settings.call(&"load_settings")
	game.set("v2_intro_enabled", false)
	await _training_steps()
	await _upgrade_card()
	await _zeal_bar()
	settings.set("path", String(SettingsScript.PATH))
	settings.call(&"load_settings")
	u.finish("V2_TRAIN2_LAYOUT_RESULT")


func _training_steps() -> void:
	game.call(&"start_v2_training")
	await _frames(5)
	var level: Node = game.get("level")
	var mission: Node = level.get_node("Mission")
	var overlay: Node = level.get_node("Overlay")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	for s in [6, 7]:
		mission.call(&"_enter", s)
		await _frames(20)
		var id := String(mission.call(&"current_step_id"))
		for path in ["Root/BigKey", "Root/Subtitle", "Root/StepLabel", "Root/Skip"]:
			var c := overlay.get_node(path) as Control
			if c.is_visible_in_tree():
				_inside(c, "%s overlay %s" % [id, path.get_file()])
		var big := overlay.get_node("Root/BigKey") as Control
		var objective_line := _objective_rect()
		u.check(big.is_visible_in_tree(), "%s: big keycap visible" % id)
		u.check(
				objective_line.size.x <= 0.0
				or not big.get_global_rect().intersects(objective_line),
				"%s: big keycap clear of the objective line" % id
		)
		var sub := overlay.get_node("Root/Subtitle") as Control
		var vitals := _hud_rect(&"vitals")
		u.check(
				not sub.is_visible_in_tree()
				or vitals.size.x <= 0.0
				or not sub.get_global_rect().intersects(vitals),
				"%s: subtitle clear of the vitals" % id
		)
		u.data["shot_" + id] = await u.screenshot("d40_train2_%s_%s" % [id, tag])


func _upgrade_card() -> void:
	settings.call(&"set_value", &"campaign_unlocked", 2)
	settings.call(&"set_value", &"armor_tier", 2)
	settings.call(&"set_value", &"armor_tier_seen", 1)
	game.call(&"start_campaign_mission", 1)
	await _frames(5)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var card: Control = game.call(&"armor_upgrade_card")
	await create_timer(2.6, true, false, true).timeout
	u.check(bool(card.call(&"showing")), "upgrade card shows entering M2 at tier 2")
	for node in card.find_children("*", "Control", true, false):
		var c := node as Control
		if c.is_visible_in_tree() and c.size.x > 1.0:
			_inside(c, "upgrade card %s" % c.name)
	var heading: Label = card.find_child("Heading", true, false)
	u.check(
			heading.get_minimum_size().x <= heading.size.x + 0.5,
			"upgrade card heading fits its width (%s)" % heading.text
	)
	var objective_line := _objective_rect()
	var panel := card.get_node("Panel") as Control
	u.check(
			objective_line.size.x <= 0.0 or not panel.get_global_rect().intersects(objective_line),
			"upgrade card clear of the objective line"
	)
	u.data["shot_card"] = await u.screenshot("d40_train2_upgrade_card_%s" % tag)
	await create_timer(2.0, true, false, true).timeout


func _zeal_bar() -> void:
	settings.call(&"set_value", &"armor_tier", 5)
	settings.call(&"set_value", &"armor_tier_seen", 5)
	game.call(&"start_campaign_mission", 0)
	await _frames(5)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	player.call(&"add_zeal", 100.0)
	await _frames(6)
	var hud: Node = game.get("v2_hud")
	var badge: Control = hud.call(&"armor_tier_badge")
	var zeal: Control = hud.call(&"zeal_bar")
	u.check(
			zeal.is_visible_in_tree() and bool(zeal.call(&"is_full_pulse")),
			"Mk.V zeal gauge visible and full"
	)
	_inside(badge, "tier badge")
	for node in [zeal] + zeal.find_children("*", "Control", true, false):
		var c := node as Control
		if c.is_visible_in_tree() and c.size.x > 1.0:
			_inside(c, "zeal gauge %s" % c.name)
	var vitals := _hud_rect(&"vitals")
	u.check(
			vitals.size.x <= 0.0
			or (
					vitals.grow(1.0).encloses(zeal.get_global_rect())
					or _inside_view(zeal.get_global_rect())
			),
			"zeal gauge inside the vitals block or the screen"
	)
	var controls := _hud_rect(&"controls")
	u.check(
			controls.size.x <= 0.0 or not zeal.get_global_rect().intersects(controls),
			"zeal gauge clear of the control hint line"
	)
	u.data["shot_zeal"] = await u.screenshot("d40_train2_zeal_%s" % tag)


# ---------- Helpers ----------


func _inside(c: Control, label: String) -> void:
	var r := c.get_global_rect()
	u.check(_inside_view(r), "%s %s inside the viewport (%s)" % [tag, label, str(r)])


func _inside_view(r: Rect2) -> bool:
	var view := root.get_visible_rect()
	return (
			r.position.x >= view.position.x - 0.5
			and r.position.y >= view.position.y - 0.5
			and r.end.x <= view.end.x + 0.5
			and r.end.y <= view.end.y + 0.5
	)


func _hud_rect(id: StringName) -> Rect2:
	var hud: Node = game.get("v2_hud")
	if hud == null or not hud.has_method(&"region_rect"):
		return Rect2()
	return hud.call(&"region_rect", id)


func _objective_rect() -> Rect2:
	return _hud_rect(&"objective")


func _frames(n: int) -> void:
	for i in n:
		await process_frame
