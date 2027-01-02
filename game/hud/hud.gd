extends Control
## HUD v2 for both chapters (design.md HUD 与特效 v2; target_01_hud_v2.png / target_02_hud_v2.png).
## Chapter 1: hanging badge portrait, serif readout strip, overclock battery + cooldown icons,
## line-art weapon list, push notices, hit marker and voice subtitles. Chapter 2: the same data in
## the bottom status bar (floor/score/health/badge/weapon list/keys/segmented battery). Both
## layouts are fixed in Hud.tscn; this script only binds data and switches visibility/palette.
## Presentation only: reads FpsPlayer / WeaponSystem / ObjectiveState / GameState and never writes
## gameplay state (the badge tap forwards the existing start_overclock entry).

## All HUD and post layers retire field-only contact cues at the same boundary.
signal field_interrupted

const UiKit = preload("res://ui/ui_kit.gd")
const Ink = preload("res://game/hud/visor/visor_ink.gd")
const Waypoint = preload("res://game/hud/visor/waypoint.gd")
const FieldBearing = preload("res://game/induction/field_bearing.gd")
const EchoCopy = preload("res://game/seven/lesson/echo_copy.gd")
const RouteTag = preload("res://game/greyline/wayfinding/route_tag.gd")

## Seconds a damage direction arc stays visible.
@export var damage_arc_time: float = 0.9
## Maximum badge sway in degrees at full movement and full camera feedback strength.
@export var badge_sway_degrees: float = 3.0

var player: FpsPlayer
var objective: ObjectiveState
var portrait_rules := PortraitState.new()
var _portraits: Dictionary = {}
var _overlays: Array[Texture2D] = []
var _expression: StringName = &""
var _damage_level: int = -1
var _arcs: Array[Dictionary] = []
var _heal_flash: float = 0.0
var _health_flash_left: float = 0.0
var _health_ratio: float = -1.0
var _health_trail_ratio: float = 1.0
var _health_trail_hold: float = 0.0
var _layout: int = 0
var _overclock_on: bool = false
var _glow_t: float = 0.0
var _camera_strength: float = 1.0
var _touch_mode: bool = false
var _bearing_clearance: float = INF
var _stick_clearance: float = INF
var _mobile_view: bool = false
var _safe_insets: Vector4 = Vector4.ZERO
var _motion_scale: float = 1.0
var _objective_pulse_left: float = 0.0
var _objective_pulse_count: int = 0
var _badge_bounce_cooldown: float = 0.0
var _was_on_floor: bool = true

@onready var objective_label: Label = %ObjectiveLabel
@onready var prompt_label: Label = %PromptLabel
@onready var readout_bar: Control = %ReadoutBar
@onready var readout_frame: PanelContainer = %Frame
@onready var readout_top_line: ColorRect = %TopLine
@onready var readout_health: Label = %HealthValue
@onready var readout_health_icon: TextureRect = %HeartIcon
@onready var readout_overclock: Label = %OverclockValue
@onready var readout_overclock_icon: TextureRect = %BoltIcon
@onready var health_fill: ColorRect = %HealthFill
@onready var health_trail: ColorRect = %HealthTrail
@onready var bar_health_fill: ColorRect = %BarHealthFill
@onready var bar_health_trail: ColorRect = %BarHealthTrail
@onready var battery: Control = %Battery
@onready var bar_battery: Control = %BarBattery
@onready var bar_battery_value: Label = %BarBatteryValue
@onready var battery_caption: Label = %BatteryCaption
@onready var melee_cooldown: Control = %MeleeCooldown
@onready var kick_cooldown: Control = %KickCooldown
@onready var occult_bar: Control = %OccultBar
@onready var arsenal_bar: Control = %ArsenalBar
@onready var arsenal_card: Control = %ArsenalCard
@onready var flow_screen: Control = %FlowScreen
@onready var weapon_list: Control = %WeaponList
@onready var bar_weapon_list: Control = %BarWeaponList
@onready var notice_card: PanelContainer = %NotificationCard
@onready var subtitle: Label = %Subtitle
@onready var hit_marker: Control = %HitMarker
@onready var reload_ring: Control = %ReloadRing
@onready var floating_hud: Control = %FloatingHud
@onready var status_bar: PanelContainer = %StatusBar
@onready var key_slots: Control = %KeySlots
@onready var badge: Control = %Badge
@onready var bar_badge: Control = %BarBadge
@onready var badge_glow: PanelContainer = %Glow
@onready var bar_badge_glow: PanelContainer = %BarGlow
@onready var badge_well: PanelContainer = %BadgeWell
@onready var portrait_panel: PanelContainer = %PortraitPanel
@onready var portrait_image: TextureRect = %PortraitImage
@onready var portrait_overlay: TextureRect = %PortraitOverlay
@onready var bar_portrait_panel: PanelContainer = %BarPortraitPanel
@onready var bar_portrait_image: TextureRect = %BarPortraitImage
@onready var bar_portrait_overlay: TextureRect = %BarPortraitOverlay
@onready var floor_value: Label = %FloorValue
@onready var score_value: Label = %ScoreValue
@onready var bar_health_value: Label = %BarHealthValue
@onready var bar_health_icon: TextureRect = %BarHealthIcon
@onready var floor_caption: Label = %FloorCaption
@onready var score_caption: Label = %ScoreCaption
@onready var health_caption: Label = %HealthCaption
@onready var key_red: TextureRect = %KeyRed
@onready var key_blue: TextureRect = %KeyBlue
@onready var bar_key_red: TextureRect = %BarKeyRed
@onready var bar_key_blue: TextureRect = %BarKeyBlue
@onready var objective_icon: HintIcon = %ObjectiveIcon
@onready var marker: Control = %ObjectiveMarker
@onready var edge_arrow: Control = %EdgeArrow
@onready var damage_layer: Control = %DamageLayer
@onready var rotate_hint: Control = %RotateHint
@onready var rotate_label: Label = %RotateLabel


func _ready() -> void:
	$Crosshair.draw.connect(_draw_field_reticle)
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_style_badge_card(portrait_panel)
	_style_badge_card(bar_portrait_panel)
	_style_badge_glow(badge_glow)
	_style_badge_glow(bar_badge_glow)
	_style_readout_bar()
	_style_notice_card()
	_style_status_bar()
	readout_health_icon.texture = UiKit.icon("heart", 24, Color("#f5f3f4"))
	readout_overclock_icon.texture = UiKit.icon("bolt", 24, Color("#f5f3f4"))
	GameText.language_changed.connect(_refresh_captions)
	_refresh_captions()
	badge.connect(&"activated", request_overclock)
	bar_badge.connect(&"activated", request_overclock)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	CombatEvents.player_died.connect(_interrupt_field.unbind(1))
	CombatEvents.player_healed.connect(_on_player_healed)
	CombatEvents.player_landed.connect(_on_player_landed)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.hit_landed.connect(_observe_melee)
	CombatEvents.execution_started.connect(_on_execution_started)
	CombatEvents.execution_finished.connect(_on_execution_finished)
	CombatEvents.secret_found.connect(_on_secret_found)
	CombatEvents.door_opened.connect(_on_door_opened)
	CombatEvents.pickup_collected.connect(_on_pickup)
	CombatEvents.weapon_fired.connect(_on_weapon_fired)
	CombatEvents.weapon_switched.connect(_on_weapon_switched)
	CombatEvents.reload_started.connect(_on_reload_started)
	CombatEvents.reload_step.connect(_on_reload_step)
	CombatEvents.reload_finished.connect(_on_reload_finished)
	CombatEvents.overclock_started.connect(func() -> void:
		_overclock_on = true
		_refresh_ammo()
		_refresh_overclock())
	CombatEvents.overclock_ended.connect(func() -> void:
		_overclock_on = false
		_refresh_ammo()
		_refresh_overclock())
	CombatEvents.level_started.connect(_on_level_started)
	GameState.notice_requested.connect(_on_notice)
	GameState.protagonist_changed.connect(func(_id: StringName) -> void: _load_portraits())
	GameState.keys_changed.connect(_refresh_keys)
	GameState.stats_changed.connect(_refresh_score)
	GameState.chapter_changed.connect(func(_c: int) -> void: apply_chapter_theme(GameState.chapter_theme))
	damage_layer.draw.connect(_draw_damage_arcs)
	visibility_changed.connect(_on_field_visibility)
	edge_arrow.draw.connect(_draw_edge_arrow)
	marker.draw.connect(_draw_marker)
	_load_portraits()
	prompt_label.visible = false
	notice_card.visible = false
	subtitle.call_deferred(&"find_voice")
	get_viewport().size_changed.connect(_update_rotate_hint)
	apply_chapter_theme(GameState.chapter_theme)
	_update_rotate_hint()


