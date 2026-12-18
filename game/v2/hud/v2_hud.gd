class_name V2Hud
extends Control
## V2 marine HUD (target B, docs/art/v2_target_02.png): armour + health bars bottom-left, ammo
## bottom-right, one objective line with a progress bar at top centre. Presentation only: reads the
## player, its weapons and ObjectiveState. The classic HUD keeps the crosshair, hit marker, world
## marker, edge arrow, prompt and notices; its own panels are hidden in V2 mode.

const UiKit = preload("res://ui/ui_kit.gd")
## D-40b power-armour stage badge and Mk.V zeal gauge (docs/design_v2.md §18.2).
const ArmorTierBadgeScene: PackedScene = preload("res://game/v2/hud/ArmorTierBadge.tscn")
const ZealBarScene: PackedScene = preload("res://game/v2/hud/ZealBar.tscn")
## D40-HUDHIT crosshair hit marker (white hit / yellow head / red kill).
const V2HitMarkerScene: PackedScene = preload("res://game/v2/hud/V2HitMarker.tscn")

const Meter = preload("res://game/greyline/dials/meter.gd")
const METER_SCENE = preload("res://game/greyline/dials/Meter.tscn")
const GAUGE_FRAME = preload("res://game/greyline/dials/Gauge.tres")
const DISPATCH_FRAME = preload("res://game/greyline/dials/Dispatch.tres")
const PLATE_FONT = preload("res://game/greyline/dials/Engraved.tres")

const ARMOR_COLOR := Color(0.33, 0.85, 0.95)
const HEALTH_COLOR := Color(0.86, 0.16, 0.14)
const PANEL_COLOR := Color(0.03, 0.04, 0.05, 0.62)
const TEXT_COLOR := Color(0.93, 0.94, 0.95)
const MUTED_COLOR := Color(0.62, 0.66, 0.7)
const SELECTED_ROW_COLOR := Color(0.33, 0.85, 0.95, 0.22)
## Source-default short names for the weapon list (localized as weapon.<id>.short). Chinese like the
## other V2 HUD defaults, so the list never mixes languages with the rest of the HUD.
const SHORT_NAMES: Dictionary = {
	&"chainsword": "Rift-Toothed Chainblade", &"axe": "Axe", &"chainsaw": "Chainsaw", &"bolter": "Heavy Rifle",
	&"glock17": "Pistol", &"revolver": "Revolver", &"mp133": "Pump", &"dbs": "Double",
	&"ak74n": "AK", &"chaingun": "Chaingun", &"plasma": "Plasma", &"rail": "Railgun",
	&"rocket": "Rocket", &"grenade": "Grenade",
}
## Source-default full names for the held-weapon caption (weapon.<id>.name; display_name otherwise).
const FULL_NAMES: Dictionary = {
	&"chainsword": "Rift-Toothed Chainblade", &"axe": "Tactical Axe", &"chainsaw": "Chainsaw", &"bolter": "Iron Oath Heavy Rifle",
	&"glock17": "Glock 17", &"revolver": "Revolver .357", &"mp133": "Pump Shotgun", &"dbs": "Double-Barrel Shotgun",
	&"ak74n": "AK-74N", &"chaingun": "Chaingun", &"plasma": "Plasma Rifle", &"rail": "Railgun",
	&"rocket": "Rocket Launcher", &"grenade": "Grenade Launcher",
}

var player: FpsPlayer
var objective: ObjectiveState
var _armor_flash: float = 0.0
var _last_armor: float = -1.0

var _objective_label: Label
var _objective_track: ColorRect
var _objective_fill: ColorRect
## D-40: second objective bar (M3 terminal durability), red, under the progress bar.
var _secondary_track: ColorRect
var _secondary_fill: ColorRect
var _armor_label: Label
var _armor_fill: ColorRect
var _health_label: Label
var _health_fill: ColorRect
var _ammo_label: Label
var _weapon_label: Label
var _hint_label: Label
## D-39 weapon list above the ammo block: one row per occupied slot (short names + slot key).
var _weapon_list: VBoxContainer
## Owned ids + held id the list was last built for; rebuilt only when this changes.
var _weapon_list_key: String = ""
## D-40 M2: held key icons under the objective line (reads GameState.keys on keys_changed).
var _key_row: HBoxContainer
## D-40b: stage badge left of the armour bar and the zeal gauge under it.
var _tier_badge: Control
var _zeal_bar: Control
var _hit_marker: Control
## D47-FEEL: "连杀 ×N" callout every ten kills (2 s fade; existing label/theme, no new texture).
var _streak_label: Label
var _streak_tween: Tween
var _streak_count: int = 0
## D47-FEEL: V2-only kill feel (hit-stop, kicks, cues, final slow motion, extra gore).
var _feel_director: Node
## D40-AIMREAD crosshair aim read (red on a live enemy, restores the classic crosshair when hidden).
var _crosshair_tint: Node
## D40-RANGE: the training room's current-step control line ("" = show the full line). Kept as
## raw state so a language change (D40-WEBFIX) can rerender the line in place.
var _hint_override: String = ""
var _field_mode: bool = false
var _gauges: Array[Control] = []
var _enclosures: Dictionary[Panel, StyleBox] = {}
var _gauge_settings: Node
var _keeper: Control
var _quest_tab: Button
# The log tab is wider than the station mark. Centre the words between
# their inner edges while keeping the same total width and touch area.
const QUEST_MARK_GUTTER: float = 50.0
const QUEST_LOG_GUTTER: float = 64.0
var _field_blade: bool = false
var _field_insets: Vector4 = Vector4.ZERO
var _mag_ticks: int = 0
var _mag_fill: int = 0
var _mag_live: float = 0.0
var _mag_rounds: int = 0
var _mag_reserve: int = 0
var _mag_tint: Color = Color.WHITE
const FIELD_BRASS := Color("ffd498")
const FIELD_ALERT := Color("ff8967")
const FIELD_RESERVE := Color("c8cdce")
## D43-UI: the five HUD zones get backdrop panels and a responsive band layout, so the
## objective / vitals / ammo / weapon list stay readable on dark or bright frames and never
## collide at 1280x720 or the 844x390 phone-landscape size.
var _objective_box: VBoxContainer
var _vitals_box: VBoxContainer
var _ammo_box: VBoxContainer
var _objective_zone: Panel
var _vitals_zone: Panel
var _ammo_zone: Panel
var _weapon_zone: Panel
const HINT_BAND := 64.0
const VITALS_BAND := 72.0
const WEAPON_LIST_TALL := 140.0
const WEAPON_LIST_SHORT := 120.0


