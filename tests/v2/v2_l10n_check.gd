extends SceneTree
## D40-L10N (docs/execution/D40-L10N.md): English really shows English in the V2 campaign.
##   1. Catalog: source_language == "zh"; every key reachable in the V2 export (D40-PACK dependency
##      scan, listed in tests/v2/v2_l10n_keys.json with its source default) has en (no CJK), fr
##      and es with the default's placeholders.
##   2. The 14 keys whose code default changed to Chinese: the catalog lookup for zh equals the
##      text Chinese players saw before (the old zh translation) and en equals the old English
##      default (tests/v2/v2_l10n_keys.json "changed").
##   3. Rendered UI in the language given after `--` (`--language=en`, `--language=zh`, or none):
##      main menu, mission select, V2 HUD objective line and weapon list, pause menu, V2 death
##      screen title and enemy name; screenshots per language. Expected strings come from the
##      catalog for that language.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_l10n_check.gd --label L10N-en -- --language=en
##   engine-cli check run ... --label L10N-zh -- --language=zh
##   engine-cli check run ... --label L10N-none
##   4. (only without a language argument, D40-WEBFIX) runtime language change as on Web: the
##      host language arrives after startup through the SDK's host entry (i18n._receive_language,
##      the call the Web bridge makes); the V2 HUD bottom control line and the training room's
##      step override must rerender in English in place, then back to the default.
## Prints V2_L10N_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const CATALOG := "res://localization/messages.json"
const KEYS := "res://tests/v2/v2_l10n_keys.json"
const CatalogScript := preload(
		"res://addons/gamewave_sdk/platform/ui/localization/message_catalog.gd"
)

var u: Util
var lang: String = ""
var tag: String = "none"
var messages: Dictionary = {}
## Source (zh) defaults of the reachable keys (tests/v2/v2_l10n_keys.json "reachable").
var defaults: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--language="):
			lang = arg.trim_prefix("--language=")
	tag = lang if not lang.is_empty() else "none"
	u.data["language"] = tag
	_catalog_checks()
	await _ui_checks()
	if lang.is_empty():
		await _runtime_switch_checks()
	u.finish("V2_L10N_RESULT")


## D40-WEBFIX: Web-style language change after startup (no native --language).
func _runtime_switch_checks() -> void:
	var game := u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	game.set("v2_intro_enabled", false)
	game.call(&"start_campaign_mission", 0)
	await _frames(30)
	var hud: Node = game.get("v2_hud")
	var hint: Label = hud.get("_hint_label")
	var zh_line := String(defaults.get("v2.hud.controls3", ""))
	var en_line := _translation("v2.hud.controls3", "en")
	u.check(hint.text == zh_line and not zh_line.is_empty(), "runtime: control line starts in the default (zh) (%s)" % hint.text.left(40))
	var changed := [0]
	var on_changed := func() -> void: changed[0] += 1
	i18n.language_changed.connect(on_changed)
	i18n._receive_language("en")
	await _frames(2)
	u.check(changed[0] == 1 and i18n.language() == "en", "runtime: host language en emits language_changed once (%d, %s)" % [changed[0], i18n.language()])
	u.check(hint.text == en_line and not en_line.is_empty(), "runtime en: HUD control line rerendered in English (%s)" % hint.text.left(40))
	var objective_label: Label = hud.get("_objective_label")
	u.data["runtime_en_objective"] = objective_label.text
	u.data["shot_runtime_en_hud"] = await u.screenshot("l10n_runtime_en_hud")
	# Training room: the step override follows the language too.
	game.call(&"start_v2_training")
	await _frames(40)
	var mission: Node = (game.get("level") as Node).get_node("Mission")
	var tap := InputEventKey.new()
	tap.keycode = KEY_SPACE
	tap.physical_keycode = KEY_SPACE
	tap.pressed = true
	Input.parse_input_event(tap)
	await _frames(2)
	tap = tap.duplicate()
	tap.pressed = false
	Input.parse_input_event(tap)
	await _frames(6)
	u.check(int(mission.get("step")) == 1, "runtime: training reached step 1 (%d)" % int(mission.get("step")))
	hud = game.get("v2_hud")
	hint = hud.get("_hint_label")
	u.check(hint.text == _translation("v2.train.hint.move", "en"), "runtime en: training step override is English (%s)" % hint.text)
	i18n._receive_language("")
	await _frames(2)
	u.check(i18n.language() == "", "runtime: host language cleared")
	u.check(hint.text == String(defaults.get("v2.train.hint.move", "")), "runtime: training override rerendered back to the default (%s)" % hint.text)
	mission.call(&"_apply_control_hint", -1)
	await _frames(1)
	u.check(hint.text == zh_line, "runtime: clearing the override restores the default full line")
	i18n._receive_language("en")
	await _frames(1)
	u.check(hint.text == en_line, "runtime en: full line after the override is English")
	i18n._receive_language("")
	i18n.language_changed.disconnect(on_changed)


