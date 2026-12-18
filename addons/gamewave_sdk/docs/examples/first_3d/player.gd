extends Player3D

## Game-owned Player. Typed owns simulation; the optional lifecycle owns appearance.
const Sword := preload("sword.gd")
var equipment: CharacterEquipment
var alternate := false
const Model := preload("player_model.gd")
const Wallet := preload("wallet.gd")
const WalletSync := preload("wallet_sync.gd")
@onready var binding: EntitySync = $EntitySync
## Coins collected in this session, including any not saved yet.
var coins: int:
	get:
		var state := canonical_state()
		return state.coins if state != null else 0
## Coins the wallet Player Store confirmed. Show this one as the saved count.
var saved_coins: int:
	get:
		var state := canonical_state()
		return state.saved_coins if state != null else 0
## False while the wallet could not be read: then saved_coins is not a confirmed 0.
var wallet_known: bool:
	get:
		var state := canonical_state()
		return state.wallet_known if state != null else true
var progress_ready: bool = false
var _saves := false
## Server, with saving enabled: wallet reads, saves and retries (wallet_sync.gd).
var _wallet: WalletSync


func _ready() -> void:
	definition = CharacterDefinition.new()
	var error := definition.use_fixed_appearance(HeimdallAvatarProvider.MODEL_ID)
	if error != OK:
		push_error(error_string(error))
		return
	definition.run_animation_threshold = (HeimdallAvatarProvider.WALK_REFERENCE_SPEED + HeimdallAvatarProvider.RUN_REFERENCE_SPEED) * 0.5
	_saves = "--save-progress" in OS.get_cmdline_user_args()
	progress_ready = not _saves
	if "--equipment-demo" in OS.get_cmdline_user_args():
		if definition.register_provider("first3d.humanoid.alt", HeimdallAvatarProvider) != OK:
			push_error("Could not register the alternate equipment demo appearance")
			return
		definition.appearance_source = CharacterDefinition.AppearanceSource.GAME
	super()
	if multiplayer.is_server() and progress_ready: restore_progress.call_deferred(null)
	if "--equipment-demo" in OS.get_cmdline_user_args():
		_setup_equipment_demo()

func _setup_equipment_demo() -> void:
	if multiplayer.is_server():
		_change_appearance()
		var timer := Timer.new()
		timer.wait_time = 8.0
		timer.timeout.connect(_change_appearance)
		add_child(timer)
		timer.start()
		return
	# Each client equips every rendered Character, including remote players.
	equipment = CharacterEquipment.attach(self)
	if equipment == null:
		push_error("Equipment could not attach")
		return
	equipment.unavailable.connect(func(slot: String) -> void:
		print("Equipment pending or unsupported: ", slot))
	var error := equipment.set_item("RightHand", Sword.create)
	if error != OK: push_error("Sword selection failed: " + error_string(error))

func _change_appearance() -> void:
	var model := HeimdallAvatarProvider.MODEL_ID if alternate else "first3d.humanoid.alt"
	var next := CharacterDescription.from_wire({"kind": "factory", "model_id": model, "parameters": {}})
	alternate = not alternate
	var error := set_appearance(next)
	if error != OK: push_error("Appearance change failed: " + error_string(error))

func _server() -> Node:
	var host := get_tree().get_first_node_in_group(&"first_3d_server")
	if host == null: return null
	var authority: Variant = host.server
	return authority if authority is Node and is_instance_of(authority, load("res://addons/gamewave_sdk/session/session_server.gd")) else null

func canonical_state() -> Model.State:
	if binding == null or binding.reference == null: return null
	if multiplayer.is_server():
		var server := _server()
		return server.entity_state(binding.reference) as Model.State if server != null else null
	return binding.presented_state() as Model.State

## Server: WorldPersistence supplies the saved position; the wallet supplies coins.
func restore_progress(saved: RefCounted) -> void:
	progress_ready = false
	var server := _server()
	if server == null or binding.reference == null: return
	var command := Model.Restore.new()
	if saved != null: command.position = saved.position
	if _saves:
		_wallet = WalletSync.new()
		if saved != null and saved.legacy_coins > 0: _wallet.legacy = saved
		var count := await _wallet.run(_wallet_store(), false)
		if not is_inside_tree(): return
		# An unconfirmed wallet is not a confirmed 0: the HUD shows "?" and it is read again.
		command.coins = maxi(count, 0)
		command.wallet_known = count >= 0
	var result: SessionResult = await server.command(binding.reference, command).wait_for_result()
	if _wallet != null: _wallet.finish(result.ok)
	if not is_inside_tree(): return
	progress_ready = result.ok
	if not result.ok: push_error("Progress restore failed: " + result.code)

## Server: save a collected coin now instead of at the next position checkpoint;
## read the wallet again while it is unknown or a version 1 coin still has to move.
func _physics_process(_delta: float) -> void:
	if _wallet == null or not multiplayer.is_server() or not _wallet.can_run(Time.get_ticks_msec()): return
	var state := canonical_state()
	if state == null or not state.progress_ready: return
	if state.coins > state.saved_coins: _sync_wallet(true)
	elif not state.wallet_known or _wallet.legacy != null: _sync_wallet(false)

## The one path for every later wallet call: run it, publish a confirmed count, finish.
func _sync_wallet(collect: bool) -> void:
	var count := await _wallet.run(_wallet_store(), collect)
	var published := false
	if count >= 0 and is_inside_tree() and binding.reference != null:
		var command := Model.CoinSaved.new()
		command.coins = count
		var server := _server()
		if server != null:
			var applied: SessionResult = await server.command(binding.reference, command).wait_for_result()
			published = applied.ok
	_wallet.finish(published)

## The verified player's wallet handle, or null when the player cannot be resolved now.
func _wallet_store() -> RefCounted:
	var server := _server()
	var account: RefCounted = server.player_for_peer(MoveSync.peer_of(self)) if server != null else null
	return account.get_store(Wallet.STORE) if account != null else null