func _ready() -> void:
	# D-38: tutorial overlays find the HUD through this group (region_rect for highlight boxes).
	add_to_group(&"v2_hud")
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	resized.connect(_apply_layout)
	_apply_layout()
	_hit_marker = V2HitMarkerScene.instantiate() as Control
	add_child(_hit_marker)
	_crosshair_tint = (load("res://game/v2/hud/v2_crosshair_tint.gd") as Script).new() as Node
	_crosshair_tint.name = "CrosshairTint"
	add_child(_crosshair_tint)
	add_child((load("res://game/v2/hud/defence_hints.gd") as Script).new() as Node)
	# D47-FEEL: the V2-only kill-feel node lives under the V2 HUD. It reads CombatEvents only;
	# classic M1 never sees it because this HUD is hidden outside V2 missions.
	_feel_director = (load("res://game/feedback/v2_feel_director.gd") as Script).new() as Node
	_feel_director.name = "V2FeelDirector"
	add_child(_feel_director)
	GameState.keys_changed.connect(_refresh_keys)
	_refresh_keys()
	# D40-WEBFIX: Web receives the host language after startup; rerender write-once text in place.
	i18n.language_changed.connect(_on_language_changed)
	visible = false


func _exit_tree() -> void:
	if i18n.language_changed.is_connected(_on_language_changed):
		i18n.language_changed.disconnect(_on_language_changed)


## Text built once in _build() / _refresh_keys(); per-frame labels (vitals, weapon, objective)
## and the weapon list (keyed by language) refresh themselves.
func _on_language_changed() -> void:
	_apply_control_hint()
	_refresh_keys()
	if streak_visible():
		_refresh_streak()


func _build() -> void:
	# D43-UI: zones are added before their content so the dark glass reads as a backdrop.
	_objective_zone = _zone()
	_objective_zone.name = "ObjectiveZone"
	_vitals_zone = _zone()
	_vitals_zone.name = "VitalsZone"
	_ammo_zone = _zone()
	_ammo_zone.name = "AmmoZone"
	_weapon_zone = _zone()
	_weapon_zone.name = "WeaponZone"
	# Top centre: objective line + progress bar.
	var top := VBoxContainer.new()
	top.name = "ObjectiveBox"
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 6)
	add_child(top)
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.offset_left = -260.0
	top.offset_right = 260.0
	top.offset_top = 22.0
	top.offset_bottom = 74.0
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_objective_box = top
	top.minimum_size_changed.connect(_fit_field_objective)
	_objective_label = UiKit.label(top, "", "HudObjective", HORIZONTAL_ALIGNMENT_CENTER)
	_objective_label.name = "ObjectiveText"
	_objective_label.add_theme_color_override("font_color", TEXT_COLOR)
	_objective_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_objective_label.add_theme_constant_override("outline_size", 6)
	_objective_track = _bar(top, Vector2(240, 8), Color(0.1, 0.12, 0.14, 0.8))
	_objective_track.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_objective_fill = _fill(_objective_track, ARMOR_COLOR)
	_secondary_track = _bar(top, Vector2(240, 6), Color(0.1, 0.12, 0.14, 0.8))
	_secondary_track.name = "SecondaryBar"
	_secondary_track.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_secondary_track.visible = false
	_secondary_fill = _fill(_secondary_track, Color(0.95, 0.32, 0.22))
	_key_row = HBoxContainer.new()
	_key_row.name = "KeyRow"
	_key_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_key_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_key_row.add_theme_constant_override("separation", 14)
	top.add_child(_key_row)
	# D47-FEEL: streak callout under the objective line, in the existing Display type role.
	_streak_label = UiKit.label(self, "", "Display", HORIZONTAL_ALIGNMENT_CENTER)
	_streak_label.name = "StreakLabel"
	_streak_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_streak_label.offset_left = -280.0
	_streak_label.offset_right = 280.0
	_streak_label.offset_top = 92.0
	_streak_label.offset_bottom = 164.0
	_streak_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_streak_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	_streak_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_streak_label.add_theme_constant_override("outline_size", 8)
	_streak_label.visible = false
	# Bottom left: armour and health.
	var left := VBoxContainer.new()
	left.name = "Vitals"
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_constant_override("separation", 8)
	add_child(left)
	_vitals_box = left
	left.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	left.offset_left = 28.0
	left.offset_right = 328.0
	left.offset_top = -136.0
	left.offset_bottom = -64.0
	left.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var armor_row := _vital_row(left, i18n.text("v2.hud.armor", "Armour", {}), ARMOR_COLOR)
	_armor_label = armor_row[0]
	_armor_fill = armor_row[1]
	# D-40b: badge between the armour caption and its bar; zeal gauge right under the bar.
	var armor_track := _armor_fill.get_parent() as Control
	_tier_badge = ArmorTierBadgeScene.instantiate() as Control
	armor_track.get_parent().add_child(_tier_badge)
	armor_track.get_parent().move_child(_tier_badge, armor_track.get_index())
	_zeal_bar = ZealBarScene.instantiate() as Control
	_zeal_bar.visible = false
	left.add_child(_zeal_bar)
	var health_row := _vital_row(left, i18n.text("v2.hud.health", "Health", {}), HEALTH_COLOR)
	_health_label = health_row[0]
	_health_fill = health_row[1]
	# Keep the health bar aligned with the armour bar after the badge.
	var health_track := _health_fill.get_parent() as Control
	var badge_gap := Control.new()
	badge_gap.name = "BadgeGap"
	badge_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_gap.custom_minimum_size = Vector2(_tier_badge.custom_minimum_size.x, 0.0)
	health_track.get_parent().add_child(badge_gap)
	health_track.get_parent().move_child(badge_gap, health_track.get_index())
	# Bottom right: ammo.
	var right := VBoxContainer.new()
	right.name = "Ammo"
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.alignment = BoxContainer.ALIGNMENT_END
	add_child(right)
	_ammo_box = right
	right.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	right.offset_left = -300.0
	right.offset_right = -30.0
	right.offset_top = -110.0
	right.offset_bottom = -24.0
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_weapon_label = UiKit.label(right, "", "HudCaption", HORIZONTAL_ALIGNMENT_RIGHT)
	_weapon_label.add_theme_color_override("font_color", MUTED_COLOR)
	_ammo_label = UiKit.label(right, "", "HudHero", HORIZONTAL_ALIGNMENT_RIGHT)
	_ammo_label.name = "AmmoText"
	_ammo_label.add_theme_color_override("font_color", TEXT_COLOR)
	_ammo_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_ammo_label.add_theme_constant_override("outline_size", 6)
	_ammo_label.draw.connect(_draw_field_magazine)
	# D-39: owned weapons above the ammo block (slot key + name, held weapon highlighted).
	_weapon_list = VBoxContainer.new()
	_weapon_list.name = "WeaponList"
	_weapon_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_list.alignment = BoxContainer.ALIGNMENT_END
	_weapon_list.add_theme_constant_override("separation", 2)
	add_child(_weapon_list)
	_weapon_list.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_list.offset_left = -420.0
	_weapon_list.offset_right = -30.0
	_weapon_list.offset_top = -280.0
	_weapon_list.offset_bottom = -118.0
	_weapon_list.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_weapon_list.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# Bottom centre: control hint line (teaching ledger: LMB fire, R reload, F chainsword, E use).
	_hint_label = UiKit.label(self, "", "HudCaption", HORIZONTAL_ALIGNMENT_CENTER)
	_hint_label.name = "ControlsHint"
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.offset_left = -390.0
	_hint_label.offset_right = 390.0
	_hint_label.offset_top = -56.0
	_hint_label.offset_bottom = -8.0
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	# The desktop legend is one long line: wrap it instead of letting it draw past the viewport,
	# and hide it entirely on short (phone landscape) viewports where touch buttons replace it.
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.max_lines_visible = 2
	_hint_label.add_theme_color_override("font_color", Color(0.87, 0.9, 0.93, 0.92))
	_hint_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hint_label.add_theme_constant_override("outline_size", 4)
	_apply_control_hint()


