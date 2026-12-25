extends Node2D

## Optional continuous-world demo. All room/transport lifecycle stays in the SDK.
const UIFonts := preload("res://client/ui_fonts.gd")
const PLAYER := preload("res://examples/rooms/Player.tscn")
const ARENA := preload("res://examples/rooms/Arena.tscn")
const GAME := preload("res://examples/rooms/CoopGame.tscn")
@export var player_scene: PackedScene = PLAYER
@export var arena_scene: PackedScene = ARENA
@export var game_scene: PackedScene = GAME
@export var rules_script: Script
@export var mode := "coop"
## Optional release map for global matchmaking; empty creates a private room map.
@export var target_map_id := ""
@export var party_capacity := 4
@export var dedicated_rooms := false
var session: GameSession
var server: Node
var _chat_panel: GameChatPanel
var _status: Label
var _members: Label
var _listing: ItemList
var _buttons: Array[Button] = []
var _listed: Array[RoomSummary] = []
var _selected := ""
var _ready_choice := false
var _arena_visible := false
var _area_room := ""
var _area_occupants: Dictionary[String, bool] = {}
var _elapsed := 0.0

func _enter_tree() -> void:
	UIFonts.disable_theme_system_fallback(ThemeDB.get_project_theme())
	TranslationServer.set_locale(str(ProjectSettings.get_setting("gamewave/ui_locale", "en")))

func _ready() -> void:
	if OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args():
		var rules: RoomRules = rules_script.new(mode, game_scene) if rules_script != null else RoomRules.new(mode, game_scene, 2, party_capacity)
		if dedicated_rooms: rules.execution = RoomRules.Execution.DEDICATED
		if "--global-matchmaking" in OS.get_cmdline_user_args(): rules.global_matchmaking = true
		var options := {"player_scene": player_scene, "rooms": rules}
		if rules.global_matchmaking:
			options["world_transfer_task_scope"] = "RUNTIME_LOCAL"
			options["world_transfer_prepare"] = rules.close_player
		server = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, options)
		if server == null:
			get_tree().quit(1)
			return
		server.listening.connect(func() -> void: print("ROOM_DEMO_SERVER_READY"))
		server.failed.connect(func(result: SessionResult) -> void: push_error(result.code + ": " + result.message()))
		return
	_build_ui()
	session = GameSession.start(self, {"player_scene": player_scene, "room_scenes": {mode: arena_scene}})
	if session == null:
		_status.text = GameSession.last_start_error()
		return
	_chat_panel.bind(session.chat)
	session.on_ready.connect(func(_context: GameSessionContext) -> void: _status.text = "Lobby ready. WASD/arrows move; blue area joins the portal group.")
	session.on_failed.connect(func(result: SessionResult) -> void: _status.text = result.code + ": " + result.message())
	session.rooms.changed.connect(_room_changed)
	session.rooms.run_changed.connect(_run_changed)
	session.rooms.run_ready.connect(func(run: RoomRunView) -> void:
		_status.text = "Playing " + run.id.substr(0, 8) + " — returns after 30 seconds"
		_arena_visible = true
		queue_redraw())
	session.rooms.return_completed.connect(func(result: RoomResult) -> void:
		_show_result(result)
		if result.ok:
			_status.text = "Returned to lobby. Ready for another run."
			_arena_visible = false
			queue_redraw())
	session.matchmaking.changed.connect(func(ticket: String) -> void:
		if not ticket.is_empty(): _status.text = "Queued locally: " + ticket.substr(0, 8))

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var box := VBoxContainer.new()
	box.position = Vector2(25, 15)
	box.size = Vector2(900, 135)
	layer.add_child(box)
	_status = Label.new()
	_status.text = "Connecting..."
	box.add_child(_status)
	_members = Label.new()
	_members.text = "No group"
	box.add_child(_members)
	var row := HBoxContainer.new()
	box.add_child(row)
	_button(row, "Create", _create)
	_button(row, "Refresh", _refresh)
	_button(row, "Join selected", _join)
	_button(row, "Ready / unready", _ready_player)
	_button(row, "Start", _start_run)
	_button(row, "Quick match", _enqueue)
	_button(row, "Cancel queue", _cancel)
	_button(row, "Leave group", _leave)
	_listing = ItemList.new()
	_listing.custom_minimum_size = Vector2(900, 45)
	_listing.item_selected.connect(func(index: int) -> void: _selected = _listed[index].id)
	box.add_child(_listing)
	_chat_panel = GameChatPanel.new()
	layer.add_child(_chat_panel)
	_chat_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_chat_panel.offset_left = 24
	_chat_panel.offset_right = 464
	_chat_panel.offset_top = -324
	_chat_panel.offset_bottom = -24