## Touch layout hook from TouchControls. Desktop touch previews keep the desktop HUD;
## compact/mobile is chosen from the viewport aspect, not the host OS.
func apply_touch_mode(enabled: bool, compact: bool, safe: Vector4 = Vector4.ZERO) -> void:
	_touch_mode = enabled
	arsenal_bar.call(&"set_touch_mode", enabled)
	_mobile_view = enabled and compact
	_safe_insets = safe if _mobile_view else Vector4.ZERO
	weapon_list.call(&"set_compact", _mobile_view)
	bar_weapon_list.call(&"set_compact", false)
	if _mobile_view:
		occult_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
		occult_bar.offset_left = 28.0 + safe.x
		occult_bar.offset_top = 214.0 + safe.y
		occult_bar.offset_right = 228.0 + safe.x
		occult_bar.offset_bottom = 262.0 + safe.y
		occult_bar.scale = Vector2.ONE * 0.88
		# Phone: a compact chip block in the free band right of the melee / kick strip and left of
		# the touch cluster; the swap button still cycles every weapon.
		arsenal_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
		arsenal_bar.offset_left = 236.0 + safe.x
		arsenal_bar.offset_top = 76.0 + safe.y
		arsenal_bar.offset_right = 236.0 + 6.0 * 31.0 + safe.x
		arsenal_bar.offset_bottom = 76.0 + 2.0 * 31.0 + 26.0 + safe.y
		arsenal_bar.call(&"set_layout", 27.0, 4.0, 6)
		weapon_list.call(&"apply_typography", 40, 22, 20)
		bar_weapon_list.call(&"apply_typography", 34, 20, 19)
	else:
		occult_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		occult_bar.offset_left = 46.0
		occult_bar.offset_top = -238.0
		occult_bar.offset_right = 246.0
		occult_bar.offset_bottom = -190.0
		occult_bar.scale = Vector2.ONE
		arsenal_bar.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		arsenal_bar.offset_left = -330.0
		arsenal_bar.offset_top = -340.0
		arsenal_bar.offset_right = -25.0
		arsenal_bar.offset_bottom = -210.0
		arsenal_bar.call(&"set_layout", 44.0, 6.0, 6)
		weapon_list.call(&"apply_typography", 32, 17, 16)
		bar_weapon_list.call(&"apply_typography", 30, 16, 15)
	notice_card.call(&"set_mobile", _mobile_view, _safe_insets.y, _safe_insets.z)
	reload_ring.set(&"radius", 19.0 if _mobile_view else 14.0)
	_style_reload_ring()
	_apply_touch_positions()
	_apply_mobile_typography(_mobile_view)
	_update_rotate_hint()


func touch_stick_block_rect() -> Rect2:
	if not _touch_mode or not _mobile_view:
		return Rect2()
	var objective_rect := (objective_label as Control).get_global_rect()
	var utility_rect := (get_node("%Utility") as Control).get_global_rect()
	return objective_rect.merge(utility_rect).grow(6.0)


## The short-canvas tutorial card owns the top-left band; the utility strip waits until it closes.
func set_compact_teaching(active: bool) -> void:
	var utility := get_node_or_null("%Utility") as Control
	if utility != null:
		utility.visible = not active


func is_touch_mode() -> bool:
	return _touch_mode


func _apply_touch_positions() -> void:
	var safe := _safe_insets
	if _mobile_view:
		objective_label.offset_left = 29.0 + safe.x
		objective_label.offset_top = 30.0 + safe.y
		objective_label.offset_right = 780.0 + safe.x
		objective_label.offset_bottom = 62.0 + safe.y
		objective_icon.offset_left = 8.0 + safe.x
		objective_icon.offset_top = 33.0 + safe.y
		objective_icon.offset_right = 26.0 + safe.x
		objective_icon.offset_bottom = 51.0 + safe.y
		readout_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		readout_bar.offset_left = -180.0
		readout_bar.offset_top = -48.0 - safe.w
		readout_bar.offset_right = 180.0
		readout_bar.offset_bottom = -6.0 - safe.w
		var utility := get_node("%Utility") as Control
		utility.set_anchors_preset(Control.PRESET_TOP_LEFT)
		utility.offset_left = 28.0 + safe.x
		utility.offset_top = 76.0 + safe.y
		utility.offset_right = 228.0 + safe.x
		utility.offset_bottom = 204.0 + safe.y
		badge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		badge.offset_left = -66.0
		badge.offset_top = -236.0 - safe.w
		badge.offset_right = 66.0
		badge.offset_bottom = -8.0 - safe.w
		weapon_list.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		weapon_list.offset_left = -205.0 - safe.z
		weapon_list.offset_top = -89.0 - safe.w
		weapon_list.offset_right = -25.0 - safe.z
		weapon_list.offset_bottom = -31.0 - safe.w
		status_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		status_bar.offset_top = -136.0 - safe.w
		status_bar.offset_bottom = -safe.w
		key_slots.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		key_slots.offset_left = -186.0 - safe.z
		key_slots.offset_top = 84.0 + safe.y
		key_slots.offset_right = -106.0 - safe.z
		key_slots.offset_bottom = 128.0 + safe.y
		return
	objective_label.offset_left = 29.0
	objective_label.offset_top = 30.0
	objective_label.offset_right = 780.0
	objective_label.offset_bottom = 62.0
	objective_icon.offset_left = 8.0
	objective_icon.offset_top = 33.0
	objective_icon.offset_right = 26.0
	objective_icon.offset_bottom = 51.0
	readout_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	readout_bar.offset_left = -180.0
	readout_bar.offset_top = -48.0
	readout_bar.offset_right = 180.0
	readout_bar.offset_bottom = -6.0
	var utility := get_node("%Utility") as Control
	utility.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	utility.offset_left = 46.0
	utility.offset_top = -171.0
	utility.offset_right = 244.0
	utility.offset_bottom = -43.0
	badge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	badge.offset_left = -66.0
	badge.offset_top = -236.0
	badge.offset_right = 66.0
	badge.offset_bottom = -8.0
	weapon_list.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	weapon_list.offset_left = -205.0
	weapon_list.offset_top = -205.0
	weapon_list.offset_right = -25.0
	weapon_list.offset_bottom = -31.0
	status_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_bar.offset_top = -136.0
	status_bar.offset_bottom = 0.0
	key_slots.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	key_slots.offset_left = -182.0
	key_slots.offset_top = 76.0
	key_slots.offset_right = -102.0
	key_slots.offset_bottom = 116.0


func _apply_mobile_typography(enabled: bool) -> void:
	objective_label.add_theme_font_size_override("font_size", 24 if enabled else 20)
	prompt_label.add_theme_font_size_override("font_size", 24 if enabled else 20)
	subtitle.add_theme_font_size_override("font_size", 24 if enabled else 20)
	readout_health.add_theme_font_size_override("font_size", 36 if enabled else 28)
	readout_overclock.add_theme_font_size_override("font_size", 36 if enabled else 28)
	readout_health_icon.custom_minimum_size = Vector2(28, 28) if enabled else Vector2(24, 24)
	readout_overclock_icon.custom_minimum_size = Vector2(28, 28) if enabled else Vector2(24, 24)
	floor_caption.add_theme_font_size_override("font_size", 22 if enabled else 20)
	score_caption.add_theme_font_size_override("font_size", 22 if enabled else 20)
	health_caption.add_theme_font_size_override("font_size", 22 if enabled else 20)
	floor_value.add_theme_font_size_override("font_size", 42 if enabled else 38)
	score_value.add_theme_font_size_override("font_size", 42 if enabled else 38)
	bar_health_value.add_theme_font_size_override("font_size", 42 if enabled else 38)
	battery_caption.add_theme_font_size_override("font_size", 20 if enabled else 16)
	bar_battery_value.add_theme_font_size_override("font_size", 22 if enabled else 18)
	for rect in [key_red, key_blue, bar_key_red, bar_key_blue]:
		(rect as TextureRect).custom_minimum_size = Vector2(34, 40) if enabled else Vector2(30, 36)
	_refresh_keys()


func _update_rotate_hint() -> void:
	var rect: Vector2i = get_window().size
	rotate_hint.visible = _touch_mode and rect.x < rect.y


