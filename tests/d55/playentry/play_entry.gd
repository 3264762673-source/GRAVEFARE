extends Node
## Editor-only standalone mission selector. It never writes player input.

const MAPS := {
	"M6": "res://game/d55/m6_ashen_causeway/D55AshenCauseway.tscn",
	"M7": "res://game/d55/m7_silent_arsenal/D55SilentArsenal.tscn",
	"M8": "res://game/d55/m8_siege_lift/D55SiegeLift.tscn",
	"M9": "res://game/d55/m9_broodheart/D55Broodheart.tscn",
}

@export_enum("M6", "M7", "M8", "M9") var mission: String = "M6"

var boot_ms: int
var entry_ms: int
var playable: bool = false
var _started_ms: int


func _enter_tree() -> void:
	_started_ms = Time.get_ticks_msec()
	# Parent enters before the GameSettings child's first load. Manual runs keep
	# their own settings; engine checks get a fresh file in each check's directory.
	var out_dir := OS.get_environment("CHECK_OUT")
	var path := "user://d55_playentry_manual.cfg"
	if not out_dir.is_empty():
		path = out_dir.path_join("d55_playentry.cfg")
	$GameRoot/GameSettings.set(&"path", path)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mission="):
			mission = arg.trim_prefix("--mission=")
	if not MAPS.has(mission):
		push_error("D55_PLAYENTRY: select M6, M7, M8 or M9")
		get_tree().quit(2)
		return
	var game: Node = $GameRoot
	var menus: Control = $GameRoot/MenuLayer/Menus
	# boot_loading() clears when the veil starts fading, not when it is gone.
	while game.call(&"boot_loading") or game.has_node(^"BootVeil"):
		await get_tree().process_frame
	if not menus.call(&"v2_menu_visible"):
		push_error("D55_PLAYENTRY: expected a ready main menu (do not use --quickstart)")
		get_tree().quit(2)
		return
	var enter_ms := Time.get_ticks_msec()
	boot_ms = enter_ms - _started_ms
	menus.call(&"hide_all")
	# The real map-start handler unpauses, binds the HUD, spawns the player,
	# starts the mission and captures the mouse. No campaign slot is selected.
	menus.emit_signal(&"start_requested", &"root", MAPS[mission])
	await RenderingServer.frame_post_draw
	entry_ms = Time.get_ticks_msec() - enter_ms
	playable = true
	print(
			"D55_PLAYENTRY_READY mission=%s boot_ms=%d entry_draw_ms=%d"
			% [mission, boot_ms, entry_ms]
	)
