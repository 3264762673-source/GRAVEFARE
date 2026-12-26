extends SquadRunObject
## Chest: pay the current price (normal: round(25 × coeff^1.25); large: ×2) to get one upgrade
## rolled from the chest's rarity table (design §6). Emits SquadEvents.chest_opened.

@export_enum("normal", "large") var kind: String = "normal"

var opened: bool = false
var last_upgrade: StringName = &""


func _ready() -> void:
	add_to_group(&"squad_chest")


func price() -> int:
	if opened:
		return 0
	var eco: SquadRunEconomy = economy()
	return eco.price(StringName(kind)) if eco != null else 0


func can_interact(_hero: Node3D) -> bool:
	return not opened


func affordable() -> bool:
	var eco: SquadRunEconomy = economy()
	return eco != null and eco.can_afford(price())


func interact(_hero: Node3D) -> bool:
	if opened:
		return false
	var eco: SquadRunEconomy = economy()
	if eco == null:
		return false
	var cost: int = price()
	var rs: SquadRunState = eco.run_state()
	if rs == null or not rs.spend(cost):
		return false
	opened = true
	last_upgrade = eco.roll_upgrade(&"large" if kind == "large" else &"chest")
	# SQ-MAT: the visible lid is the hinged Lid inside the PROP-SQ-CHEST wrapper (falls back to the
	# placeholder pivot when a variant has no wrapper lid).
	_set_lid_open(^"Prop/Model/Lid" if has_node(^"Prop/Model/Lid") else ^"Lid", true)
	SquadEvents.chest_opened.emit(self, last_upgrade)
	eco.grant_upgrade(last_upgrade)
	return true


func prompt_text() -> String:
	if opened:
		return ""
	return GameText.text("squad.prompt.chest", "Open chest (data coins: {price})", {"price": price()})