func bind(new_player: FpsPlayer, new_objective: ObjectiveState) -> void:
	player = new_player
	objective = new_objective
	player.health_changed.connect(func(_h: float, _m: float) -> void: _refresh_health())
	player.overclock_value_changed.connect(func(_v: float, _m: float) -> void: _refresh_overclock())
	player.weapons.ammo_changed.connect(_refresh_ammo)
	player.weapons.weapon_changed.connect(func(_d: WeaponData) -> void: _refresh_ammo())
	player.weapons.weapon_given.connect(func(_d: WeaponData, _is_new: bool) -> void: _refresh_ammo())
	objective.changed.connect(_on_objective_changed)
	objective_label.text = objective.text
	_set_objective_icon(objective.step_id)
	hit_marker.call(&"bind", player)
	weapon_list.call(&"bind", player)
	bar_weapon_list.call(&"bind", player)
	occult_bar.call(&"bind", player.get_node("Occult") as OccultSystem)
	arsenal_bar.call(&"bind", player.weapons, player.get_node("Flow") as FlowSystem)
	arsenal_card.call(&"bind", player.weapons)
	flow_screen.call(&"bind", player.get_node("Flow") as FlowSystem)
	var flow_node := player.get_node("Flow") as FlowSystem
	if not flow_node.flow_changed.is_connected(_on_flow_changed):
		flow_node.flow_changed.connect(_on_flow_changed)
	arsenal_bar.call(&"set_touch_mode", _touch_mode)
	_refresh_health()
	_refresh_ammo()
	_refresh_overclock()
	_refresh_keys()
	_refresh_score()
	_apply_chapter_palette(GameState.chapter_theme)


## Switch layout and colours for a chapter (ChapterTheme.hud_layout: 0 floating, 1 status bar).
func apply_chapter_theme(theme_res: Resource) -> void:
	_layout = int(theme_res.get("hud_layout")) if theme_res != null else 0
	_apply_chapter_palette(theme_res)
	_refresh_health()
	_refresh_ammo()
	_refresh_overclock()
	_refresh_keys()
	_refresh_score()
	floor_value.text = str(maxi(GameState.chapter, 1))
	_apply_v2_hidden()


## V2 marine mission: the classic panels (portrait badge, readouts, weapon list, keys, arsenal,
## occult, objective line) are replaced by V2Hud. Crosshair, hit marker, world marker, edge arrow,
## prompt, notices and damage arcs stay. Keep the alpha guard for classic controls
## that manage their own visibility, including the weapon card.
var v2_mode: bool = false
var field_mode: bool = false:
	set(enabled):
		if field_mode == enabled:
			return
		_arcs.clear()
		if is_node_ready():
			damage_layer.queue_redraw()
		_field_ticket.reset()
		_field_confirmable = 0
		field_offer = null
		field_mode = enabled
		if is_node_ready():
			_apply_v2_hidden()
			%BehindCue.set_field_mode(enabled)
			_style_notice_card()
			notice_card.call(&"set_field", enabled)
			$Crosshair.queue_redraw()
			_style_field_prompt()
			_style_reload_ring()
var _field_ticket := RouteTag.new()
var _field_actions: Rect2
var _field_stick: Rect2
var _field_safe: Vector4
var _field_pad: Control
var _field_execute_seen: bool = false
var _melee_taught := false
var _melee_hint_until := 0
var _field_confirmable: int = 0
var field_offer: Node
var _field_execute_folded: bool = false
var _classic_prompt: Rect2
var _reload_accent: Color
const FIELD_CYAN := Color("79edff")


func set_v2_mode(value: bool) -> void:
	v2_mode = value
	_apply_v2_hidden()


func _apply_v2_hidden() -> void:
	# Transparent controls still shape text and draw icons when play resumes.
	# Only suspend fixed panels. The shared feedback layers stay live.
	var classic: bool = not (field_mode and v2_mode)
	floating_hud.visible = classic and _layout != 1
	status_bar.visible = classic and _layout == 1
	key_slots.visible = classic and _layout != 1
	arsenal_bar.visible = classic
	objective_label.visible = classic
	objective_icon.visible = classic
	var alpha := 0.0 if v2_mode else 1.0
	for node: Control in [floating_hud, status_bar, key_slots, occult_bar, arsenal_bar, arsenal_card, flow_screen, objective_label, objective_icon]:
		if node != null:
			node.modulate.a = alpha


func _apply_chapter_palette(theme_res: Resource) -> void:
	var number: Color = theme_res.get("hud_number_color") if theme_res != null else UiKit.token("scene_text")
	var label_color: Color = theme_res.get("hud_label_color") if theme_res != null else UiKit.token("scene_text_muted")
	var accent: Color = theme_res.get("hud_accent_color") if theme_res != null else UiKit.token("accent")
	var bar := _layout == 1
	var band: Color = UiKit.token("hud_badge_band_c2") if bar else UiKit.token("hud_badge_band_c1")
	var strap: Color = UiKit.token("hud_badge_strap_c2") if bar else UiKit.token("hud_badge_strap_c1")
	var access_text: String = GameText.text("hud.badge.sudo", "SUDO ACCESS", {}) if GameState.protagonist == &"sudo" else GameText.text("hud.badge.root", "ROOT ACCESS", {})
	badge.call(&"apply_palette", strap, band, access_text)
	bar_badge.call(&"apply_palette", UiKit.token("hud_badge_strap_c2"), UiKit.token("hud_badge_band_c2"), access_text)
	objective_label.add_theme_color_override("font_color", number if bar else UiKit.token("scene_text"))
	prompt_label.add_theme_color_override("font_color", number if bar else UiKit.token("scene_text"))
	subtitle.add_theme_color_override("font_color", number if bar else UiKit.token("scene_text"))
	readout_top_line.color = Color(accent, 0.48)
	floor_value.add_theme_color_override("font_color", number)
	score_value.add_theme_color_override("font_color", number)
	bar_health_value.add_theme_color_override("font_color", number)
	bar_health_icon.texture = UiKit.icon("heart", 22, number)
	hit_marker.call(&"set_accent", accent)
	_reload_accent = accent
	_style_reload_ring()
	weapon_list.call(&"apply_colors", UiKit.token("scene_text"), accent, UiKit.token("scene_text_muted"))
	bar_weapon_list.call(&"apply_colors", number, number, label_color)
	battery.set(&"fill_color", UiKit.token("hud_battery_c1"))
	battery.set(&"fill_bright", UiKit.token("hud_battery_c1_bright"))
	battery.set(&"line_color", UiKit.token("hud_battery_line"))
	battery.set(&"base_color", UiKit.token("hud_battery_void"))
	battery.set(&"dark_segment_color", UiKit.token("hud_battery_segment_dark"))
	battery.set(&"ready_color", UiKit.token("hud_battery_ready"))
	bar_battery.set(&"segment_low", UiKit.token("hud_c2_battery_low"))
	bar_battery.set(&"segment_high", UiKit.token("hud_c2_battery_high"))
	bar_battery.set(&"base_color", UiKit.token("hud_c2_badge_well"))
	bar_battery.set(&"dark_segment_color", Color("#211e19"))
	battery_caption.add_theme_color_override("font_color", label_color if bar else UiKit.token("scene_text_muted"))
	bar_battery_value.add_theme_color_override("font_color", number if bar else UiKit.token("scene_text"))
	health_fill.color = UiKit.color("danger")
	bar_health_fill.color = UiKit.color("danger")
	health_trail.color = Color(accent, 0.42)
	bar_health_trail.color = Color(accent, 0.42)
	# Chapter-2 cells use gun-metal frames (already styled once in _style_status_bar).
	var objective_number: Color = number if bar else UiKit.token("scene_text")
	objective_label.add_theme_color_override("font_color", objective_number)
	var overclock_color: Color = theme_res.get("overclock_color") if theme_res != null else UiKit.color("overclock")
	badge_glow.self_modulate = Color(overclock_color, 1.0)
	bar_badge_glow.self_modulate = Color(overclock_color, 1.0)


func layout_name() -> String:
	return "status_bar" if _layout == 1 else "floating"


