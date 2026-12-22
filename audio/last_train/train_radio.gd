extends Node
## The cinematic clock owns every cue. Sound does not advance the story.

@onready var _players: Dictionary[StringName, AudioStreamPlayer] = {
	&"radio": $Radio,
	&"reply": $Reply,
	&"flood": $Flood,
	&"knock": $Knock,
	&"fare": $Fare,
	&"gate": $Gate,
	&"train": $Train,
	&"distant": $Distant,
}
var _held: bool = false


func cue(kind: StringName) -> void:
	if _held:
		return
	# Advancing a line can cut away before the hand or ticket makes contact.
	# Only these two sounds belong to a particular shot. Let the carriage
	# continue underneath a reply, even across a line with no new cue.
	_players[&"knock"].stop()
	_players[&"fare"].stop()
	if kind in [&"radio",&"reply",&"knock",&"gate"]:
		_players[kind].play()


func hold(paused: bool) -> void:
	_held = paused
	for player: AudioStreamPlayer in _players.values():
		player.stream_paused = paused


func silence() -> void:
	_held = false
	for player: AudioStreamPlayer in _players.values():
		player.stop()
		player.stream_paused = false
