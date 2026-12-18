extends "res://tests/induction/field_phone.gd"
## Replay five chapters of objective captions on the live field HUD during a
## streak. This isolates the layout from encounter and checkpoint timing.
## Use --language=zh to run the native locale and eyes for rendered samples.

const CAPTIONS: Dictionary = {
	"d54.m1.obj.": "gallery lever cross relay hold_clear return hold bell clear exit",
	"field.": "reload loaded watch gallery_dead regroup opening console return rising",
	"d54.m2.obj.": "valve valve_paused core",
	"rail.": "door tunnel left steam back cross leave face lift foot deck "
	+ "return walk home fork pump shut_low turn shut_high",
	"yard.": "clear repair block wait gate arrive lift pace guard_w guard_e west east",
	"archive.": "clear down cross up bars quiet choice direct record return "
	+ "fast slow guard board ride rising lever evac",
	"dawn.": "pull ride rejoin guard wing fork bonus top west down rim "
	+ "ramp voices lower hold board",
}
const BARS: Array[String] = [
	"d54.m1.obj.hold",
	"d54.m1.obj.return",
	"d54.m2.obj.valve",
	"d54.m2.obj.valve_paused",
	"archive.ride",
	"archive.fast",
	"archive.record",
	"archive.return",
	"archive.slow",
	"dawn.lower",
	"dawn.ride",
	"dawn.rejoin",
	"dawn.hold",
]
const VIEWS: Array[Vector3i] = [
	Vector3i(844, 390, 0),
	Vector3i(640, 360, 0),
	Vector3i(844, 390, 24),
]

var _bars: Control
var _messages: Dictionary
var _locale: String
var _eyes: bool
var _samples: Array[Dictionary] = []
var _thumbs: Array[Dictionary] = []


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	mission.set_physics_process(false)
	mission.set_process(false)
	objective = game.objective
	objective.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	var database: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://localization/messages.json")
	)
	_messages = database.messages
	_locale = i18n.language()
	if _locale.is_empty():
		_locale = "en"
	_bars = game.v2_hud
	_eyes = DisplayServer.get_name() != "headless" and "eyes" in OS.get_cmdline_user_args()
	for view: Vector3i in VIEWS:
		await _view_profile(view)
	u.data["language"] = _locale
	u.data["captions"] = _samples
	u.data["controls"] = _thumbs
	objective.set_process(true)
	game.open_main_menu()
	await u.frames(4)
	u.finish("CALLOUT_RESULT")


func _view_profile(view: Vector3i) -> void:
	root.size = Vector2i(view.x, view.y)
	pad.safe_insets_override = Vector4(68, view.z, 68, 24)
	await u.frames(3)
	# A fixed-rate headless test can finish before the real-time cutout poll.
	pad.refresh_layout()
	await u.frames(5)
	u.check(
			pad.safe_insets() == pad.safe_insets_override
			and _bars._field_insets == pad.safe_insets_override,
			"safe insets synchronized %s" % view
	)
	var areas: Array[Rect2] = _touch_areas(view)
	for prefix: String in CAPTIONS:
		for suffix: String in String(CAPTIONS[prefix]).split(" "):
			var key: String = prefix + suffix
			await _display_caption(view, areas, key, "rail.high")
			if key in ["d54.m2.obj.valve", "d54.m2.obj.valve_paused"]:
				await _display_caption(view, areas, key, "rail.low")


func _touch_areas(view: Vector3i) -> Array[Rect2]:
	var safe: Vector4 = pad.safe_insets()
	var inner := Rect2(
			Vector2(safe.x, safe.y),
			pad.size - Vector2(safe.x + safe.z, safe.y + safe.w)
	)
	var actions: Array[StringName] = [&"pause"]
	actions.append_array(pad.SLOTS.keys())
	var regions: Array[Rect2] = []
	var sizes: Dictionary = {}
	var clear: bool = true
	for action: StringName in actions:
		var face: Button = pad.pause_button() if action == &"pause" else pad.button(action)
		var centre: Vector2 = face.get_global_rect().get_center()
		if not face.visible:
			clear = clear and not pad._circle_contains(face, centre)
			continue
		var radius: float = face.circle_radius()
		var area := Rect2(centre - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
		clear = clear and inner.grow(0.5).encloses(area)
		for neighbor: Rect2 in regions:
			(
					clear
			) = (
					clear
					and centre.distance_to(neighbor.get_center()) + 0.5
					>= radius + neighbor.size.x * 0.5
			)
		for direction: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			clear = clear and pad._circle_contains(face, centre + direction * (radius - 1.0))
			clear = clear and not pad._circle_contains(face, centre + direction * (radius + 1.0))
		regions.append(area)
		sizes[action] = str(area)
	_thumbs.append({ "view": str(view), "hit_rects": sizes })
	u.check(
			clear
			and sizes.has_all(
					[&"pause", &"fire", &"melee", &"swap", &"reload", &"dodge", &"throw"]
			),
			"independent circular touch regions %s" % view
	)
	return regions


func _display_caption(view: Vector3i, areas: Array[Rect2], key: String, valve: String) -> void:
	var title: String = "%s %s %s" % [view, key, valve]
	if not _messages.has(key) or not _messages[key].translations.has(_locale):
		u.check(false, "missing caption " + title)
		return
	var raw: String = _messages[key].translations[_locale]
	var name_label: String = _messages[valve].translations[_locale]
	var phrase: String = raw.format({ "count": 12, "percent": 100, "name": name_label })
	objective.text = phrase
	objective.progress = 0.65 if (key.begins_with("yard.") or key in BARS) else -1.0
	objective.secondary_progress = 0.92 if key.begins_with("yard.") else -1.0
	_bars.show_streak(10)
	await u.frames(6)
	var stripe: Label = _bars._streak_label
	var label: Label = _bars._objective_label
	var tab: Button = _bars._quest_tab
	var band: Rect2 = _bars._objective_zone.get_global_rect()
	var rect: Rect2 = stripe.get_global_rect()
	var gap: float = rect.position.y - band.end.y
	var font_px: int = label.get_theme_font_size("font_size")
	var visible: bool = stripe.is_visible_in_tree() and _bars._objective_zone.is_visible_in_tree()
	var aligned: bool = tab.is_visible_in_tree() and tab.get_global_rect().is_equal_approx(band)
	for area: Rect2 in areas:
		aligned = aligned and not band.intersects(area)
	var row: Dictionary = {
		"view": str(view),
		"key": key,
		"rows": label.get_line_count(),
		"caption": label.text,
		"visible": visible,
		"task": str(band),
		"streak": str(rect),
		"gap": gap,
		"font": font_px,
		"fitted": label.get_visible_line_count(),
		"hit": aligned,
	}
	_samples.append(row)
	u.check(visible and gap >= 0.0, title + " streak below objective")
	u.check(aligned, title + " journal covers the objective and misses the dials")
	u.check(
			font_px >= 22
			and not phrase.is_empty()
			and not phrase.contains("{")
			and label.text == phrase
			and label.get_visible_line_count() >= label.get_line_count(),
			title + " full-size caption without clipping"
	)
	if _eyes and key in ["dawn.lower", "yard.pace"]:
		await u.screenshot("%s_%d_%d" % [key.replace(".", "_"), view.x, view.z])