## Gun-metal bevelled bar and recessed cells measured from target B (ui_style.gd c2_* tokens).
func _style_status_bar() -> void:
	var bar := UiKit.surface("surface", 2.0, 0.0)
	bar.face_top = UiKit.token("hud_c2_bar_top")
	bar.face_bottom = UiKit.token("hud_c2_bar_bottom")
	bar.side_color = UiKit.token("hud_c2_bar_side")
	bar.outline_color = UiKit.token("hud_c2_bar_outline")
	bar.outline_width = 2.0
	bar.depth = 4.0
	bar.highlight_color = Color(1, 1, 1, 0.16)
	bar.shadow_color = Color(0, 0, 0, 0.5)
	bar.shadow_size = 6.0
	bar.shadow_offset = Vector2(0, -2)
	bar.content_margin_left = 8
	bar.content_margin_right = 8
	bar.content_margin_top = 8
	bar.content_margin_bottom = 8
	status_bar.add_theme_stylebox_override("panel", bar)
	var cell := UiKit.surface("surface", 3.0, 0.0)
	cell.face_top = UiKit.token("hud_c2_cell_top")
	cell.face_bottom = UiKit.token("hud_c2_cell_bottom")
	cell.side_color = UiKit.token("hud_c2_cell_side")
	cell.outline_color = UiKit.token("hud_c2_cell_outline2")
	cell.outline_width = 1.5
	cell.depth = 2.0
	cell.inset = true
	cell.ring_color = Color(1, 1, 1, 0.10)
	cell.ring_inset = 2.0
	cell.highlight_color = Color(1, 1, 1, 0.06)
	cell.shadow_color = Color(0, 0, 0, 0)
	cell.content_margin_left = 6
	cell.content_margin_right = 6
	cell.content_margin_top = 2
	cell.content_margin_bottom = 2
	for node in status_bar.find_children("*Cell", "PanelContainer", true, false):
		(node as PanelContainer).add_theme_stylebox_override("panel", cell)
	for caption_name in ["FloorCaption", "ScoreCaption", "HealthCaption"]:
		var caption := status_bar.find_child(caption_name, true, false) as Label
		if caption != null:
			caption.add_theme_color_override("font_color", UiKit.token("c2_label"))
	var well := UiKit.surface("surface", 6.0, 0.0)
	well.face_top = UiKit.token("hud_c2_badge_well")
	well.face_bottom = Color("#050504")
	well.side_color = Color("#030302")
	well.outline_color = UiKit.token("hud_c2_badge_well_outline")
	well.outline_width = 1.5
	well.depth = 4.0
	well.inset = true
	well.shadow_color = Color(0, 0, 0, 0.45)
	well.shadow_size = 4.0
	badge_well.add_theme_stylebox_override("panel", well)


func _style_badge_card(card: PanelContainer) -> void:
	var style := UiKit.surface("surface", 6.0, 0.0)
	style.face_top = UiKit.token("hud_card_top")
	style.face_bottom = UiKit.token("hud_card_bottom")
	style.side_color = UiKit.token("hud_card_side")
	style.outline_color = UiKit.token("hud_card_outline")
	style.outline_width = 1.2
	style.depth = 2.0
	style.ring_color = UiKit.token("hud_card_ring")
	style.ring_inset = 2.0
	style.highlight_color = Color(1, 1, 1, 0.35)
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 6.0
	style.shadow_offset = Vector2(0, 3)
	style.content_margin_left = 3
	style.content_margin_right = 3
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	card.add_theme_stylebox_override("panel", style)


func _style_badge_glow(panel: PanelContainer) -> void:
	var style := UiKit.surface("surface", 8.0, 0.0)
	style.face_top = Color(0, 0, 0, 0)
	style.face_bottom = Color(0, 0, 0, 0)
	style.side_color = Color(0, 0, 0, 0)
	style.outline_color = Color(1, 1, 1, 0.85)
	style.outline_width = 2.4
	style.depth = 0.0
	style.highlight_color = Color(1, 1, 1, 0)
	style.shadow_color = Color(1, 1, 1, 0.5)
	style.shadow_size = 9.0
	style.shadow_offset = Vector2.ZERO
	style.content_margin_left = 0
	style.content_margin_right = 0
	style.content_margin_top = 0
	style.content_margin_bottom = 0
	panel.add_theme_stylebox_override("panel", style)
	panel.visible = false


func _style_readout_bar() -> void:
	var style := UiKit.surface("surface", 14.0, 0.0)
	style.face_top = UiKit.token("hud_readout_top")
	style.face_bottom = UiKit.token("hud_readout_bottom")
	style.side_color = UiKit.token("hud_readout_side")
	style.outline_color = UiKit.token("hud_readout_outline")
	style.outline_width = 1.2
	style.depth = 2.0
	style.highlight_color = Color(1, 1, 1, 0.10)
	style.shadow_color = Color(0, 0, 0, 0.38)
	style.shadow_size = 5.0
	style.shadow_offset = Vector2(0, 2)
	style.content_margin_left = 0
	style.content_margin_right = 0
	style.content_margin_top = 0
	style.content_margin_bottom = 0
	readout_frame.add_theme_stylebox_override("panel", style)


func _style_notice_card() -> void:
	if field_mode:
		notice_card.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		notice_card.get_node("Body/IconBox").add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		return
	var style := UiKit.surface("surface", 10.0, 0.0)
	style.face_top = Color("#0a171ceb")
	style.face_bottom = Color("#050d11f2")
	style.side_color = Color("#0b2228")
	style.outline_color = Color("#2d7b87")
	style.outline_width = 1.0
	style.depth = 1.0
	style.highlight_color = Color(0.45, 0.92, 1.0, 0.06)
	style.shadow_color = Color(0, 0, 0, 0.38)
	style.shadow_size = 5.0
	style.shadow_offset = Vector2(0, 3)
	style.content_margin_left = 10
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	notice_card.add_theme_stylebox_override("panel", style)
	var icon_box := notice_card.get_node_or_null("Body/IconBox") as PanelContainer
	if icon_box != null:
		var icon_style := UiKit.surface("surface", 3.0, 0.0)
		icon_style.face_top = Color("#081419")
		icon_style.face_bottom = Color("#041014")
		icon_style.side_color = Color("#06181d")
		icon_style.outline_color = Color("#256a75")
		icon_style.outline_width = 1.0
		icon_style.depth = 0.0
		icon_style.shadow_color = Color(0, 0, 0, 0)
		icon_style.content_margin_left = 5
		icon_style.content_margin_right = 5
		icon_style.content_margin_top = 5
		icon_style.content_margin_bottom = 5
		icon_box.add_theme_stylebox_override("panel", icon_style)


func _load_portraits() -> void:
	var dir: String = GameState.protagonist_info().portrait_dir
	_portraits.clear()
	for expr in [&"idle", &"idle_blink", &"hit", &"pain", &"grit", &"smirk", &"berserk", &"dead",
			&"focus", &"reload", &"kill", &"execute", &"surprise", &"low", &"jump", &"sprint",
			&"interact", &"empty", &"victory", &"land"]:
		var path: String = dir + String(expr) + ".png"
		if ResourceLoader.exists(path):
			_portraits[expr] = load(path)
	_overlays.clear()
	_overlays.append(null)
	for i in range(1, 5):
		var path: String = dir + "dmg_%d.png" % i
		_overlays.append(load(path) if ResourceLoader.exists(path) else null)
	_expression = &""
	_damage_level = -1
	_apply_expression(&"idle")
	_apply_damage_overlay(0)
	_apply_chapter_palette(GameState.chapter_theme)


func _apply_expression(expr: StringName) -> void:
	var texture := expression_texture(expr)
	portrait_image.texture = texture
	bar_portrait_image.texture = texture


## Exact D-15 art when present; otherwise the documented old-face fallback chain.
func expression_texture(expr: StringName) -> Texture2D:
	for candidate in PortraitState.fallback_chain(expr):
		if _portraits.has(candidate):
			return _portraits[candidate] as Texture2D
	for key in _portraits.keys():
		if _portraits[key] != null:
			return _portraits[key] as Texture2D
	return null


func current_expression() -> StringName:
	return _expression


func expression_is_native(expr: StringName) -> bool:
	return _portraits.has(expr)


func _apply_damage_overlay(level: int) -> void:
	var texture: Texture2D = _overlays[level] if level >= 0 and level < _overlays.size() else null
	portrait_overlay.texture = texture
	bar_portrait_overlay.texture = texture
	portrait_overlay.visible = texture != null
	bar_portrait_overlay.visible = texture != null


func _refresh_health() -> void:
	if player == null:
		return
	var health := ceili(player.health)
	var maximum: float = player.balance.max_health
	var ratio := clampf(player.health / maxf(maximum, 1.0), 0.0, 1.0)
	if _health_ratio < 0.0:
		_health_ratio = ratio
		_health_trail_ratio = ratio
	elif ratio < _health_ratio - 0.001:
		_health_trail_hold = 0.32
	elif ratio > _health_ratio + 0.001:
		_health_trail_ratio = ratio
	_health_ratio = ratio
	readout_health.text = str(health)
	bar_health_value.text = str(health)
	var low := player.health <= maximum * 0.25
	var color: Color = UiKit.color("danger") if low else UiKit.token("scene_text")
	if _heal_flash > 0.0:
		color = UiKit.color("positive").lerp(color, 1.0 - _heal_flash / 0.6)
	elif _health_flash_left > 0.0:
		color = UiKit.color("danger").lerp(color, 1.0 - _health_flash_left / 0.42)
	readout_health.add_theme_color_override("font_color", color)
	_apply_health_meter()


