extends Control
## Field-only victory presentation. The existing result menu owns focus,
## actions, visibility and the source payload used on language changes.

const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const UiKit = preload("res://ui/ui_kit.gd")
const GreyLine = preload("res://game/greyline/through/grey_line.gd")

const Story = preload("res://game/induction/last_train_story.gd")
const MAIL_RUN := "res://game/greyline/through/mail_run.gd"
const ReplayButton = preload("res://game/induction/epilogue/ReplayButton.tscn")
const ReplayScene = preload("res://game/induction/epilogue/AfterTwoTaps.tscn")
const ReplayPlayer = preload("res://game/induction/epilogue/after_two_taps.gd")
# The result already belongs to the player. A fast exit must not bury a
# passenger's last reply or make anyone wait for a second, timed screen.
const REPLIES := {1: [12, "correction"], 2: [24, "late"], 3: [33, "below", "river"], 4: [43, "wake"]}

@export var storm: Texture2D
@export var dawn: Texture2D
@export_range(0.0, 1.0) var winding_seconds: float = 0.36

@onready var forward: Button = %Next
@onready var retry: Button = %Retry
@onready var menu: Button = %Menu
@onready var _sky: ShaderMaterial = $Sky.material as ShaderMaterial
@onready var _safe: MarginContainer = $Safe
@onready var _seal: Control = $Seal
@onready var _actions: HBoxContainer = $Safe/Report/Actions
@onready var _outcome: HBoxContainer = $Safe/Report/Header/Outcome
@onready var _brow: HBoxContainer = $Safe/Report/Header/Brow
@onready var _title: Label = %Title
@onready var _ticket: ColorRect = %Ticket
@onready var _stamp: ShaderMaterial = _ticket.material as ShaderMaterial
var _wind: Tween
var _terminus: bool
var _impression: float
var _report_width: float = 600.0
var score: AudioStreamPlayer
var replay: Button
var _screen: ReplayPlayer
var _insets: Vector4
var _unavailable := false


func _ready() -> void:
	replay = ReplayButton.instantiate() as Button
	_actions.add_child(replay)
	_actions.move_child(replay, retry.get_index())
	PressSkin.fit(replay, false, true, 9.0)
	replay.pressed.connect(_watch)
	var delivery := get_tree().get_first_node_in_group(&"field_delivery")
	if delivery != null:
		delivery.movie_ready.connect(_reel_arrived)
	i18n.language_changed.connect(_refresh_replay)
	_refresh_replay()
	PressSkin.fit(forward, true, true, 9.0)
	PressSkin.fit(retry, false, true, 9.0)
	PressSkin.fit(menu, false, true, 9.0)
	for label: Label in [%Mission, %Progress, %Extras]:
		label.add_theme_font_override(&"font", UiKit.font("bold"))
	visibility_changed.connect(_on_visibility_changed)


func _exit_tree() -> void:
	i18n.language_changed.disconnect(_refresh_replay)
	var delivery := get_tree().get_first_node_in_group(&"field_delivery")
	if delivery != null and delivery.movie_ready.is_connected(_reel_arrived):
		delivery.movie_ready.disconnect(_reel_arrived)


func _reel_arrived(clip: String) -> void:
	if clip == "after_two_taps" and _terminus and is_visible_in_tree() and not _unavailable:
		replay.show()
		retry.focus_neighbor_left = retry.get_path_to(replay)
		apply_layout(_insets)


func _refresh_replay() -> void:
	replay.text = i18n.text("after.replay", "After Two Taps")
	replay.accessibility_name = i18n.text("after.watch", "Watch After Two Taps")
	if replay.is_visible_in_tree():
		apply_layout(_insets)


func _watch() -> void:
	if not _terminus or not replay.is_visible_in_tree() or is_instance_valid(_screen):
		return
	var entry: Node = get_tree().current_scene
	if entry != null and entry.has_method(&"gameplay_input_blocked") and entry.call(&"gameplay_input_blocked"):
		return
	_screen = ReplayScene.instantiate() as ReplayPlayer
	_screen.closed.connect(_projection_closed)
	$Passenger.set_process(false)
	add_child(_screen)
	_screen.open_from_report(score, _insets)


func _projection_closed(unavailable: bool) -> void:
	_screen.queue_free()
	_screen = null
	if is_visible_in_tree():
		$Passenger.set_process(true)
	if unavailable:
		_unavailable = true
		replay.hide()
		retry.focus_neighbor_left = NodePath()
		if is_visible_in_tree():
			retry.grab_focus()
			apply_layout(_insets)


