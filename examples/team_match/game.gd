extends RoomGame

var _run: RoomRun
var _server: SessionServer
var _remaining := 30.0
var _deadline := 0
var _refresh := 0.0
var _spawned: Dictionary[int, bool] = {}
var _moved := false
var _controller: Node
var _last_teams: Dictionary[int, int] = {}

func start(run: RoomRun) -> void:
	_run = run
	_controller = get_tree().get_first_node_in_group("team_match_server")
	_server = _controller.server
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--round-seconds="): _remaining = maxf(0.5, float(argument.get_slice("=", 1)))
	_deadline = Time.get_ticks_msec() + int(_remaining * 1000.0)
	print("TEAM_MATCH_STARTED " + run.id)

func _process(delta: float) -> void:
	if _run == null: return
	if Time.get_ticks_msec() >= _deadline:
		completed.emit(RoomOutcome.new("time_limit", {"teams": 2, "players_per_team": 5}))
		return
	# Bindings and presentation are discrete state, not physics-frame work.
	_refresh += delta
	if _refresh < 0.1: return
	_refresh = 0.0
	var teams: Dictionary[int, int] = {}
	var changed := false
	var peers: Dictionary[GamePlayer, int] = {}
	for peer: int in multiplayer.get_peers():
		var player := _server.player_for_peer(peer)
		if player != null: peers[player] = peer
	var map := _run.view().map_id
	# This also restores game-owned team/spawn state for a replacement actor.
	for team in range(1, 3):
		var index := 0
		for player: GamePlayer in _run.players(team):
			var actor := _server.character(player)
			if actor != null and peers.has(player) and _server.map_of(player) == map:
				teams[peers[player]] = team
				if not _spawned.has(actor.get_instance_id()):
					actor.position = Vector2(150 if team == 1 else 770, 210 + index * 55)
					_spawned[actor.get_instance_id()] = true
					changed = true
				elif not _moved and actor.authoritative_input_distance > 20.0:
					_moved = true
					print("TEAM_MATCH_AUTHORITATIVE_MOVEMENT")
			index += 1
	if changed or teams != _last_teams:
		_last_teams = teams.duplicate()
		for peer: int in teams: _controller.team_baseline.rpc_id(peer, _run.id, teams)

func stop() -> void:
	_run = null
	super.stop()
