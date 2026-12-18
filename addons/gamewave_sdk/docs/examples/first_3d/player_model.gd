extends RefCounted

## Game-owned simulation. No Nodes, wall clock, input polling or persistence IO.
class State extends PlayerMotion3D.State:
	var coins: int = 0 # Collected in this session, saved or not.
	var saved_coins: int = 0 # Confirmed by the wallet Player Store; the only count shown as saved.
	var wallet_known: bool = true # False while the wallet could not be read: saved_coins is not a confirmed 0.
	var progress_ready: bool = false

	## Use the movement speeds authored for the installed humanoid.
	func _init() -> void:
		walk_speed = 3.3
		run_speed = 6.6

class Controls extends PlayerMotion3D.Controls:
	pass

class Restore extends SimCommand:
	var position: Vector3 = Vector3.ZERO
	@export_range(0, 1) var coins: int = 0
	var wallet_known: bool = true

## Server-only: the wallet update for a collected coin was confirmed.
class CoinSaved extends SimCommand:
	@export_range(0, 1) var coins: int = 0

static func command_types() -> Array[Script]:
	return [PlayerMotion3D.Enter, PlayerMotion3D.Stop]

static func validate_controls(controls: Controls) -> Error:
	return PlayerMotion3D.validate_controls(controls)

static func collision_enabled(state: State) -> bool:
	return state.progress_ready and PlayerMotion3D.collision_enabled(state)

static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	if not state.progress_ready: return
	PlayerMotion3D.simulate(state, controls, step)
	if not state.entry_active: return
	# Replaying this rule cannot issue a storage write or award a second coin.
	# The server saves the coin to the wallet outside the simulation (player.gd).
	if state.coins == 0 and state.position.distance_to(Vector3(6, 0, 0)) < 2.0:
		state.coins = 1
	if state.position.y < -10.0:
		state.position = Vector3.ZERO
		state.velocity = Vector3.ZERO

static func apply_command(state: State, command: SimCommand, step: SimulationStep) -> Error:
	if command is Restore:
		if not command.position.is_finite(): return ERR_INVALID_PARAMETER
		state.position = command.position
		state.velocity = Vector3.ZERO
		state.grounded = false
		state.jump_held = false
		state.coins = command.coins
		state.saved_coins = command.coins
		state.wallet_known = command.wallet_known
		state.progress_ready = true
		return OK
	if command is CoinSaved:
		state.saved_coins = command.coins
		state.wallet_known = true
		state.coins = maxi(state.coins, command.coins)
		return OK
	return PlayerMotion3D.apply_command(state, command, step)