func health_ratio() -> float:
	return _health_ratio


func health_trail_ratio() -> float:
	return _health_trail_ratio


func health_flash_left() -> float:
	return _health_flash_left


func _apply_health_meter() -> void:
	var ratio := clampf(_health_ratio if _health_ratio >= 0.0 else 1.0, 0.0, 1.0)
	var trail := clampf(maxf(_health_trail_ratio, ratio), 0.0, 1.0)
	health_fill.anchor_right = ratio
	bar_health_fill.anchor_right = ratio
	health_trail.anchor_right = trail
	bar_health_trail.anchor_right = trail
	if _heal_flash > 0.0:
		var green := UiKit.color("positive")
		health_fill.color = green
		bar_health_fill.color = green
	else:
		var red := UiKit.color("danger")
		health_fill.color = red
		bar_health_fill.color = red
	health_trail.color = Color(UiKit.color("danger").lightened(0.38), 0.58)


func _update_health_meter(delta: float) -> void:
	if _health_ratio < 0.0:
		return
	_health_trail_hold = maxf(0.0, _health_trail_hold - delta)
	if _health_trail_hold <= 0.0 and _health_trail_ratio > _health_ratio:
		_health_trail_ratio = maxf(_health_ratio, _health_trail_ratio - delta * 1.9)
	_apply_health_meter()


func _refresh_ammo() -> void:
	if player == null:
		return
	weapon_list.call(&"refresh")
	bar_weapon_list.call(&"refresh")


func _refresh_overclock() -> void:
	if player == null:
		return
	var value: float = player.overclock
	var maximum: float = player.balance.overclock_max
	var active := player.has_method(&"overclock_active") and bool(player.call(&"overclock_active"))
	var left: float = float(player.call(&"overclock_time_left")) if active and player.has_method(&"overclock_time_left") else 0.0
	var cap: float = float(player.call(&"overclock_time_cap")) if player.has_method(&"overclock_time_cap") else 0.0
	readout_overclock.text = "%.1fs" % left if active else "%d%%" % roundi(value / maxf(maximum, 1.0) * 100.0)
	bar_battery_value.text = readout_overclock.text
	battery.call(&"set_level", value, maximum, active, left, cap)
	bar_battery.call(&"set_level", value, maximum, active, left, cap)


func _refresh_keys() -> void:
	var red := GameState.has_key(&"red")
	var blue := GameState.has_key(&"blue")
	_set_key_icon(key_red, red, Color("#ff2633"))
	_set_key_icon(key_blue, blue, Color("#4a83ff"))
	_set_key_icon(bar_key_red, red, Color("#ff2633"))
	_set_key_icon(bar_key_blue, blue, Color("#4a83ff"))


func _set_key_icon(rect: TextureRect, lit: bool, color: Color) -> void:
	rect.texture = UiKit.icon("keycard", 34 if _mobile_view else 30, Color.WHITE)
	rect.modulate = Color(color, 1.0 if lit else 0.32)


func _refresh_score() -> void:
	score_value.text = str(GameState.score)


func key_slot_lit(color: StringName) -> bool:
	var rect: TextureRect = (bar_key_red if _layout == 1 else key_red) if color == &"red" else (bar_key_blue if _layout == 1 else key_blue)
	return rect.modulate.a >= 0.8


func _on_pickup(kind: StringName, _amount: int) -> void:
	portrait_rules.on_interact()
	badge.call(&"play_action", &"interact")
	bar_badge.call(&"play_action", &"interact")
	if String(kind).begins_with("weapon_"):
		portrait_rules.on_smirk()
	_play_badge_bounce(3.8)


## Overclock ready -> badge frame glows; tapping the badge starts overclock (IMP-02 API).
func overclock_ready() -> bool:
	return player != null and not _overclock_on and player.overclock >= player.balance.overclock_max


func request_overclock() -> bool:
	if player == null or not overclock_ready() or not player.has_method(&"start_overclock"):
		return false
	return bool(player.call(&"start_overclock"))


func _on_player_damaged(amount: float, from_direction: Vector3, _source: StringName) -> void:
	portrait_rules.on_damaged(amount)
	_health_flash_left = 0.42
	var local_x := from_direction.x
	if player != null and player.camera != null:
		local_x = (player.camera.global_basis.inverse() * from_direction).x
	badge.call(&"play_hit", local_x)
	bar_badge.call(&"play_hit", local_x)
	if field_mode:
		var protected: bool = player != null and player.armor > 0.0
		var fractured: bool = (
				player != null and player.shell_broken and player.armor_loss > 0.0
				and player.get_parent().settings.impact_detail
		)
		FieldBearing.register(
				_arcs, from_direction, 0.22 if protected else 0.30, protected, fractured
		)
	else:
		_arcs.append({"dir": from_direction, "left": damage_arc_time})
	damage_layer.queue_redraw()


func _on_player_landed(_impact: float) -> void:
	portrait_rules.on_land()
	badge.call(&"play_action", &"land")
	bar_badge.call(&"play_action", &"land")


func _on_player_healed(_amount: float, _source: StringName) -> void:
	_heal_flash = 0.6
	_health_trail_hold = 0.0
	_health_trail_ratio = _health_ratio


func _on_notice(key: StringName, default_text: String, params: Dictionary) -> void:
	# Field orders replace overlapping generic notices and keyboard-only hints.
	if field_mode:
		var topic: String = String(key)
		if topic.begins_with("d54.m1.notice.") or topic.begins_with("d54.m2.") or topic.begins_with("v2."):
			return
		if topic.begins_with("d54.m3.") or topic.begins_with("d54.m4.") or topic.begins_with("d54.m5."):
			if not topic.ends_with(".checkpoint"):
				return
		if key == &"hint.close_kill":
			return
		if key in [&"yard.down", &"dawn.hold_hint"]:
			# The cart and rear deck have a live objective with a progress bar.
			return
	notice_card.call(&"push", key, default_text, params)


func _on_enemy_killed(_enemy: Node3D, info: HitInfo) -> void:
	if info == null or info.attacker != player:
		return
	if int(GameState.get(&"kills_total")) > 0 and int(GameState.get(&"kills")) >= int(GameState.get(&"kills_total")):
		portrait_rules.on_victory()
		badge.call(&"play_action", &"victory")
		bar_badge.call(&"play_action", &"victory")
	else:
		portrait_rules.on_kill()
	_play_badge_bounce(5.4)


func _on_execution_started(_enemy: Node3D) -> void:
	portrait_rules.on_execute()


func _on_execution_finished(_enemy: Node3D) -> void:
	if field_mode and _touch_mode and player != null and player.input_owner == &"touch":
		_field_execute_seen = true
	portrait_rules.on_execute()
	portrait_rules.on_smirk()
	_play_badge_bounce(6.2)


func _on_secret_found(_index: int) -> void:
	portrait_rules.on_surprise()
	badge.call(&"play_action", &"interact")
	bar_badge.call(&"play_action", &"interact")
	trigger_objective_pulse()


func _on_door_opened(_door: Node3D) -> void:
	portrait_rules.on_interact()
	badge.call(&"play_action", &"interact")
	bar_badge.call(&"play_action", &"interact")


func _on_objective_changed(_id: StringName, text: String) -> void:
	objective_label.text = text
	_set_objective_icon(_id)
	trigger_objective_pulse()


func _set_objective_icon(step_id: StringName) -> void:
	objective_icon.set_kind(HintIcon.objective_kind(step_id))
	objective_icon.set_tint(HintIcon.CYAN)


func trigger_objective_pulse() -> void:
	_objective_pulse_left = 0.44
	_objective_pulse_count += 1
	marker.queue_redraw()


func objective_pulse_left() -> float:
	return _objective_pulse_left


func objective_pulse_count() -> int:
	return _objective_pulse_count


func _play_badge_bounce(strength: float) -> void:
	if _badge_bounce_cooldown > 0.0:
		return
	_badge_bounce_cooldown = 0.16
	badge.call(&"play_bounce", strength)
	bar_badge.call(&"play_bounce", strength)


func _on_weapon_fired(weapon_id: StringName, _muzzle: Transform3D) -> void:
	if player != null and player.weapons.current != null and weapon_id == player.weapons.current.id:
		# A held touch may resume fire on the completion tick. Keep the
		# idle confirmation, but give the sight back to the next impact.
		if field_mode and reload_ring.visible and not player.weapons.reloading:
			reload_ring.call(&"cancel")
		weapon_list.call(&"pulse_fire")
		bar_weapon_list.call(&"pulse_fire")
		badge.call(&"play_action", &"fire")
		bar_badge.call(&"play_action", &"fire")
		if player.weapons.current.kind == WeaponData.Kind.FIREARM and int(player.weapons.call(&"rounds")) <= 0:
			portrait_rules.on_empty()
			badge.call(&"play_action", &"empty")
			bar_badge.call(&"play_action", &"empty")


