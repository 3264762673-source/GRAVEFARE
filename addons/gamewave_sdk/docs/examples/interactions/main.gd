extends Node
## Minimal shared pickup: game owns consumption; SDK owns targeting and receipts.
const PLAYER := preload("res://addons/gamewave_sdk/docs/examples/interactions/player.tscn")
const PICKUP := preload("res://addons/gamewave_sdk/docs/examples/interactions/pickup.tscn")
var server: Node
var session: GameSession
var pickup := 0

func _ready() -> void:
	var options := {"player_scene": PLAYER, "interactions": true}
	if "--server" in OS.get_cmdline_user_args():
		options.entry = func(_peer: int, _saved: MapEntry) -> MapEntry: return MapEntry.new("field", {})
		server = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, options)
		server.open_map("field", Node3D.new())
		server.listening.connect(_spawn_pickup)
	else:
		session = GameSession.start(self, options)
		session.transfer_started.connect(func(transfer: MapTransfer) -> void:
			if transfer.scene_required: transfer.ready(Node3D.new()))

## Bind this to the game's InputMap action after its menu/chat input gate.
func collect() -> SessionOperation:
	return session.interactions.request(session.interactions.current_offer)

func _spawn_pickup() -> void:
	var state := preload("motion.gd").State.new()
	state.position = Vector3(1, 0, 0)
	var result: Variant = await server.spawn("field", PICKUP, state).wait_for_result()
	if result.ok: pickup = result.entity.id
	else: push_error("Shared pickup spawn failed: " + result.code)
