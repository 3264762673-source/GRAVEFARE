extends "res://game/induction/orders.gd"
## Local route choices while the shared director keeps the player in control.

const MailRun = preload("res://game/greyline/through/mail_run.gd")

var _extra: StringName


func _ready() -> void:
	_story.sequences.merge(MailRun.new().sequences)
	super._ready()


# The live objective follows its target. Keep the lower strip free unless
# there is a choice or timing constraint the marker alone cannot explain.
func _allow_guidance() -> bool:
	_extra = &""
	if _result != &"":
		return true
	if _game.get_node(^"HudLayer/Hud").prompt_label.visible:
		return false
	if _touch.visible and _touch.button(&"interact").visible:
		return false
	var goal: ObjectiveState = _game.get_node(^"ObjectiveState")
	var mission: Node = get_node(^"../Mission")
	match goal.step_id:
		&"d54_m4_core":
			if mission.route_branch() != null:
				_extra = &"shutter"
		&"d54_m4_power":
			var gate: StaticBody3D = get_node(^"../LandingGate")
			if not gate.docked and gate.global_position.distance_squared_to(_player.global_position) < 16.0:
				_extra = &"gate"
		&"m5_board":
			if mission.bridge_down and not mission.departed and not mission.is_aboard():
				_extra = &"board"
	return _extra != &""


func _update_forge_guide(force: bool) -> void:
	if _extra == &"" or (not force and _extra == _last_action):
		return
	_last_action = _extra
	_guide.point_to(&"")
	%Hint.modulate = Color.WHITE
	match _extra:
		&"shutter":
			%Hint.text = GameText.text("archive.choice", "Optional · Seal the side door. The lift takes 6 s longer.", {})
		&"gate":
			%Hint.text = GameText.text("mail.route.gate", "Wait for the striped gate to drop before boarding the lift", {})
		&"board":
			%Hint.text = GameText.text("mail.route.board", "Leave the swarm behind. You can board now.", {})
	_fit_guide()