## D43-UI one HUD zone backdrop. Top-left anchors with absolute rects measured from the content,
## so the glass always covers a container that grew past its authored offsets.
func _zone() -> Panel:
	var zone := UiKit.hud_zone(self)
	zone.set_anchors_preset(Control.PRESET_TOP_LEFT)
	return zone


## D43-UI band layout. The HUD is anchored, not scaled: objective top centre, vitals bottom left,
## ammo bottom right, weapon list above ammo, keyboard legend along the bottom edge. 844x390 uses
## the project's canvas_items + expand stretch (a 1558x720 canvas), so these authored bands already
## fit; a genuinely short (<520 logical) canvas gets the compact bands instead (legend hidden,
## vitals/ammo drop into the freed strip). d43_ui_check gates all rects in physical pixels too.
func set_field_insets(insets: Vector4) -> void:
	_field_insets = insets
	if _field_mode:
		_apply_layout()


func _fit_field_objective() -> void:
	if _field_mode:
		# A wrapped line can shrink again after rotation or an objective change.
		_objective_box.offset_bottom = _objective_box.offset_top + _objective_box.get_combined_minimum_size().y


# Install only in the campaign. The shared HUD keeps its original controls
# and data bindings, including the exact rects used by the loss effects.
func _fit_gauges(on: bool) -> void:
	if on and _gauges.is_empty():
		_gauge_settings = get_node_or_null(^"../../GameSettings")
		_armor_label.draw.connect(_vital_crest.bind(_armor_label, 0))
		_health_label.draw.connect(_vital_crest.bind(_health_label, 1))
		for zone: Panel in [_objective_zone, _vitals_zone, _ammo_zone]:
			_enclosures[zone] = zone.get_theme_stylebox(&"panel")
		var bars: Array[ColorRect] = [_health_fill, _armor_fill, _objective_fill, _secondary_fill]
		for role: int in bars.size():
			var meter: Control = METER_SCENE.instantiate()
			bars[role].get_parent().add_child(meter)
			meter.configure(role)
			_gauges.append(meter)
	if _gauges.is_empty():
		return
	for zone: Panel in _enclosures:
		var skin: StyleBox = DISPATCH_FRAME if zone == _objective_zone else GAUGE_FRAME
		zone.add_theme_stylebox_override(&"panel", skin if on else _enclosures[zone])
		zone.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if on else TEXTURE_FILTER_PARENT_NODE
	for meter: Control in _gauges:
		var track: ColorRect = meter.get_parent()
		track.self_modulate.a = 0.0 if on else 1.0
		track.get_child(0).self_modulate.a = 0.0 if on else 1.0
		meter.visible = on
		meter.reset()
	for label: Label in [_armor_label, _health_label, _weapon_label, _ammo_label, _objective_label, _streak_label]:
		if on:
			label.add_theme_font_override(&"font", PLATE_FONT)
		else:
			label.remove_theme_font_override(&"font")
	for label: Label in [_armor_label, _health_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if on else HORIZONTAL_ALIGNMENT_LEFT
		label.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if on else TEXTURE_FILTER_PARENT_NODE
		label.queue_redraw()
	_armor_label.add_theme_color_override("font_color", Color("e4f6ff") if on else TEXT_COLOR)
	_health_label.add_theme_color_override("font_color", Color("fff3d5") if on else TEXT_COLOR)
	_objective_label.add_theme_color_override("font_color", Color("fff0d5") if on else TEXT_COLOR)
	if on:
		_streak_label.add_theme_font_size_override("font_size", 31)
		_streak_label.add_theme_color_override("font_color", FIELD_BRASS)
	else:
		_streak_label.remove_theme_font_size_override("font_size")
		_streak_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	_vitals_box.add_theme_constant_override("separation", -6 if on else 8)


func _vital_crest(label: Label, slot: int) -> void:
	if _field_mode:
		Meter.emblem(label, slot, Vector2(19.0, label.size.y * 0.5), 32.0, Color.WHITE)


func _refresh_gauges() -> void:
	var quiet: bool = _gauge_settings != null and (
			not _gauge_settings.impact_detail or _gauge_settings.flash_strength <= 0.0
	)
	_gauges[Meter.Kind.LIFE].sample(_health_fill.anchor_right, quiet)
	_gauges[Meter.Kind.PLATE].sample(_armor_fill.anchor_right, quiet)
	_gauges[Meter.Kind.ROUTE].sample(_objective_fill.anchor_right, true)
	if _secondary_track.visible:
		_gauges[Meter.Kind.CAR].sample(_secondary_fill.anchor_right, quiet)
	elif _gauges[Meter.Kind.CAR].ratio >= 0.0:
		_gauges[Meter.Kind.CAR].reset()


func set_field_mode(on: bool) -> void:
	if on or _field_mode:
		if _streak_tween != null and _streak_tween.is_valid():
			_streak_tween.kill()
		_streak_count = 0
		_hide_streak()
		_hit_marker.call(&"dismiss")
	_field_mode = on
	if on and _keeper == null:
		_keeper = preload("res://game/greyline/dials/KeeperBar.tscn").instantiate()
		add_child(_keeper)
		_keeper.visibility_changed.connect(_place_weapon_list)
	if _keeper != null:
		_keeper.set_field(on)
	if on and _quest_tab == null:
		# Last on HudLayer so touches on the objective reach it before free look.
		_quest_tab = preload("res://game/seven/quest/QuestTab.tscn").instantiate()
		get_parent().add_child(_quest_tab)
		_quest_tab.bind(self, _objective_zone)
	if _quest_tab != null:
		_quest_tab.set_field(on)
	_field_blade = false
	_tier_badge.set_field(on)
	# Keep the exact value for shaping, layout and accessibility. Only the
	# field readout prints the two counts in different sizes on one baseline.
	_ammo_label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING if on else TextServer.VC_CHARS_BEFORE_SHAPING
	_ammo_label.visible_characters = 0 if on else -1
	_ammo_label.remove_theme_font_size_override("font_size")
	_weapon_list.visible = not on
	_weapon_zone.visible = not on
	_mag_ticks = 0
	_ammo_label.queue_redraw()
	if on:
		_ammo_box.add_theme_constant_override("separation", -9)
		_objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		_ammo_box.remove_theme_constant_override("separation")
		_objective_label.remove_theme_font_size_override("font_size")
		_objective_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	for caption: Label in [_armor_label, _health_label, _weapon_label]:
		if on:
			caption.add_theme_font_size_override("font_size", 22 if caption == _weapon_label else 27)
		else:
			caption.remove_theme_font_size_override("font_size")
	for label: Label in [_armor_label, _health_label]:
		label.custom_minimum_size.x = 94.0 if on else 104.0
		label.get_parent().add_theme_constant_override("separation", 6 if on else 10)
	for fill: ColorRect in [_armor_fill, _health_fill]:
		var bar: Control = fill.get_parent()
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL if on else Control.SIZE_FILL
		bar.custom_minimum_size = Vector2(140.0, 19.0 if fill == _armor_fill else 22.0) if on else Vector2(170, 12)
	_fit_gauges(on)
	_weapon_label.add_theme_color_override("font_color", FIELD_BRASS if on else MUTED_COLOR)
	_ammo_label.add_theme_color_override("font_color", TEXT_COLOR)
	_apply_layout()


func _apply_layout() -> void:
	if _objective_box == null or _vitals_box == null or _ammo_box == null or _hint_label == null:
		return
	var compact := size.y < 520.0
	var margin := 12.0 if compact else 18.0
	# In the field the instruction fits between the two boxes. Sharing
	# the bottom band leaves room above the armour for a full retreat.
	var band: float = 20.0 if compact or _field_mode else HINT_BAND
	var vitals_w := 292.0 if compact else 312.0
	var ammo_w := 274.0 if compact else 300.0
	if _field_mode:
		margin = 30.0 if compact else 33.0
		vitals_w = 278.0 if compact else 293.0
		ammo_w = 264.0 if compact else 280.0
	_hint_label.visible = not compact and not _field_mode
	_vitals_box.offset_left = margin
	_vitals_box.offset_right = margin + vitals_w
	_vitals_box.offset_top = -(band + VITALS_BAND)
	_vitals_box.offset_bottom = -band
	_ammo_box.offset_left = -(margin + ammo_w)
	_ammo_box.offset_right = -margin
	_ammo_box.offset_top = -(band + VITALS_BAND)
	_ammo_box.offset_bottom = -band
	var weapon_w := clampf(_weapon_list.get_combined_minimum_size().x, 190.0, ammo_w + 100.0)
	_weapon_list.offset_left = -(margin + weapon_w)
	_weapon_list.offset_right = -margin
	# Objective: keep it inside the top band and inside the viewport on both reference sizes.
	_objective_box.offset_left = -260.0 if not compact else -240.0
	_objective_box.offset_right = 260.0 if not compact else 240.0
	_objective_box.offset_top = 16.0
	# Grow with the content (key chips add a row); the zone follows the measured rect.
	_objective_box.offset_bottom = 16.0
	if _field_mode:
		# Reserve mirrored notice margins before wrapping long objective translations.
		var half: float = clampf(size.x * 0.5 - 324.0 - maxf(_field_insets.x, _field_insets.z), 176.0, 270.0)
		_objective_box.offset_left = -half + QUEST_MARK_GUTTER
		_objective_box.offset_right = half - QUEST_LOG_GUTTER
		_objective_label.add_theme_font_size_override("font_size", 22 if half < 260.0 else 24)
		_objective_box.position.y += _field_insets.y
		_ammo_box.position.x -= _field_insets.z
		_vitals_box.position.x += _field_insets.x
		_ammo_box.position.y -= _field_insets.w
		_vitals_box.position.y -= _field_insets.w
	_place_weapon_list()


func _control_line() -> String:
	return i18n.text("v2.hud.controls3", "LMB fire · R reload · F Rift-Toothed Chainblade/execute · Q block (tap on blue to parry) · Space dodge (red) · 1–6 weapons · E interact", {})


func _apply_control_hint() -> void:
	if _hint_label != null:
		_hint_label.text = _hint_override if not _hint_override.is_empty() else _control_line()


func _vital_row(parent: Node, caption: String, color: Color) -> Array:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var label := UiKit.label(row, caption, "HudValue")
	label.custom_minimum_size.x = 104.0
	label.add_theme_color_override("font_color", TEXT_COLOR)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 5)
	var track := _bar(row, Vector2(170, 12), PANEL_COLOR)
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := _fill(track, color)
	return [label, fill]


