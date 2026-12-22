extends SquadRunObject
## Combat shrine: free to start; immediately spawns a wave worth `combat_shrine_seconds` of
## director income around itself; when that wave is cleared, grants one green upgrade (design §6).

enum State { READY, ACTIVE, DONE }

var state: State = State.READY
var wave: Array[Node3D] = []
var reward: StringName = &""


func _ready() -> void:
	add_to_group(&"squad_shrine")


func can_interact(_hero: Node3D) -> bool:
	return state == State.READY


func interact(_hero: Node3D) -> bool:
	if state != State.READY:
		return false
	var director: Node = get_tree().get_first_node_in_group(&"spawn_director")
	if director == null:
		return false
	state = State.ACTIVE
	wave = director.call(&"spawn_wave_at", global_position, float(economy().tuning.combat_shrine_seconds) if economy() != null else 30.0)
	if wave.is_empty():
		_finish()
	return true


func _physics_process(_delta: float) -> void:
	if state != State.ACTIVE:
		return
	for e in wave:
		if is_instance_valid(e) and bool(e.call(&"is_alive")):
			return
	_finish()


func _finish() -> void:
	state = State.DONE
	wave.clear()
	var eco: SquadRunEconomy = economy()
	if eco == null:
		return
	reward = eco.roll_of_rarity(UpgradeCatalog.GREEN)
	SquadEvents.chest_opened.emit(self, reward)
	eco.grant_upgrade(reward)


func prompt_text() -> String:
	if state != State.READY:
		return ""
	return GameText.text("squad.prompt.combat_shrine", "Activate shrine · clear a wave for a green upgrade", {})
