extends SquadRunObject
## Chance shrine: pay normal chest price × 0.6; 50 % chance of a white/green upgrade (design §6),
## at most `uses` times per shrine. Emits chest_opened(self, id) on a win.

var uses_left: int = -1
var tries: int = 0
var wins: int = 0
var last_upgrade: StringName = &""


func _ready() -> void:
	add_to_group(&"squad_shrine")
	if uses_left < 0:
		var eco: SquadRunEconomy = economy()
		uses_left = eco.tuning.chance_shrine_uses if eco != null else 3


func price() -> int:
	if uses_left == 0:
		return 0
	var eco: SquadRunEconomy = economy()
	return eco.price(&"chance") if eco != null else 0


func can_interact(_hero: Node3D) -> bool:
	return uses_left != 0


func interact(_hero: Node3D) -> bool:
	if uses_left == 0:
		return false
	var eco: SquadRunEconomy = economy()
	if eco == null:
		return false
	var rs: SquadRunState = eco.run_state()
	if rs == null or not rs.spend(price()):
		return false
	uses_left -= 1
	tries += 1
	last_upgrade = &""
	if eco.rng.randf() < eco.tuning.chance_shrine_success:
		wins += 1
		last_upgrade = eco.roll_upgrade(&"chance")
		SquadEvents.chest_opened.emit(self, last_upgrade)
		eco.grant_upgrade(last_upgrade)
	else:
		GameState.notify(&"squad.shrine.miss", "The shrine falls silent…", {})
	return true


func prompt_text() -> String:
	if uses_left == 0:
		return ""
	return GameText.text("squad.prompt.chance", "Try your luck (data coins: {price} · attempts left: {uses})", {"price": price(), "uses": uses_left})