func _bar(parent: Node, min_size: Vector2, color: Color) -> ColorRect:
	var track := ColorRect.new()
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.custom_minimum_size = min_size
	track.color = color
	parent.add_child(track)
	return track


func _fill(track: ColorRect, color: Color) -> ColorRect:
	var fill := ColorRect.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.color = color
	track.add_child(fill)
	fill.anchor_left = 0.0
	fill.anchor_top = 0.0
	fill.anchor_bottom = 1.0
	fill.anchor_right = 1.0
	fill.offset_left = 2.0
	fill.offset_top = 2.0
	fill.offset_right = -2.0
	fill.offset_bottom = -2.0
	return fill


func bind(new_player: FpsPlayer, new_objective: ObjectiveState) -> void:
	player = new_player
	objective = new_objective
	if _keeper != null:
		_keeper.dismiss()
	for meter: Control in _gauges:
		meter.reset()
	_tier_badge.call(&"bind", new_player)
	_zeal_bar.call(&"bind", new_player)
	_hit_marker.call(&"bind", new_player)
	var classic_hud := get_parent().get_node_or_null(^"Hud")
	if classic_hud != null and classic_hud.get(&"hit_marker") is CanvasItem:
		_hit_marker.call(&"set_classic", classic_hud.get(&"hit_marker"))
		var clear_hit: Callable = Callable(_hit_marker, &"dismiss")
		if classic_hud.has_signal(&"field_interrupted") and not classic_hud.is_connected(&"field_interrupted", clear_hit):
			classic_hud.connect(&"field_interrupted", clear_hit)
	var classic_crosshair: CanvasItem = classic_hud.get_node_or_null(^"Crosshair") as CanvasItem if classic_hud != null else null
	_crosshair_tint.call(&"bind", new_player, classic_crosshair)