func _translation(key: String, language: String) -> String:
	var tr: Dictionary = (messages.get(key, {}) as Dictionary).get("translations", {})
	return String(tr.get(language, ""))


func _catalog_checks() -> void:
	var cat: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	messages = cat.get("messages", {})
	u.check(String(cat.get("source_language", "")) == "zh", "catalog source_language is zh")
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(KEYS))
	var reach: Dictionary = spec.get("reachable", {})
	defaults = reach
	u.data["reachable_keys"] = reach.size()
	u.check(reach.size() >= 450, "reachable V2 key list loaded (%d)" % reach.size())
	var cjk := RegEx.create_from_string(
			"[\\x{3000}-\\x{303f}\\x{3400}-\\x{9fff}\\x{ff00}-\\x{ffef}]"
	)
	var missing: Array = []
	var cjk_en: Array = []
	var bad_ph: Array = []
	for key: String in reach:
		var default_text: String = reach[key]
		var tr: Dictionary = (messages.get(key, {}) as Dictionary).get("translations", {})
		for l in ["en", "fr", "es"]:
			var v: Variant = tr.get(l)
			if not (v is String) or String(v).strip_edges().is_empty():
				missing.append("%s/%s" % [key, l])
				continue
			if _names(String(v)) != _names(default_text):
				bad_ph.append("%s/%s" % [key, l])
		if tr.get("en") is String and cjk.search(String(tr["en"])) != null:
			cjk_en.append(key)
	u.data["missing"] = missing.slice(0, 20)
	u.check(
			missing.is_empty(),
			"every reachable key has en/fr/es (missing %d: %s)"
			% [missing.size(), str(missing.slice(0, 6))]
	)
	u.check(
			cjk_en.is_empty(),
			"no CJK characters in en translations (%s)" % str(cjk_en.slice(0, 6))
	)
	u.check(
			bad_ph.is_empty(),
			"placeholders match the default in every language (%s)" % str(bad_ph.slice(0, 6))
	)
	# The 14 changed defaults, through the SDK catalog's own lookup.
	var catalog := CatalogScript.new()
	catalog.load_file(CATALOG)
	var changed: Dictionary = spec.get("changed", {})
	var wrong: Array = []
	for key: String in changed:
		var row: Dictionary = changed[key]
		var params := { "wave": 2, "left": 5, "name": "Ada" }
		var zh_now := String(catalog.call(&"text", "zh", key, String(row["default"]), params))
		var en_now := String(catalog.call(&"text", "en", key, String(row["default"]), params))
		var zh_before := _fmt(String(row["zh_before"]), params)
		var en_before := _fmt(String(row["en_before"]), params)
		if zh_now != zh_before or en_now != en_before:
			wrong.append("%s zh[%s|%s] en[%s|%s]" % [key, zh_now, zh_before, en_now, en_before])
	u.data["changed_keys"] = changed.size()
	u.check(
			changed.size() == 14 and wrong.is_empty(),
			"14 changed keys: zh shows the old Chinese, en the old English (%s)"
			% str(wrong.slice(0, 4))
	)
	# Enemy data text goes through enemy.<id>.*.
	for id in [
		"xeno",
		"xeno_brute",
		"xeno_brute_boss",
		"xeno_spitter",
		"xeno_bloater",
		"xeno_winged",
		"xeno_witch",
	]:
		var ok := true
		for part in ["name", "rule", "advice"]:
			ok = ok and messages.has("enemy.%s.%s" % [id, part])
		u.check(ok, "enemy.%s.name/rule/advice in the catalog" % id)


