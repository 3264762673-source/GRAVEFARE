extends SceneTree
## IMP-09 visual polish checks: badge/card depth and size, opaque segmented battery with a ready
## state, selected weapon-row outline/marker and larger icons, typed notice colors/icon fallback,
## and the chapter-2 bar's layered surface plus titled percent/seconds battery.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_ui_polish.gd --label IMP-09 --headless

const Util = preload("res://tests/doom/check_util.gd")
const UiBox = preload("res://ui/ui_box.gd")
const PushNotice = preload("res://game/hud/push_notice.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var hud: Control = game.get_node("HudLayer/Hud")
	var player: Node3D = game.get("player")
	var weapons: Node = player.get("weapons")
	await u.frames(3)

	var badge: Control = hud.get_node("%Badge")
	var card: PanelContainer = hud.get_node("%PortraitPanel")
	var card_style := card.get_theme_stylebox("panel") as UiBox
	u.check(badge.size.x >= 130.0 and card.size.x >= 126.0, "chapter-1 badge grows to a 130+ card")
	u.check(card_style != null and card_style.depth >= 2.0 and card_style.shadow_size >= 5.0, "badge card has depth and a soft shadow")
	u.check(card_style != null and card_style.radius >= 5.0 and card_style.ring_color.a > 0.0, "badge card has rounded corners and an inner ring")
	u.check((hud.get_node("%BadgeBandLabel") as Label).text.contains("ACCESS"), "badge band keeps the ACCESS title")
	u.check((hud.get_node("%BarBadgeBandLabel") as Label).text.contains("ACCESS"), "chapter-2 badge keeps the ACCESS title")

	var battery: Control = hud.get_node("%Battery")
	var ready := battery.get_node("ReadyLabel") as Label
	player.set("overclock", 0.0)
	await u.frames(2)
	u.check(bool(battery.call(&"base_is_opaque")), "empty battery uses an opaque base")
	u.check(not ready.visible and float(battery.call(&"fill_ratio")) <= 0.001, "empty battery hides the ready label")
	player.set("overclock", 100.0)
	await u.frames(2)
	u.check(bool(battery.call(&"is_full")) and ready.visible, "full battery shows the ready label")
	u.check(int(battery.call(&"vertical_segments")) >= 6, "vertical battery is split into charge segments")
	var flow_before := float(battery.call(&"flow_phase"))
	await u.frames(4)
	u.check(not is_equal_approx(flow_before, float(battery.call(&"flow_phase"))), "full battery keeps its charge highlight flowing")
	player.call(&"start_overclock")
	await u.frames(2)
	u.check(not ready.visible and bool(battery.call(&"is_active")), "ready label hides while the battery drains")
	player.call(&"_update_overclock", 999.0)
	await u.frames(2)
	player.set("overclock", 0.0)
	await u.frames(2)

	var list: Control = hud.get_node("%WeaponList")
	u.check(bool(list.call(&"row_marker_visible", 0)) and bool(list.call(&"row_highlighted", 0)), "current weapon row has a marker and plate")
	u.check((list.call(&"row_plate_outline_color", 0) as Color).a > 0.5, "current weapon plate uses a chapter-color outline")
	var marker_color: Color = list.call(&"row_marker_color", 0)
	u.check(marker_color.a > 0.5, "current weapon marker is visible")
	u.check((list.call(&"row_icon_size", 0) as Vector2).x >= 56.0, "weapon line icon is enlarged")
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"select_slot", 4)
	await u.frames(2)
	u.check(bool(list.call(&"row_marker_visible", 1)) and not bool(list.call(&"row_marker_visible", 0)), "marker moves to the held rifle row")
	u.check(float(list.call(&"switch_pulse_strength")) > 0.2, "weapon row animates on the switch")

	var card_notice: PanelContainer = hud.get_node("%NotificationCard")
	var notice_style := card_notice.get_theme_stylebox("panel") as UiBox
	u.check(notice_style != null and notice_style.radius >= 10.0 and notice_style.shadow_size >= 4.0, "push card has a rounded soft-shadow surface")
	u.check(String(PushNotice.icon_for_type(&"unknown")) == "dot", "unknown notice type has a neutral dot icon, not a question mark")
	u.check(String(PushNotice.icon_for_type(&"hint")) == "info", "teaching notices use an info icon")
	u.check(PushNotice.color_for_type(&"secret") != PushNotice.color_for_type(&"token"), "notice types use distinct colors")

	var status: PanelContainer = hud.get_node("%StatusBar")
	var status_style := status.get_theme_stylebox("panel") as UiBox
	var well_style := (hud.get_node("%BadgeWell") as PanelContainer).get_theme_stylebox("panel") as UiBox
	u.check(status_style != null and status_style.depth >= 3.0 and status_style.shadow_size >= 4.0, "chapter-2 bar has a layered gun-metal bevel")
	u.check(well_style != null and well_style.depth >= 3.0 and well_style.outline_color.a > 0.2, "chapter-2 badge sits in a recessed well")

	game.call(&"start_level", load("res://game/levels/C2M1.tscn"))
	await u.frames(5)
	u.check((hud.get_node("%BatteryCaption") as Label).text == "超频", "chapter-2 battery has an overclock caption")
	player.set("overclock", 62.0)
	await u.frames(2)
	u.check((hud.get_node("%BarBatteryValue") as Label).text == "62%", "chapter-2 battery shows the gauge percentage")
	u.check(int(hud.get_node("%BarBattery").call(&"lit_segments")) == 8, "chapter-2 battery lights 8/12 at 62%")
	player.set("overclock", 100.0)
	await u.frames(2)
	player.call(&"start_overclock")
	await u.frames(2)
	u.check((hud.get_node("%BarBatteryValue") as Label).text.ends_with("s"), "chapter-2 battery switches to remaining seconds")
	u.finish("M1_UI_POLISH_RESULT")