## D-40b stage badge and zeal gauge nodes (checks).
func armor_tier_badge() -> Control:
	return _tier_badge


func zeal_bar() -> Control:
	return _zeal_bar


## D40-HUDHIT crosshair hit marker node (checks).
func hit_marker() -> Control:
	return _hit_marker


## D40-AIMREAD crosshair aim read node (checks, training ring): state &"" / &"enemy" / &"weak".
func crosshair_tint() -> Node:
	return _crosshair_tint


## True while the V2 crosshair is red/yellow (the weapon's ray rests on a live enemy).
func crosshair_on_enemy() -> bool:
	return _crosshair_tint != null and bool(_crosshair_tint.call(&"on_enemy"))


## D47-FEEL: kill-streak callout. Existing label + theme; a 2 s fade, then hidden.
func show_streak(count: int) -> void:
	if _streak_label == null:
		return
	_streak_count = count
	_refresh_streak()
	_streak_label.modulate.a = 1.0
	_streak_label.visible = true
	if _streak_tween != null and _streak_tween.is_valid():
		_streak_tween.kill()
	_streak_tween = create_tween()
	# The callout keeps its 2 s fade while hit-stop/slow motion runs.
	_streak_tween.set_ignore_time_scale(true)
	_streak_tween.tween_interval(0.45)
	_streak_tween.tween_property(_streak_label, "modulate:a", 0.0, 1.55)
	_streak_tween.tween_callback(_hide_streak)


func _refresh_streak() -> void:
	_streak_label.text = i18n.text("v2.hud.streak", "Streak ×{count}", {"count": _streak_count})


func _hide_streak() -> void:
	if _streak_label != null:
		_streak_label.visible = false


func streak_text() -> String:
	return _streak_label.text if _streak_label != null else ""


func streak_visible() -> bool:
	return _streak_label != null and _streak_label.visible


func streak_alpha() -> float:
	return _streak_label.modulate.a if _streak_label != null else 0.0


## D47-FEEL: the V2-only feel node (checks reach it here; gameplay never does).
func feel_director() -> Node:
	return _feel_director


## D40-RANGE: the training room shows only the current step's keys in the bottom control line;
## "" restores the full line. Only the training controller calls this (and resubmits the current
## step's text when the language changes).
func set_control_hint_override(text: String) -> void:
	_hint_override = text
	_apply_control_hint()