## The stamp has its own column. Measure the actual glyphs, including fixed
## tracking, then let the title wrap if one line would require tiny type.
func _fit_heading() -> void:
	var font: Font = _title.get_theme_font(&"font")
	var words: String = _title.tr(_title.text)
	var width: float = floorf(_report_width) - _ticket.custom_minimum_size.x - _outcome.get_theme_constant("separation") - 2.0
	var low: int = 30
	var high: int = 70
	while low < high:
		var px: int = ceili((low + high) * 0.5)
		if font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= width:
			low = px
		else:
			high = px - 1
	if _title.get_theme_font_size(&"font_size") != low:
		_title.add_theme_font_size_override(&"font_size", low)


func _transcript(chapter: int) -> void:
	%LastCall.visible = REPLIES.has(chapter)
	if not %LastCall.visible:
		%LastCall.text = ""
		return
	var exchange: Array = REPLIES[chapter]
	# The paid route's dialogue is mounted only when those chapters are admitted.
	var dialogue: Script = Story if chapter <= 2 else load(MAIL_RUN)
	var parts: Array = dialogue.new().sequences[exchange[0]]
	var heard := PackedStringArray()
	for part: Story.Beat in parts:
		if part.id in exchange:
			heard.append(Story.transcript(part))
	%LastCall.text = "\n".join(heard)


func present(stats: Dictionary, elapsed: String, extras: PackedStringArray) -> void:
	var chapter: int = maxi(1, GreyLine.IDS.find(stats.get("mission_id", &"")) + 1)
	var terminus: bool = chapter == GreyLine.IDS.size()
	if _terminus != terminus:
		PressSkin.fit(retry, terminus, true, 9.0)
	_terminus = terminus
	_stamp.set_shader_parameter(&"seven_aboard", terminus)
	_stamp.set_shader_parameter(&"impression", _impression if _terminus else 0.0)
	forward.visible = not terminus
	var movie: String = load("res://game/greyline/quality/field_delivery.gd").resolve(get_tree(), ReplayPlayer.MOVIE) if terminus else ""
	replay.visible = not _unavailable and not movie.is_empty() and FileAccess.file_exists(movie)
	$Passenger.set_station(terminus)
	_sky.set_shader_parameter(&"quay", dawn if terminus else storm)
	forward.text = GameText.text("through.next", "Chapter {n}", {"n": chapter + 1})
	var left: Button = replay if terminus else forward
	retry.focus_neighbor_left = retry.get_path_to(left) if left.visible else NodePath()
	%Mission.text = GreyLine.badge(chapter)
	%Progress.text = GameText.text("station.count", "{stop} / {total}", {"stop": chapter, "total": GreyLine.IDS.size()})
	var titles: Array[String] = ["Train clear of Lowbank", "Detour via South Yard", "Dispatch power restored", "Eastgate clearance secured", "All 48 aboard"]
	%Title.text = GameText.text("through.win.%d" % chapter, titles[chapter - 1], {})
	_transcript(chapter)
	_fit_heading()
	fill_scores(%Stats, stats, elapsed)
	%Extras.text = " · ".join(extras)
	%Extras.visible = not extras.is_empty()
	retry.text = GameText.text("v2.campaign.replay", "Replay mission", {})
	menu.text = GameText.text("v2.end.menu", "Main menu", {})


## Use the same six measures for the platform report and the rescue card.
static func fill_scores(grid: GridContainer, stats: Dictionary, elapsed: String) -> void:
	_set_stat(grid, "Time", GameText.text("field.report.time", "Time", {}), elapsed)
	_set_stat(grid, "Kills", GameText.text("field.report.kills", "Kills", {}), str(int(stats.get("kills", 0))))
	_set_stat(grid, "Melee", GameText.text("field.report.melee", "Melee kills", {}), str(int(stats.get("melee_kills", 0))))
	var damage: int = roundi(float(stats.get("damage_taken", 0.0)))
	var armor: int = roundi(float(stats.get("armor_gained", 0.0)))
	_set_stat(grid, "Damage", GameText.text("field.report.damage", "Damage taken", {}), str(damage))
	_set_stat(grid, "Armor", GameText.text("field.report.armor", "Armour gained", {}), str(armor))
	_set_stat(grid, "Peak", GameText.text("field.report.peak", "Peak enemies", {}), str(int(stats.get("peak_alive", 0))))