## Flow chain milestones (3 and 5 stacks) get one short notice and a badge bounce.
func _on_flow_changed(archetype: StringName, stacks: int) -> void:
	if archetype == &"" or stacks < 3 or (stacks != 3 and stacks != FlowSystem.MAX_STACKS):
		return
	if not GameState.has_seen_hint(&"flow"):
		GameState.mark_hint(&"flow")
		GameState.notify(&"hint.flow", "Same-style kill streaks: stacking chain bonus", {})
	if stacks == FlowSystem.MAX_STACKS:
		GameState.notify(&"flow.max", "Chain maxed!", {})
	else:
		var labels: Dictionary = {
			&"blood": "Blood chain ×{stacks}", &"marksman": "Marksman chain ×{stacks}",
			&"barrage": "Barrage chain ×{stacks}", &"demolition": "Demolition chain ×{stacks}",
		}
		GameState.notify(StringName("flow.%s" % archetype), labels.get(archetype, "Chain ×{stacks}"), {"stacks": stacks})
	_play_badge_bounce(3.0 + float(stacks))


func _on_weapon_switched(_weapon_id: StringName) -> void:
	weapon_list.call(&"play_switch")
	bar_weapon_list.call(&"play_switch")


func _on_reload_started(_weapon_id: StringName, _empty: bool) -> void:
	var total_value: Variant = player.weapons.get(&"_reload_total")
	var total: float = float(total_value) if total_value != null else 0.001
	reload_ring.call(&"set_state", true, 0.0, maxf(total, 0.001))
	badge.call(&"play_action", &"reload")
	bar_badge.call(&"play_action", &"reload")


func _on_reload_step(_weapon_id: StringName, _step: StringName) -> void:
	reload_ring.call(&"pulse_step")


func _on_reload_finished(_weapon_id: StringName) -> void:
	reload_ring.call(&"finish")


func current_notice() -> String:
	return String(notice_card.call(&"current_notice"))


func _on_level_started(_id: StringName, _chapter: int) -> void:
	_interrupt_field()
	_field_execute_seen = false
	_melee_hint_until = 0
	_field_execute_folded = false
	_overclock_on = false
	portrait_rules = PortraitState.new()
	_was_on_floor = true
	_health_ratio = -1.0
	_health_trail_ratio = 1.0
	_health_trail_hold = 0.0
	_health_flash_left = 0.0
	_heal_flash = 0.0
	_objective_pulse_left = 0.0
	badge.call(&"reset_action_motion")
	bar_badge.call(&"reset_action_motion")
	reload_ring.call(&"cancel")
	_refresh_health()
	_refresh_ammo()
	_refresh_overclock()
	subtitle.call_deferred(&"find_voice")


func _process(delta: float) -> void:
	if player == null:
		return
	_camera_strength = _read_camera_strength()
	_motion_scale = _camera_strength * (0.62 if _mobile_view else 1.0)
	_badge_bounce_cooldown = maxf(0.0, _badge_bounce_cooldown - delta)
	var current := player.weapons.current
	var firing: bool = player.intent.fire and current != null and current.kind == WeaponData.Kind.FIREARM
	var aiming: bool = player.intent.aim
	var reloading: bool = player.weapons.reloading
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	var sprinting := player.intent.sprint and player.intent.move.y > 0.1 and not player.intent.aim \
			and player.is_on_floor() and speed > player.balance.walk_speed * 1.02
	var on_floor := player.is_on_floor()
	if _was_on_floor and not on_floor and player.velocity.y > 2.5:
		portrait_rules.on_jump()
		badge.call(&"play_action", &"jump")
		bar_badge.call(&"play_action", &"jump")
	_was_on_floor = on_floor
	portrait_rules.sprinting = sprinting
	badge.call(&"set_locomotion", not on_floor, player.velocity.y, sprinting)
	bar_badge.call(&"set_locomotion", not on_floor, player.velocity.y, sprinting)
	portrait_rules.update(delta, firing, aiming, reloading, player.health)
	var overclock_active := _overclock_on or (player.has_method(&"overclock_active") and bool(player.call(&"overclock_active")))
	var expr := portrait_rules.expression(player.alive, overclock_active, aiming, reloading, player.health)
	if expr != _expression:
		_expression = expr
		_apply_expression(expr)
	_glow_t += delta
	var ready := overclock_ready()
	var show_glow := ready or overclock_active
	var glow_speed := 7.0 if overclock_active else 4.0
	var glow_alpha := 0.32 + 0.48 * absf(sin(_glow_t * glow_speed))
	badge_glow.visible = show_glow
	bar_badge_glow.visible = show_glow
	badge_glow.modulate = Color(1, 1, 1, glow_alpha if show_glow else 0.0)
	bar_badge_glow.modulate = Color(1, 1, 1, glow_alpha if show_glow else 0.0)
	if ready and not GameState.has_seen_hint(&"overclock"):
		GameState.mark_hint(&"overclock")
		GameState.notify(&"hint.overclock", "Overclock full · press X to go berserk", {})
	var dmg := PortraitState.damage_level(player.health)
	if dmg != _damage_level:
		_damage_level = dmg
		_apply_damage_overlay(dmg)
	_health_flash_left = maxf(0.0, _health_flash_left - delta)
	if _heal_flash > 0.0:
		_heal_flash = maxf(0.0, _heal_flash - delta)
		_refresh_health()
	elif _health_flash_left > 0.0:
		_refresh_health()
	var heal_pulse := 0.0
	if _heal_flash > 0.0:
		heal_pulse = sin((1.0 - _heal_flash / 0.6) * PI) * 0.07
	readout_health.pivot_offset = readout_health.size * 0.5
	bar_health_value.pivot_offset = bar_health_value.size * 0.5
	readout_health.scale = Vector2.ONE * (1.0 + heal_pulse)
	bar_health_value.scale = Vector2.ONE * (1.0 + heal_pulse)
	_update_health_meter(delta)
	_objective_pulse_left = maxf(0.0, _objective_pulse_left - delta)
	_update_badge_sway()
	_update_reload_ring()
	_update_cooldowns()
	_refresh_overclock()
	if not _arcs.is_empty():
		var step: float = delta / maxf(Engine.time_scale, 0.001) if field_mode else delta
		for i in range(_arcs.size() - 1, -1, -1):
			var arc: Dictionary = _arcs[i]
			arc.left -= step
			if arc.left <= 0.0:
				_arcs.remove_at(i)
			elif field_mode:
				arc.crack = maxf(0.0, arc.crack - step)
		# Include the frame the last tooth disappears.
		damage_layer.queue_redraw()
	_update_prompt()
	marker.queue_redraw()
	edge_arrow.queue_redraw()


func _update_badge_sway() -> void:
	if player == null:
		return
	badge.call(&"set_motion_strength", _motion_scale)
	bar_badge.call(&"set_motion_strength", _motion_scale)
	var local := player.global_basis.inverse() * player.velocity
	var angle := clampf(-local.x / 10.5, -1.0, 1.0) * badge_sway_degrees * _camera_strength
	badge.call(&"set_sway_target", angle)
	bar_badge.call(&"set_sway_target", angle)


func _update_reload_ring() -> void:
	if player == null:
		return
	var weapons := player.weapons
	var total_value: Variant = weapons.get(&"_reload_total")
	var total: float = float(total_value) if total_value != null else 0.0
	reload_ring.call(&"set_state", weapons.reloading, weapons.reload_left, total, _motion_scale)


func badge_motion_offset() -> Vector2:
	var offset: Vector2 = badge.call(&"motion_offset")
	return offset


func _update_cooldowns() -> void:
	var weapons := player.weapons
	var melee := weapons.weapon_in_slot(1)
	var melee_duration: float = melee.swing_time if melee != null else 0.55
	var melee_left: float = weapons.swing_left if weapons.swinging else 0.0
	melee_cooldown.call(&"set_cooldown", melee_left, melee_duration)
	var kick := weapons.kick_data
	var kick_duration: float = kick.swing_time if kick != null else 0.8
	kick_cooldown.call(&"set_cooldown", weapons.kick_cooldown_left, kick_duration)


func _read_camera_strength() -> float:
	var layer := get_parent()
	var game := layer.get_parent() if layer != null else null
	var feedback := game.get_node_or_null("FeedbackDirector") if game != null else null
	if feedback == null:
		return 1.0
	var value: Variant = feedback.get(&"camera_strength")
	return float(value) if value != null else 1.0