func _process(delta: float) -> void:
	if not visible or player == null:
		return
	_armor_flash = maxf(0.0, _armor_flash - delta)
	var armor_max := maxf(player.max_armor, 1.0)
	if _last_armor >= 0.0 and player.armor > _last_armor + 0.01:
		_armor_flash = 0.5
	_last_armor = player.armor
	var armour: String = i18n.text("v2.hud.armor_value", "Armour {value}", {"value": ceili(player.armor)})
	_armor_label.text = str(ceili(player.armor)) if _field_mode else armour
	_armor_label.accessibility_name = armour
	_armor_fill.anchor_right = clampf(player.armor / armor_max, 0.0, 1.0)
	_armor_fill.color = ARMOR_COLOR.lerp(Color.WHITE, _armor_flash / 0.5)
	var health_max := maxf(player.balance.max_health, 1.0)
	var life: String = i18n.text("v2.hud.health_value", "Health {value}", {"value": ceili(player.health)})
	_health_label.text = str(ceili(player.health)) if _field_mode else life
	_health_label.accessibility_name = life
	_health_fill.anchor_right = clampf(player.health / health_max, 0.0, 1.0)
	var weapons := player.weapons
	var gun: WeaponData = weapons.current if weapons.current != null and weapons.current.kind == WeaponData.Kind.FIREARM else weapons.last_firearm()
	if gun != null:
		var mag: int = int(weapons.magazine.get(gun.id, 0))
		var reserve: int = weapons.reserve_for(gun.caliber)
		var blade: bool = _field_mode and weapons.current != null and weapons.current.kind == WeaponData.Kind.MELEE
		if blade != _field_blade:
			_field_blade = blade
			_ammo_label.visible_characters = -1 if blade else 0
			if blade:
				_ammo_label.add_theme_font_size_override("font_size", 30)
			else:
				_ammo_label.remove_theme_font_size_override("font_size")
		_ammo_label.text = i18n.text("field.armor_on_kill", "Armour on kill", {}) if blade else "%d / %d" % [mag, reserve]
		var reload_text := i18n.text("v2.hud.reloading", " · reloading", {}) if weapons.reloading else ""
		# D-39: the held weapon's own name (melee weapons show their name; ammo stays on the gun).
		var shown: WeaponData = weapons.current if weapons.current != null else gun
		var caption: String
		if _field_mode:
			caption = field_caption(shown, weapons.reloading)
			_update_field_magazine(weapons, shown, mag, reserve)
		else:
			caption = weapon_name(shown)
		_weapon_label.text = caption + reload_text
	if not _field_mode:
		_refresh_weapon_list(weapons)
	_place_weapon_list()
	if objective != null:
		_objective_label.text = objective.text
		var progress: float = objective.progress
		_objective_track.visible = progress >= 0.0
		_objective_fill.anchor_right = clampf(progress, 0.0, 1.0)
		_objective_fill.color = Color(1.0, 0.3, 0.2) if objective.step_id == &"v2_return" else ARMOR_COLOR
		var secondary: float = objective.secondary_progress
		_secondary_track.visible = secondary >= 0.0
		_secondary_fill.anchor_right = clampf(secondary, 0.0, 1.0)
	if _field_mode:
		_refresh_gauges()


## A glanceable count to the left of the exact readout. During reload the same
## area shows a continuous fill instead of implying that rounds have arrived.
func _update_field_magazine(weapons: WeaponSystem, shown: WeaponData, rounds: int, reserve: int) -> void:
	# Match the reload offer on sidearms that can hold an extra round.
	var capacity: int = maxi(1, shown.magazine_size + int(shown.chamber))
	var ticks: int = mini(capacity, 8) if shown.kind == WeaponData.Kind.FIREARM else 0
	var live: float = clampf(float(rounds * ticks) / capacity, 0.0, float(ticks))
	var fill: int = ceili(live)
	var tint: Color = FIELD_ALERT if rounds * 4 <= shown.magazine_size else FIELD_BRASS
	if weapons.reloading:
		ticks = -1
		fill = clampi(roundi(100.0 * (1.0 - weapons.reload_left / maxf(0.01, weapons._reload_total))), 0, 100)
		tint = ARMOR_COLOR
	elif ticks == 0:
		tint = FIELD_BRASS
	if _mag_ticks == ticks and _mag_fill == fill and _mag_tint == tint and _mag_rounds == rounds \
			and _mag_reserve == reserve and is_equal_approx(_mag_live, live):
		return
	if (_mag_ticks < 0) != (ticks < 0):
		_weapon_label.add_theme_color_override("font_color", ARMOR_COLOR if weapons.reloading else FIELD_BRASS)
	_mag_rounds = rounds
	_mag_reserve = reserve
	_mag_live = live
	_mag_ticks = ticks
	_mag_fill = fill
	_mag_tint = tint
	_ammo_label.queue_redraw()


func _draw_rounds(font: Font, px: int) -> float:
	var count: String = str(_mag_rounds)
	var tail: String = "/ " + str(_mag_reserve)
	var hero: int = roundi(1.10 * px)
	var small: int = roundi(0.80 * px)
	var stock_width: float = font.get_string_size(tail, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	var live_width: float = font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, hero).x
	var baseline: float = _ammo_label.size.y * 0.5 + hero * 0.36
	var stock := Vector2(_ammo_label.size.x - stock_width, baseline)
	var live := stock - Vector2(live_width + 9.0, 0.0)
	var screen: Transform2D = _ammo_label.get_viewport_transform() * _ammo_label.get_global_transform()
	stock = screen.affine_inverse() * (screen * stock).round()
	live = screen.affine_inverse() * (screen * live).round()
	var color: Color = FIELD_ALERT if _mag_tint == FIELD_ALERT else TEXT_COLOR
	var edge: Color = _ammo_label.get_theme_color("font_outline_color")
	_ammo_label.draw_string_outline(font, live, count, HORIZONTAL_ALIGNMENT_LEFT, -1, hero, 4, edge)
	_ammo_label.draw_string_outline(font, stock, tail, HORIZONTAL_ALIGNMENT_LEFT, -1, small, 3, edge)
	_ammo_label.draw_string(font, live, count, HORIZONTAL_ALIGNMENT_LEFT, -1, hero, color)
	_ammo_label.draw_string(font, stock, tail, HORIZONTAL_ALIGNMENT_LEFT, -1, small, FIELD_RESERVE)
	return live.x