static func _set_stat(grid: GridContainer, key: String, caption: String, value: String) -> void:
	var cell: Control = grid.get_node(key)
	cell.get_node("Caption").text = caption
	cell.get_node("Value").text = value


func apply_layout(insets: Vector4) -> void:
	_insets = insets
	if is_instance_valid(_screen):
		_screen.fit_safe_area(insets)
	var width: float = size.x - insets.x - insets.z
	var height: float = size.y - insets.y - insets.w
	var stacked: bool = height > width
	# A wide stat, station or action row must move the portrait with the panel.
	var target_width: float = 600.0 if stacked else clampf(width * 0.49, 600.0, 710.0)
	var row_width: float = maxf(_brow.get_combined_minimum_size().x, %Stats.get_combined_minimum_size().x)
	var report_width: float = maxf(target_width, maxf(row_width, _actions.get_combined_minimum_size().x) + 8.0)
	var zoom: float = minf(1.75, minf(width / (report_width + 30.0), height / 1040.0)) if stacked else 1.0
	_report_width = report_width
	_fit_heading()
	var left: float = (width - report_width * zoom) * 0.5 if stacked else width * 0.068
	var crest_space: float = minf(height * 0.39, 740.0) if stacked else 0.0
	_safe.scale = Vector2.ONE * zoom
	_safe.offset_left = roundf(insets.x + left)
	_safe.offset_right = _safe.offset_left + roundf(report_width)
	_safe.offset_top = insets.y + crest_space
	_safe.offset_bottom = _safe.offset_top + (height - crest_space) / zoom - size.y
	# Leave the left lancet clear of the figures even on near-square tablets.
	var space: float = width - left - report_width
	var seal_height: float = minf(height, space * 1.4) if not stacked else crest_space
	var center_x: float = width - space * 0.5 if not stacked else width * 0.5
	var center_y: float = height * 0.5 if not stacked else height * 0.5 - 292.0 * zoom
	_seal.size = Vector2(width, seal_height)
	_seal.position = Vector2(insets.x, insets.y + center_y - seal_height * 0.477)
	var bounds: Vector2 = Vector2(width * 0.95, crest_space) if stacked else Vector2(space - 12.0, height)
	var middle: Vector2 = Vector2(insets.x + center_x, insets.y + center_y)
	$Passenger.frame_in(Rect2(middle - bounds * 0.5, bounds))
	# The wrapping label inside the centred plate otherwise requests one glyph.
	var tip: Label = $Passenger/Turn/Band/Plate/Caption
	var tip_width: float = tip.get_theme_font(&"font").get_string_size(tip.text, HORIZONTAL_ALIGNMENT_LEFT, -1, tip.get_theme_font_size(&"font_size")).x
	tip.custom_minimum_size.x = clampf(ceilf(tip_width) + 16.0, 0.0, maxf(0.0, $Passenger.size.x - 52.0))
	_sky.set_shader_parameter(&"group_center", middle.x / maxf(size.x, 1.0))
	_sky.set_shader_parameter(&"stacked", 1.0 if stacked else 0.0)
	_sky.set_shader_parameter(&"aspect", size.aspect())
	_seal.title_x = center_x / maxf(width, 1.0)
	_seal.queue_redraw()


func _on_visibility_changed() -> void:
	if _wind != null:
		_wind.kill()
	if not is_visible_in_tree():
		return
	# Actions and scores are available immediately. The figure and clock are presentation only.
	_wind_to(0.36)
	_wind = create_tween()
	_wind.tween_method(_wind_to, 0.36, 1.0, winding_seconds)


func _wind_to(progress: float) -> void:
	_seal.wind(progress, 0.0, Vector2.ZERO, true)
	# Reuse the report clock. A language refresh only reapplies its current state.
	_impression = inverse_lerp(0.36, 1.0, progress)
	if _terminus:
		_stamp.set_shader_parameter(&"impression", _impression)


func report_text() -> String:
	var parts: PackedStringArray = [%Mission.text, %Title.text]
	if %LastCall.visible:
		parts.append(%LastCall.text)
	for cell: Control in %Stats.get_children():
		parts.append("%s %s" % [cell.get_node("Caption").text, cell.get_node("Value").text])
	if %Extras.visible:
		parts.append(%Extras.text)
	parts.append(%Progress.text)
	return "\n".join(parts)