## The live tint and spread still come from the weapon ray. Underlay just
## the four existing leaves, so a bright sky never erases the sight.
func _draw_field_reticle() -> void:
	if not field_mode:
		return
	var sight: Control = $Crosshair
	for part in sight.get_children():
		if part is ColorRect:
			sight.draw_rect(part.get_rect().grow(1.0), Ink.SHADE)
	sight.draw_circle(Vector2.ZERO, 2.2, Ink.INK, true, -1.0, true)
	sight.draw_circle(Vector2.ZERO, 1.3, Color.WHITE, true, -1.0, true)


func _style_reload_ring() -> void:
	reload_ring.ammo_row = get_node_or_null(^"../V2Hud/Ammo/AmmoText") if field_mode else null
	reload_ring.call(&"set_accent", FIELD_CYAN if field_mode else _reload_accent)
	reload_ring.set(&"line_width", 2.8 if _mobile_view else 2.2)


## Preserve the campaign label's anchors and typography. LabelSettings takes
## precedence over the normal chapter palette during the lesson only.
func _style_field_prompt() -> void:
	prompt_label.hide()
	prompt_label.text = ""
	if not field_mode:
		prompt_label.label_settings = null
		prompt_label.remove_theme_stylebox_override(&"normal")
		prompt_label.size = _classic_prompt.size
		prompt_label.position = size * 0.5 + _classic_prompt.position
		_field_pad = null
		return
	_field_pad = get_node_or_null(^"../TouchControls") as Control
	_classic_prompt = Rect2(prompt_label.position - size * 0.5, prompt_label.size)
	var settings := LabelSettings.new()
	settings.font = Ink.BODY
	settings.font_size = 22
	settings.font_color = Ink.ICE
	settings.outline_size = 5
	settings.outline_color = Ink.SHADE
	prompt_label.label_settings = settings
	prompt_label.add_theme_stylebox_override(&"normal", StyleBoxEmpty.new())


## Keep the interaction below the reticle and clear of the use button.
func _place_field_prompt(execute: bool) -> void:
	prompt_label.label_settings.font_color = Ink.AMBER if execute else Ink.ICE
	var extent: Vector2 = prompt_label.get_combined_minimum_size()
	var at: Vector2 = size * 0.5 + Vector2(0, 106) - extent * 0.5
	if _touch_mode and _field_pad != null:
		var use: Button = _field_pad.call(&"button", &"interact")
		if use.visible:
			at.x = minf(at.x, use.position.x - extent.x - 10.0)
	prompt_label.size = extent
	prompt_label.position = at.round()


## A completed touch action earns the smaller display for this chapter.
## Keep both instructions for the first offer.
## Never depend on a hidden or deliberately faded custom control.
func _can_fold_execute() -> bool:
	if not _field_execute_seen or _field_pad == null:
		return false
	var primary: Button = _field_pad.button(&"melee")
	return (
			player.input_owner == &"touch" and primary.is_visible_in_tree()
			and not primary.disabled and not primary.is_dimmed()
			and primary._field_status == &"execute" and primary.modulate.a >= 0.65
	)


func field_execute_folded() -> bool:
	return field_mode and _touch_mode and _field_execute_folded


## The prompt samples the real target once, before V2Hud draws the stamps.
## Only the melee action can confirm the highlighted target.
func can_confirm_finisher(subject: Node3D) -> bool:
	return (
			field_mode and _field_confirmable != 0 and is_instance_valid(subject)
			and _field_confirmable == subject.get_instance_id() and is_visible_in_tree()
	)


## In the opening lesson the objective names the machine and the lower
## strip names its control. Keep a central label if either is obscured.
## Other actions may carry distinct information, e.g. valve turn progress.
func _interaction_taught(target: Node) -> bool:
	if not field_mode or not _touch_mode or _field_pad == null or objective == null:
		return false
	if objective.target != target or objective.step_id not in [&"d54_m1_lever", &"d54_m1_relay"]:
		return false
	if not is_instance_valid(objective.level) or player.input_owner != &"touch":
		return false
	var use: Button = _field_pad.button(&"interact")
	if not use.is_visible_in_tree() or use.disabled or use.is_dimmed() or use.modulate.a < 0.65:
		return false
	var guide: Control = objective.level.get_node_or_null(^"Orders/HudLayer/Guidance")
	var heading: Control = get_node_or_null(^"../V2Hud/ObjectiveZone")
	return (
			guide != null and guide.action == &"interact" and guide.modulate.a >= 0.65
			and guide.get_node(^"Bar").is_visible_in_tree()
			and heading != null and heading.is_visible_in_tree() and heading.modulate.a >= 0.65
	)


func _observe_melee(info: HitInfo) -> void:
	if field_mode and info != null and info.attacker == player and info.is_melee and info.damage > 0.0:
		_melee_taught = true


func melee_key() -> String:
	return EchoCopy.binding(&"melee")


func _update_prompt() -> void:
	field_offer = null
	_field_confirmable = 0
	var text := ""
	var execute: bool = false
	var offer: Node3D
	if player.alive and not player.locked:
		if field_mode:
			offer = player.weapons.fire_execution_target()
		if offer != null:
			execute = true
			_field_confirmable = offer.get_instance_id()
			text = GameText.text("field.execute", "Tap Melee to finish", {}) if _touch_mode else GameText.text(
					"prompt.execute", "[F] Execute", {}).replace("[F]", "[" + melee_key() + "]")
		elif not field_mode and player.has_method(&"find_execution_target") and player.call(&"find_execution_target") != null:
			text = GameText.text("prompt.execute", "[F] Execute", {})
		else:
			var target: Node = player.call(&"interact_target")
			if target != null and not _interaction_taught(target):
				var label: String = target.call(&"interact_prompt")
				if not label.is_empty():
					if field_mode:
						field_offer = target
						text = label if _touch_mode else EchoCopy.use_prompt(label)
					else:
						text = GameText.text("prompt.interact", "[E] {action}", {"action": label})
	var teach := false
	if field_mode and player.alive and not player.locked:
		var desktop := player.get_node_or_null(^"DesktopInput")
		if not _touch_mode and desktop != null and desktop.call(&"needs_capture"):
			field_offer = null
			text = GameText.text("squad.hud.resume", "Click to resume", {})
			execute = false
			_field_confirmable = 0
		elif text.is_empty() and _arcs.is_empty() and not _melee_taught and player.weapons.field_melee_in_reach():
			if _melee_hint_until == 0:
				_melee_hint_until = Time.get_ticks_msec() + 1800
			teach = Time.get_ticks_msec() < _melee_hint_until
			_melee_taught = not teach
			if teach and not _touch_mode:
				text = "[" + melee_key() + "] " + GameText.text("touch.melee", "Melee", {})
	_field_execute_folded = false
	if field_mode and _touch_mode and _field_pad != null:
		_field_pad.call(&"present_execution_offer", execute)
		_field_pad.call(&"hint_melee", teach)
		_field_execute_folded = execute and _can_fold_execute()
	prompt_label.text = text
	prompt_label.visible = not text.is_empty() and not _field_execute_folded
	if field_mode and prompt_label.visible:
		_place_field_prompt(execute)


# ---------- Objective marker and edge arrow (both read ObjectiveState) ----------

## Reserve the whole action cluster, including the intermittent interact slot.
## Refresh only on layout changes. The field lesson also supports 16:9 touch.
func set_field_marker_clearance(cluster: Rect2, stick: Vector2, radius: float, safe: Vector4, clearance: float) -> void:
	_field_actions = cluster.grow(48.0)
	_bearing_clearance = clearance
	_field_stick = Rect2(stick - Vector2.ONE * radius, Vector2.ONE * radius * 2.0).grow(48.0)
	var center: Vector2 = get_viewport_rect().size * 0.5
	_stick_clearance = center.distance_to(center.clamp(_field_stick.position, _field_stick.end))
	_field_safe = safe


func _field_arrow_position(pos: Vector2, view: Vector2) -> Vector2:
	var inset: Vector4 = _field_safe
	var left: float = 72.0 + inset.x
	pos.y = clampf(pos.y, 126.0 + inset.y, view.y - 210.0 - inset.w)
	pos.x = clampf(pos.x, left, view.x - 72.0 - inset.z)
	# A lateral ticket sits above the stick, clear of the hit arc. As the
	# target turns behind us, walk the top and inside edges continuously.
	var right: float = _field_stick.end.x + RouteTag.REACH
	var top: float = maxf(126.0 + inset.y, _field_stick.position.y - RouteTag.REACH)
	if left < right and right < view.x * 0.5 and pos.x < right and pos.y > top:
		var width: float = right - left
		var travel: float = (pos.x - left) / width * (width + pos.y - top)
		pos = Vector2(minf(left + travel, right), top + maxf(0.0, travel - width))
	if pos.x > _field_actions.position.x:
		var room: bool = _field_actions.position.x >= view.x * 0.5 + RouteTag.SIDE_ROOM
		if room or absf(pos.y - view.y * 0.5) >= RouteTag.SIDE_ROOM:
			pos.x = _field_actions.position.x
		else:
			# Narrower phones lack room between the reticle and the buttons.
			# Measure the gap above the controls, including the top inset.
			pos = Vector2(view.x - inset.z - 164.0, _field_actions.position.y + 4.0)
	return pos