func _draw_field_magazine() -> void:
	if not _field_mode:
		return
	var font: Font = _ammo_label.get_theme_font("font")
	var px: int = _ammo_label.get_theme_font_size("font_size")
	if _field_blade:
		# The same crest marks the armour restored on a kill. Reserve its
		# actual width plus the gap, including the longer English line.
		var occupied: float = font.get_string_size(_ammo_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if _ammo_label.size.x - occupied >= 48.0:
			_vital_crest(_ammo_label, 0)
		return
	if _mag_ticks == 0:
		return
	var width: float = minf(96.0, _draw_rounds(font, px) - 24.0)
	if width < 48.0:
		return
	var y: float = roundf(_ammo_label.size.y * 0.53)
	if _mag_ticks < 0:
		var track := Rect2(3, y - 4, width, 8)
		_ammo_label.draw_rect(track, Color(_mag_tint, 0.22))
		track.size.x *= _mag_fill * 0.01
		_ammo_label.draw_rect(track, _mag_tint)
		return
	var stride: float = minf(18.0, width / _mag_ticks)
	for i in _mag_ticks:
		var x: float = 4.0 + stride * (i + 0.5)
		var foot := Vector2(x - 2, y + 10)
		var tip := Vector2(x + 2, y - 10)
		# Drain the last cell from its tip. The 24-round rifle loses one
		# third of a mark per shot, while a five-round rifle loses one mark.
		var fraction: float = clampf(_mag_live - i, 0.0, 1.0)
		if fraction < 1.0:
			_ammo_label.draw_line(foot, tip, Color(_mag_tint, 0.22), stride * 0.62, true)
		if i < _mag_fill:
			_ammo_label.draw_line(foot, foot.lerp(tip, fraction), _mag_tint, stride * 0.62, true)


func armor_text() -> String:
	return _armor_label.text if _armor_label != null else ""


func health_text() -> String:
	return _health_label.text if _health_label != null else ""


func ammo_text() -> String:
	return _ammo_label.text if _ammo_label != null else ""


## Held weapon caption above the ammo count (D-39: the weapon's own name).
func weapon_text() -> String:
	return _weapon_label.text if _weapon_label != null else ""


func objective_text() -> String:
	return _objective_label.text if _objective_label != null else ""


## A secondary marker can yield only to the current, visible reading.
func shows_objective(source: ObjectiveState) -> bool:
	return (
		source != null and source == objective
		and _objective_zone.is_visible_in_tree() and _objective_label.is_visible_in_tree()
		and not source.text.is_empty() and _objective_label.text == source.text
	)


func shows_objective_progress(source: ObjectiveState) -> bool:
	return (
		shows_objective(source) and source.progress >= 0.0 and _objective_fill.is_visible_in_tree()
		and is_equal_approx(_objective_fill.anchor_right, source.progress)
	)


## D-40 M2: one coloured key chip + label per held key (blue before red); hidden when none.
func _refresh_keys() -> void:
	if _key_row == null:
		return
	for child in _key_row.get_children():
		_key_row.remove_child(child)
		child.queue_free()
	for color in [&"blue", &"red"]:
		if not GameState.has_key(color):
			continue
		var chip := HBoxContainer.new()
		chip.name = "Key_%s" % color
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_constant_override("separation", 6)
		var icon := ColorRect.new()
		icon.name = "Icon"
		icon.custom_minimum_size = Vector2(12, 18)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.color = Color(0.3, 0.55, 1.0) if color == &"blue" else Color(1.0, 0.22, 0.16)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.add_child(icon)
		var text := i18n.text("v2.hud.key_blue", "Blue key", {}) if color == &"blue" else i18n.text("v2.hud.key_red", "Red key", {})
		var label := UiKit.label(chip, text, "HudCaption")
		label.add_theme_color_override("font_color", TEXT_COLOR)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		label.add_theme_constant_override("outline_size", 4)
		_key_row.add_child(chip)
	_key_row.visible = _key_row.get_child_count() > 0


## Held key ids shown in the key row, in display order (checks).
func key_row_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	if _key_row == null:
		return ids
	for child in _key_row.get_children():
		if not child.is_queued_for_deletion():
			ids.append(StringName(String(child.name).trim_prefix("Key_")))
	return ids


## The notice and readout share the same names throughout both railway chapters.
static func field_caption(data: WeaponData, compact: bool = false) -> String:
	if data == null:
		return ""
	if data.sniper_scope:
		return i18n.text("field.sniper", "Far Beacon", {})
	match data.id:
		&"bolter":
			return i18n.text("field.last_light", "Last Light", {})
		&"chainsword":
			return i18n.text("field.cutter", "Track Cutter", {})
		&"glock17":
			return i18n.text("field.night_pass", "Night Pass", {})
		&"ak74n":
			return i18n.text("field.swap.ak74n", "Rivet", {})
	return weapon_short_name(data) if compact else weapon_name(data)


## Localized weapon name (weapon.<id>.name; WeaponData.display_name is the source default).
static func weapon_name(data: WeaponData) -> String:
	if data == null:
		return ""
	return i18n.text("weapon.%s.name" % String(data.id), String(FULL_NAMES.get(data.id, data.display_name)), {})


## Localized short name for the weapon list (weapon.<id>.short).
static func weapon_short_name(data: WeaponData) -> String:
	if data == null:
		return ""
	return i18n.text("weapon.%s.short" % String(data.id), String(SHORT_NAMES.get(data.id, data.display_name)), {})


## Weapon ids shown in the weapon list, in reading order (slot rows top to bottom), and the
## highlighted (held) weapon id (checks and the D-38 tutorial overlay).
func weapon_list_entries() -> Array[String]:
	var result: Array[String] = []
	if _weapon_list == null:
		return result
	for row in _weapon_list.get_children():
		for item in row.find_children("*", "Label", true, false):
			if item.has_meta(&"weapon_id"):
				result.append(String(item.get_meta(&"weapon_id")))
	return result


func weapon_list_selected() -> String:
	if _weapon_list == null:
		return ""
	for row in _weapon_list.get_children():
		for item in row.find_children("*", "Label", true, false):
			if bool(item.get_meta(&"selected", false)):
				return String(item.get_meta(&"weapon_id", &""))
	return ""


func _refresh_weapon_list(weapons: WeaponSystem) -> void:
	if _weapon_list == null:
		return
	var held_id: String = String(weapons.current.id) if weapons.current != null else ""
	var key := held_id + "|" + i18n.language()
	for data in weapons.owned:
		key += ":" + String(data.id)
	if key == _weapon_list_key:
		return
	_weapon_list_key = key
	for child in _weapon_list.get_children():
		_weapon_list.remove_child(child)
		child.queue_free()
	# owned is sorted by slot, then rank: group it into one row per slot (Doom-style shared keys).
	var slots: Array[int] = []
	for data in weapons.owned:
		if not slots.has(data.slot):
			slots.append(data.slot)
	for slot in slots:
		var in_slot := weapons.weapons_in_slot(slot)
		var row_selected := false
		for data in in_slot:
			row_selected = row_selected or String(data.id) == held_id
		var row := PanelContainer.new()
		row.name = "Slot%d" % slot
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = SELECTED_ROW_COLOR if row_selected else Color(0, 0, 0, 0)
		style.content_margin_left = 8.0
		style.content_margin_right = 8.0
		style.content_margin_top = 1.0
		style.content_margin_bottom = 1.0
		row.add_theme_stylebox_override("panel", style)
		row.size_flags_horizontal = Control.SIZE_SHRINK_END
		_weapon_list.add_child(row)
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.alignment = BoxContainer.ALIGNMENT_END
		line.add_theme_constant_override("separation", 12)
		row.add_child(line)
		var labels: Array[Label] = []
		for data in in_slot:
			var selected: bool = String(data.id) == held_id
			var name_label := UiKit.label(line, weapon_short_name(data), "HudCaption", HORIZONTAL_ALIGNMENT_RIGHT)
			name_label.set_meta(&"weapon_id", data.id)
			name_label.set_meta(&"selected", selected)
			name_label.add_theme_color_override("font_color", ARMOR_COLOR if selected else MUTED_COLOR)
			labels.append(name_label)
		var slot_label := UiKit.label(line, str(slot), "Caption", HORIZONTAL_ALIGNMENT_RIGHT)
		slot_label.custom_minimum_size.x = 14.0
		slot_label.add_theme_color_override("font_color", TEXT_COLOR if row_selected else MUTED_COLOR)
		labels.append(slot_label)
		for label: Label in labels:
			label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
			label.add_theme_constant_override("outline_size", 4)


## Keep the weapon list's bottom edge 6 px above the ammo block's real top: the ammo block grows
## upward past its anchors with the Hero font, so a fixed offset would overlap it.
func _place_weapon_list() -> void:
	var ammo := get_node_or_null("Ammo") as Control
	if ammo == null or _weapon_list == null:
		return
	var list_h := WEAPON_LIST_SHORT if size.y < 520.0 else WEAPON_LIST_TALL
	# Shrink the list to its real rows (2 weapons = one row, not a 140 px empty plate).
	var wanted := clampf(_weapon_list.get_combined_minimum_size().y, 40.0, list_h)
	var bottom := ammo.position.y - 6.0 - size.y
	if not is_equal_approx(_weapon_list.offset_bottom, bottom) or not is_equal_approx(_weapon_list.offset_top, bottom - wanted):
		_weapon_list.offset_bottom = bottom
		_weapon_list.offset_top = bottom - wanted
	_fit_zone(_objective_zone, _objective_box, 10.0)
	# The header grows with secondary bars, translation and screen cutouts.
	# Keep a live streak clear, and return to the normal anchor when it shrinks.
	if _streak_label != null:
		var line_top: float = 92.0
		if _field_mode and _objective_zone.visible:
			line_top = maxf(line_top, _objective_zone.get_rect().end.y + 6.0)
			if _keeper != null and _keeper.visible:
				_keeper.place_below(_objective_zone.get_rect().end.y)
				line_top = maxf(line_top, _keeper.get_rect().end.y + 6.0)
		if _field_mode:
			var streak_size: int = 23 if _keeper != null and _keeper.visible else 31
			if _streak_label.get_theme_font_size(&"font_size") != streak_size:
				_streak_label.add_theme_font_size_override(&"font_size", streak_size)
		if not is_equal_approx(line_top, _streak_label.offset_top):
			_streak_label.offset_top = line_top
			_streak_label.offset_bottom = line_top + 72.0
	_fit_zone(_vitals_zone, _vitals_box, 8.0)
	_fit_zone(_ammo_zone, _ammo_box, 8.0)
	_fit_zone(_weapon_zone, _weapon_list, 6.0)


## Wrap a zone glass around the measured rect of its content (containers may grow past the anchors).
func _fit_zone(zone: Panel, content: Control, pad: float) -> void:
	if zone == null or content == null:
		return
	var quest: bool = _field_mode and zone == _objective_zone
	zone.offset_left = content.position.x - pad - (QUEST_MARK_GUTTER if quest else 0.0)
	zone.offset_top = content.position.y - pad
	zone.offset_right = content.position.x + content.size.x + pad + (QUEST_LOG_GUTTER if quest else 0.0)
	zone.offset_bottom = content.position.y + content.size.y + pad


## Local field overlay follows the measured tracks across all safe areas.
func vital_track(plate: bool) -> Rect2:
	var fill: ColorRect = _armor_fill if plate else _health_fill
	if not is_instance_valid(fill) or not fill.is_visible_in_tree():
		return Rect2()
	return (fill.get_parent() as Control).get_global_rect()


## D-38 shared contract: screen rect of a HUD block for tutorial highlight boxes and arrows.
## Ids: &"armor", &"health", &"vitals", &"ammo", &"objective", &"controls", &"weapons" (D-39 weapon
## list). Returns an empty Rect2 for unknown or hidden blocks. Rects are in this control's canvas
## (HudLayer) coordinates and follow window resizes.
func region_rect(id: StringName) -> Rect2:
	var node: Control = null
	match id:
		&"armor":
			node = _armor_fill.get_parent().get_parent() as Control if _armor_fill != null else null
		&"health":
			node = _health_fill.get_parent().get_parent() as Control if _health_fill != null else null
		&"vitals":
			node = get_node_or_null("Vitals") as Control
		&"ammo":
			node = get_node_or_null("Ammo") as Control
		&"objective":
			node = get_node_or_null("ObjectiveBox") as Control
		&"controls":
			node = _hint_label
		&"weapons":
			node = get_node_or_null("WeaponList") as Control
	if node == null or not node.is_visible_in_tree():
		return Rect2()
	return node.get_global_rect()