func _ui_checks() -> void:
	await u.enter_main(false)
	var game := u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	u.data["i18n_language"] = i18n.language()
	u.check(i18n.language() == lang, "i18n.language() is the requested one (%s)" % i18n.language())
	await _frames(20)
	var start: Button = menus.call(&"start_mission_button")
	_expect(start.text, "v2.menu.start", "main menu start row")
	u.data["shot_menu"] = await u.screenshot("l10n_%s_menu" % tag)
	var v2_menu: Node = menus.get("_v2_menu_node")
	v2_menu.call(&"open_mission_select")
	await _frames(6)
	var page: Node = menus.call(&"mission_select")
	var title: Label = page.get("_title")
	_expect(title.text, "v2.campaign.select_title", "mission select title")
	u.data["shot_select"] = await u.screenshot("l10n_%s_select" % tag)
	v2_menu.call(&"close_mission_select", false)
	# M1 in V2 mode: HUD objective line and weapon list.
	game.set("v2_intro_enabled", false)
	game.call(&"start_campaign_mission", 0)
	await _frames(40)
	var player: Node = game.get("player")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var objective: Node = game.get_node("ObjectiveState")
	var obj_text := String(objective.get("text"))
	u.data["objective_text"] = obj_text
	if lang == "en":
		u.check(
				obj_text.begins_with("Walk to the relay"),
				"en: V2 HUD objective line is English (%s)" % obj_text
		)
	else:
		u.check(
				obj_text.begins_with("走到中继台"),
				"%s: V2 HUD objective line is the Chinese default (%s)" % [tag, obj_text]
		)
	var hud: Node = game.get("v2_hud")
	var list: Node = hud.get("_weapon_list")
	var row_text := ""
	for row in list.find_children("*", "Label", true, false):
		row_text += (row as Label).text + " "
	u.data["weapon_list"] = row_text
	_expect_contains(row_text, "weapon.bolter.short", "V2 HUD weapon list")
	u.data["shot_hud"] = await u.screenshot("l10n_%s_hud" % tag)
	# Pause menu.
	game.call(&"pause")
	await _frames(6)
	var pause: Node = game.get_node("MenuLayer/PauseMenu")
	var pause_text := ""
	for l in pause.find_children("*", "Label", true, false):
		if (l as Label).is_visible_in_tree():
			pause_text += (l as Label).text + " "
	for b in pause.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree():
			pause_text += (b as Button).text + " "
	u.data["pause_text"] = pause_text
	_expect_contains(pause_text, "pause.title", "pause menu title")
	_expect_contains(pause_text, "pause.resume", "pause menu resume")
	u.data["shot_pause"] = await u.screenshot("l10n_%s_pause" % tag)
	game.call(&"resume")
	await _frames(6)
	# V2 death screen (killed by an armoured xeno).
	player.set(&"invulnerable", false)
	player.call(&"take_damage", 9999.0, player.global_position + Vector3(0, 0, -2), &"xeno_brute")
	await create_timer(2.0, true, false, true).timeout
	var end_text := String(menus.call(&"v2_end_text"))
	u.data["death_text"] = end_text
	_expect_contains(end_text, "v2.end.dead", "death screen title")
	_expect_contains(end_text, "enemy.xeno_brute.name", "death screen enemy name")
	u.data["shot_death"] = await u.screenshot("l10n_%s_death" % tag)


## Text the catalog gives for `key` in the current language (default when not translated).
func _catalog_text(key: String) -> String:
	var tr: Dictionary = (messages.get(key, {}) as Dictionary).get("translations", {})
	if lang != "" and lang != "zh" and tr.get(lang) is String:
		return String(tr[lang])
	# Source language (zh) or no language: the caller default.
	return String(defaults.get(key, tr.get("zh", "")))


func _expect(actual: String, key: String, label: String) -> void:
	var want := _catalog_text(key)
	u.check(actual == want, "%s: %s shows %s (%s)" % [tag, label, want, actual])


func _expect_contains(actual: String, key: String, label: String) -> void:
	var want := _catalog_text(key)
	var head := want.split("{")[0].strip_edges()
	u.check(
			not head.is_empty() and actual.contains(head),
			"%s: %s contains %s (%s)" % [tag, label, head, actual.left(120)]
	)


func _names(s: String) -> Array:
	var out: Array = []
	for m in RegEx.create_from_string("\\{([A-Za-z_][A-Za-z0-9_]*)\\}").search_all(s):
		if not out.has(m.get_string(1)):
			out.append(m.get_string(1))
	out.sort()
	return out


func _fmt(s: String, params: Dictionary) -> String:
	var out := s
	for k in params:
		out = out.replace("{%s}" % k, str(params[k]))
	return out


func _frames(n: int) -> void:
	for i in n:
		await process_frame