## Screen state of the objective: {"visible": on-screen point, "point": Vector2, "dir": Vector2, "distance": float}.
func objective_screen_state() -> Dictionary:
	var state := {"has_target": false, "on_screen": false, "point": Vector2.ZERO, "dir": Vector2.ZERO, "distance": 0.0}
	if objective == null or not objective.has_target() or player == null:
		return state
	if field_mode and objective.target.has_method(&"is_alive"):
		if objective.target.is_queued_for_deletion() or not objective.target.is_alive():
			return state
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return state
	var world: Vector3 = objective.target_position()
	state.has_target = true
	state.distance = player.global_position.distance_to(world)
	var rect := get_viewport_rect()
	var behind := cam.is_position_behind(world)
	# A waypoint exactly beside the camera has no screen projection. Its edge
	# arrow already uses the local direction below.
	var screen: Vector2 = Vector2.ZERO if behind else cam.unproject_position(world)
	var inside := not behind and rect.grow(-24.0).has_point(screen)
	if inside and field_mode and _touch_mode and screen.distance_to(rect.size * 0.5) > 90.0:
		var icon: Vector2 = screen - Vector2(0, 38)
		var right: bool = screen.x > _field_actions.position.x and screen.y >= _field_actions.position.y
		inside = not (right or _field_stick.has_point(screen) or _field_stick.has_point(icon))
	state.on_screen = inside
	state.point = screen
	var center := rect.size * 0.5
	var local := cam.global_transform.affine_inverse() * world
	var dir := Vector2(local.x, -local.y)
	if dir.length() < 0.001:
		dir = Vector2(0, -1)
	state.dir = dir.normalized()
	if not inside and not behind:
		state.dir = (screen - center).normalized()
	return state


func _draw_marker() -> void:
	var s := objective_screen_state()
	if not s.has_target or not s.on_screen:
		return
	if field_mode:
		Waypoint.paint(self, marker, s, s.point)
		return
	var p: Vector2 = s.point
	var color: Color = HintIcon.CYAN
	var kind: StringName = HintIcon.objective_kind(objective.step_id) if objective != null else &"info"
	var pulse := _objective_pulse_left / 0.44 if _objective_pulse_left > 0.0 else 0.0
	var icon_center := p + Vector2(0, -38.0)
	icon_center.y = maxf(icon_center.y, 28.0)
	marker.draw_line(p + Vector2(0, -22), icon_center + Vector2(0, 13), Color(color, 0.62), 1.2, true)
	marker.draw_circle(icon_center, 13.0 + 1.5 * pulse, Color(0.02, 0.06, 0.08, 0.84), true, -1.0, true)
	marker.draw_arc(icon_center, 13.0 + 1.5 * pulse, 0.0, TAU, 28, Color(color, 0.92), 1.4, true)
	HintIcon.paint(marker, icon_center, 18.0, kind, color, 1.7)
	if pulse > 0.0:
		marker.draw_arc(icon_center, 17.0 + 17.0 * (1.0 - pulse), 0.0, TAU, 28, Color(color, 0.5 * pulse), 1.5, true)
	var font := UiKit.font("serif")
	marker.draw_string(font, p + Vector2(-40, 24), "%d m" % roundi(float(s.distance)), HORIZONTAL_ALIGNMENT_CENTER, 80, 16, Color(color, 0.92))


func _draw_edge_arrow() -> void:
	var s := objective_screen_state()
	edge_arrow.set_meta(&"shown", false)
	if not s.has_target or s.on_screen:
		return
	var rect := get_viewport_rect().size
	var center := rect * 0.5
	var dir: Vector2 = s.dir
	if field_mode:
		dir = RouteTag.bearing(get_viewport().get_camera_3d(), objective.target_position(), dir)
		s.dir = dir
	var half := center - Vector2(72, 72)
	var scale := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	var pos := center + dir * scale
	if field_mode and _touch_mode:
		pos = _field_arrow_position(pos, rect)
	if field_mode:
		pos = Waypoint.paint(self, edge_arrow, s, pos)
		if pos.is_finite():
			edge_arrow.set_meta(&"shown", true)
			edge_arrow.set_meta(&"position", pos)
			edge_arrow.set_meta(&"direction", dir)
		return
	var color: Color = HintIcon.CYAN
	var kind: StringName = HintIcon.objective_kind(objective.step_id) if objective != null else &"info"
	var side := Vector2(-dir.y, dir.x)
	edge_arrow.draw_circle(pos, 18.0, Color(0.02, 0.06, 0.08, 0.84), true, -1.0, true)
	edge_arrow.draw_arc(pos, 18.0, 0.0, TAU, 28, Color(color, 0.92), 1.4, true)
	HintIcon.paint(edge_arrow, pos, 22.0, kind, color, 1.8)
	var base := pos + dir * 21.0
	edge_arrow.draw_colored_polygon(PackedVector2Array([pos + dir * 32.0, base + side * 7.0, base - side * 7.0]), color)
	var font := UiKit.font("serif")
	edge_arrow.draw_string(font, pos - dir * 46.0 + Vector2(-40, 6), "%d m" % roundi(float(s.distance)), HORIZONTAL_ALIGNMENT_CENTER, 80, 16, Color(color, 0.92))
	edge_arrow.set_meta(&"shown", true)
	edge_arrow.set_meta(&"position", pos)
	edge_arrow.set_meta(&"direction", dir)


func _on_field_visibility() -> void:
	if not is_visible_in_tree():
		_interrupt_field()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED]:
		_interrupt_field()


func _interrupt_field() -> void:
	if field_mode and is_node_ready():
		_arcs.clear()
		damage_layer.queue_redraw()
		hit_marker.dismiss()
		_field_confirmable = 0
		field_offer = null
		field_interrupted.emit()


func field_bearing_radius(view: Vector2, heading: float) -> float:
	var reach := FieldBearing.radius_for(
			view, heading, _bearing_clearance if _touch_mode else INF,
			_stick_clearance if _touch_mode else INF
	)
	var down := sin(heading)
	if down <= 0.0 or not _touch_mode:
		return reach
	var readout := get_node_or_null(^"../ImpactReadout")
	if readout == null:
		return reach
	var guide: Rect2 = readout._guide_bounds()
	if not guide.has_area() or guide.position.y <= view.y * 0.5:
		return reach
	# Keep the rear tooth and both split ends above the visible lesson strip.
	var extent := maxf(24.0 * down, 14.0 * down + 36.0 * absf(cos(heading)))
	var space := guide.position.y - view.y * 0.5 - extent - 5.0
	return minf(reach, maxf(view.y * 0.09 + 12.0, space / down))


func _draw_damage_arcs() -> void:
	if player == null or _arcs.is_empty():
		return
	var rect := get_viewport_rect().size
	var center := rect * 0.5
	var radius := minf(rect.x, rect.y) * 0.36
	var cam := get_viewport().get_camera_3d()
	for arc in _arcs:
		var d: Vector3 = arc.dir
		if field_mode:
			var heading: float = FieldBearing.bearing(cam.global_basis.z if cam else Vector3.BACK, d)
			var reach := field_bearing_radius(rect, heading)
			FieldBearing.paint(
					damage_layer, center, heading, reach, arc, _motion_scale,
					_field_pad if _touch_mode else null
			)
			continue
		var local := cam.global_basis.inverse() * d if cam else d
		var angle := atan2(local.x, -local.z) - PI * 0.5
		var alpha := clampf(float(arc.left) / damage_arc_time, 0.0, 1.0)
		damage_layer.draw_arc(center, radius, angle - 0.35, angle + 0.35, 24, Color(1, 0.08, 0.1, 0.85 * alpha), 10.0, true)


func _refresh_captions() -> void:
	floor_caption.text = GameText.text("hud.floor", "Floor", {})
	score_caption.text = GameText.text("hud.score", "Score", {})
	health_caption.text = GameText.text("hud.health", "Health", {})
	battery_caption.text = GameText.text("hud.overclock", "Overclock", {})
	rotate_label.text = GameText.text("hud.rotate", "Please play in landscape", {})