func _button(row: HBoxContainer, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	row.add_child(button)
	_buttons.append(button)

func _show_result(result: RoomResult) -> bool:
	if not result.ok: _status.text = result.error.code + ": " + result.error.message
	return result.ok
func _create() -> void:
	_show_result(await session.rooms.create(RoomSpec.new(mode, party_capacity)))
func _refresh() -> void:
	var result := await session.rooms.list()
	if not _show_result(result): return
	_listed = result.rooms
	_listing.clear()
	for room: RoomSummary in _listed:
		_listing.add_item("%s  %d/%d  %s" % [room.id.substr(0, 8), room.count, room.capacity, RoomView.Phase.keys()[room.phase]])
func _join() -> void:
	if not _selected.is_empty(): _show_result(await session.rooms.join(_selected))
func _ready_player() -> void:
	var next := not _ready_choice
	if _show_result(await session.rooms.set_ready(next)): _ready_choice = next
func _start_run() -> void:
	_show_result(await session.rooms.request_start())
func _enqueue() -> void:
	_show_result(await session.matchmaking.enqueue(mode, target_map_id))
func _cancel() -> void:
	_show_result(await session.matchmaking.cancel(session.matchmaking.ticket_id))
func _leave() -> void:
	_show_result(await session.rooms.leave())
func _room_changed(room: RoomView) -> void:
	_ready_choice = false
	if room == null:
		_members.text = "No group"
		return
	var names: PackedStringArray = []
	for member: RoomMember in room.members:
		if member.id == session.rooms.member_id: _ready_choice = member.ready
		names.append(member.display_name + (" ready" if member.ready else " waiting") + ("" if member.online else " offline"))
	_members.text = "Group %s [%s] %s" % [room.id.substr(0, 8), RoomView.Phase.keys()[room.phase], ", ".join(names)]
func _run_changed(run: RoomRunView) -> void:
	if run == null: return
	if run.outcome != null: _status.text = "Result: " + run.outcome.reason + "; returning..."

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if is_instance_valid(server):
		# A game-owned authoritative rectangle uses the very same join command.
		if server.rooms != null and _elapsed > 0.1:
			_elapsed = 0.0
			_portal_join()
		return
	if session == null: return
	for button: Button in _buttons: button.disabled = not session.is_ready()
	if session.is_ready():
		var axis := Vector2(float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
			float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
		if get_viewport().gui_get_focus_owner() is LineEdit: axis = Vector2.ZERO
		session.set_input({"move": axis.normalized()})

func _portal_join() -> void:
	# The SDK owns identity; the game checks its actor in an authoritative area.
	for peer: int in multiplayer.get_peers():
		var player: Variant = server.player_for_peer(peer)
		if player == null: continue
		var actor: Node2D = server.character(player) as Node2D
		var inside: bool = actor != null and server.map_of(player) == "main" and Rect2(650, 240, 180, 140).has_point(actor.position)
		if inside and not _area_occupants.has(player.id):
			if _area_room.is_empty():
				var created: RoomResult = server.rooms.create(player, RoomSpec.new(mode, party_capacity))
				if created.ok: _area_room = created.room.id
			else:
				var joined: RoomResult = server.rooms.join(player, _area_room)
				if not joined.ok and joined.error.code == "ROOM_GONE": _area_room = ""
		if inside: _area_occupants[player.id] = true
		else: _area_occupants.erase(player.id)

func _draw() -> void:
	if _arena_visible: return
	draw_rect(Rect2(25, 160, 900, 350), Color(0.06, 0.1, 0.12))
	draw_rect(Rect2(650, 240, 180, 140), Color(0.08, 0.32, 0.6))

func _exit_tree() -> void:
	if is_instance_valid(session): session.close()
	if is_instance_valid(server): server.stop()
