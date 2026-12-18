extends RefCounted

## Server-owned account that receives a settlement total in one atomic command.

## Example policy cap for balances, settlement numbers and amounts: 2^53 - 1, the
## IEEE-754 binary64 safe-integer limit.
const MAX_VALUE := 9007199254740991

class State extends MotionState3D:
	## Settled total.
	var balance: int = 0
	## Last applied settlement; an older or repeated number is refused.
	var settled_id: int = 0

class Settle extends SimCommand:
	## Next settlement number: the State's settled_id plus one.
	var settlement_id: int = 0
	## Total to add; never negative.
	var amount: int = 0

static func apply_command(state: State, command: SimCommand, _step: SimulationStep) -> Error:
	if not command is Settle:
		return ERR_INVALID_PARAMETER
	# Validate everything before changing anything: a refusal leaves State as it was.
	if command.amount < 0 or command.amount > MAX_VALUE - state.balance:
		return ERR_INVALID_PARAMETER
	if command.settlement_id <= state.settled_id or command.settlement_id > MAX_VALUE:
		return ERR_ALREADY_EXISTS
	state.balance += command.amount
	state.settled_id = command.settlement_id
	return OK
