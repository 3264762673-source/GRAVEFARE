extends "res://examples/rooms/main.gd"

## Reuse the optional room UI; team selection and lifecycle stay inside the SDK.
var _teams: Dictionary[int, int] = {}
var _team_run := ""

func _enter_tree() -> void:
	# This authoritative arena uses snapshot sync. The SDK's explicit CLI mode
	# override remains available for separate rollback experiments.
	ProjectSettings.set_setting("platform_sdk/move_sync/mode", "snapshot")
	super._enter_tree()

func _ready() -> void:
	super._ready()
	if session != null:
		for button: Button in _buttons:
			if button.text == "Quick match": button.text = "Quick match 5v5"
		session.on_ready.connect(func(_context: GameSessionContext) -> void:
			_status.text = "5v5 lobby. Queue solo, or create/join a party of up to five; Ready, then host queues."
			if "--auto-queue" in OS.get_cmdline_user_args(): _enqueue())
		session.rooms.run_ready.connect(func(_run: RoomRunView) -> void: print("TEAM_BROWSER_STARTED"))
		session.rooms.return_completed.connect(func(result: RoomResult) -> void:
			if result.ok: print("TEAM_BROWSER_RETURNED"))

func team_for_peer(peer: int) -> int:
	var run := session.rooms.current_run if session != null else null
	return _teams.get(peer, 0) if run != null and run.id == _team_run else 0

## Game-owned discrete presentation state, kept out of movement interpolation.
@rpc("authority", "call_remote", "reliable")
func team_baseline(run_id: String, teams: Dictionary) -> void:
	if session == null or session.rooms.current_run == null or session.rooms.current_run.id != run_id or teams.size() > 64: return
	var checked: Dictionary[int, int] = {}
	for peer: Variant in teams:
		if not peer is int or peer < 2 or not teams[peer] is int or teams[peer] < 1 or teams[peer] > 2: return
		checked[peer] = teams[peer]
	_teams = checked
	_team_run = run_id

func _room_changed(room: RoomView) -> void:
	super._room_changed(room)
	if room == null: return
	var blue := 0
	var red := 0
	for member: RoomMember in room.members:
		if member.team == 1: blue += 1
		elif member.team == 2: red += 1
	if blue + red > 0: _members.text = "Blue %d/5   Red %d/5   |   %s" % [blue, red, RoomView.Phase.keys()[room.phase]]
