extends Node3D

const PLAYER := preload("Player.tscn")
const LocalPlayer := preload("player.gd")
var session: GameSession
var server: Node
var controls: PlayerControls
var progress: WorldPersistence
var leaving := false
var status: Label
var population: Label
var save_status: Label
var save_text := "offline"
var server_mode := OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()
var playable := false

func _enter_tree() -> void:
	if not server_mode:
		GameWave.set_play_state(GameWave.PlayState.WAITING)

func _ready() -> void:
	# The Platform autoload can initialize after the first _enter_tree().
	if not server_mode:
		GameWave.set_play_state(GameWave.PlayState.WAITING)
	get_tree().auto_accept_quit = false
	if "--save-progress" in OS.get_cmdline_user_args():
		progress = WorldPersistence.new()
		progress.name = "Progress" # Identical RPC path on both endpoints.
		progress.store_name = "guide_first_3d_v1"
		# The preloaded scene anchors this example even in copied/derived callers.
		if server_mode: progress.adapter = load(PLAYER.resource_path.get_base_dir().path_join("progress_adapter.gd")).new()
		add_child(progress)
	if server_mode:
		add_to_group(&"first_3d_server")
		var options := {"player_scene": PLAYER}
		if progress != null: options["world_state"] = progress
		server = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, options)
		if server == null:
			push_error("First 3D server startup failed; inspect SDK diagnostics")
			get_tree().quit(1)
			return
		server.listening.connect(func() -> void: print("FIRST_3D_SERVER_READY"))
		server.failed.connect(_failure)
	else:
		_build_hud()
		if progress != null:
			# Position save status; coins come from the wallet, not this record.
			progress.progress_changed.connect(func(text: String, _value: int) -> void:
				save_text = text
				_show_save())
			var refresh := Timer.new()
			refresh.wait_time = 0.2
			refresh.autostart = true
			refresh.timeout.connect(_show_save)
			add_child(refresh)
		join_game()

func join_game() -> void:
	if is_instance_valid(session) or leaving: return
	session = GameSession.start(self, {"player_scene": PLAYER})
	if session == null:
		status.text = GameSession.last_start_error()
		return
	var camera_options := PlayerControlsConfig.cross_platform()
	if "--equipment-demo" in OS.get_cmdline_user_args():
		camera_options = preload("wide_camera.gd").new()
	controls = PlayerControls.attach(session, camera_options)
	if controls == null: push_error("First 3D controls could not attach")
	status.text = "Joining..."
	session.on_ready.connect(func(_context: GameSessionContext) -> void:
		status.text = "Waiting for character..."
		print("FIRST_3D_READY")
		if progress != null: progress.request_progress())
	session.on_failed.connect(_failure)
	session.online_count_changed.connect(func(count: int) -> void:
		population.text = "Players: %d" % count)

func _can_play() -> bool:
	var player := MoveSync.mine() as LocalPlayer
	if player == null or not player.is_gameplay_ready() or player.dead or not is_instance_valid(controls):
		return false
	# The local model also freezes movement until the server applies Restore.
	var state := player.canonical_state()
	return state != null and state.progress_ready and state.entry_active

func _process(_delta: float) -> void:
	if leaving or not is_instance_valid(session) or not session.is_ready():
		return
	var ready_now := _can_play()
	if playable == ready_now:
		return
	playable = ready_now
	status.text = "Ready | WASD or left stick move, right-drag or right stick look" if playable else "Waiting for character..."
	GameWave.set_play_state(GameWave.PlayState.PLAYING if playable else GameWave.PlayState.WAITING)

func _failure(result: SessionResult) -> void:
	if not server_mode:
		playable = false
		GameWave.set_play_state(GameWave.PlayState.WAITING)
	push_error(result.code + ": " + result.message())
	if status != null: status.text = result.code + ": " + result.message()

func leave_game() -> void:
	if leaving or not is_instance_valid(session): return
	leaving = true
	playable = false
	status.text = "Leaving..."
	if is_instance_valid(controls): controls.set_suspended(true)
	var departure := session.leave()
	GameWave.set_play_state(GameWave.PlayState.WAITING)
	var result: SessionResult = await departure.wait_for_result()
	session = null
	controls = null
	leaving = false
	population.text = "Offline"
	if result == null: status.text = "Departure unconfirmed"
	elif not result.ok: _failure(result)
	else: status.text = "Left. Press Join to return."
	if progress != null: progress.clear_progress()

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST or leaving: return
	if is_instance_valid(server):
		server.stop()
		if progress != null and not await progress.flush():
			push_error("Save unconfirmed; inspect server diagnostics")
	else:
		await leave_game()
	get_tree().quit()

func _exit_tree() -> void:
	if is_instance_valid(session): session.close()
	if not server_mode:
		GameWave.set_play_state(GameWave.PlayState.PLAYING)

## Client: only coins the wallet confirmed are shown; a collected coin waits for its
## update, and an unread wallet shows "?" rather than a confirmed 0.
func _show_save() -> void:
	var actor := MoveSync.mine()
	var saved: int = actor.saved_coins if actor != null and "saved_coins" in actor else 0
	var known: bool = actor.wallet_known if actor != null and "wallet_known" in actor else true
	save_status.text = "Save: %s | Coins: %s" % [save_text, str(saved) if known else "?"]

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var margin := MarginContainer.new()
	margin.position = Vector2(20, 20)
	layer.add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	status = Label.new()
	column.add_child(status)
	population = Label.new()
	column.add_child(population)
	save_status = Label.new()
	save_status.text = "Saves disabled | Gold marker: one sample coin per player"
	column.add_child(save_status)
	var buttons := HBoxContainer.new()
	column.add_child(buttons)
	var join_button := Button.new()
	join_button.text = "Join"
	join_button.pressed.connect(join_game)
	buttons.add_child(join_button)
	var leave_button := Button.new()
	leave_button.text = "Leave"
	leave_button.pressed.connect(leave_game)
	buttons.add_child(leave_button)
