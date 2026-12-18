extends Node3D
## AUD-01 audition scene. Up/Down (or W/S) select a cue, Space/Enter plays it,
## number keys 1-9 jump to cue groups, F fires a full CombatEvents sequence
## (Glock shot -> hit -> kill) so cues are heard through the real event path.

@export var director_path: NodePath = ^"AudioDirector"

@onready var _director: AudioDirector = get_node(director_path) as AudioDirector
@onready var _label: Label = $UI/Panel/Label

var _ids: Array[StringName] = []
var _index: int = 0


func _ready() -> void:
	if _director.library != null:
		for cue: SfxCue in _director.library.cues:
			_ids.append(cue.id)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_UP, KEY_W:
			_index = (_index - 1 + _ids.size()) % _ids.size()
		KEY_DOWN, KEY_S:
			_index = (_index + 1) % _ids.size()
		KEY_SPACE, KEY_ENTER:
			_play_selected()
		KEY_F:
			_fire_sequence()
		_:
			if key.keycode >= KEY_1 and key.keycode <= KEY_9:
				_index = mini(_ids.size() - 1, int((key.keycode - KEY_1) * _ids.size() / 9.0))
	_refresh()


func _play_selected() -> void:
	if _ids.is_empty():
		return
	var id: StringName = _ids[_index]
	var cue: SfxCue = _director.library.build_index().get(id) as SfxCue
	var at: Vector3 = Vector3(0, 0, -3) if cue != null and cue.positional else Vector3.ZERO
	_director.play_cue(id, at)


func _fire_sequence() -> void:
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus == null:
		return
	bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY)
	var info := HitInfo.new()
	info.position = Vector3(0, 1.5, -4)
	info.weapon_id = &"glock17"
	info.tier = HitInfo.TIER_LIGHT
	bus.emit_signal(&"hit_landed", info)
	var kill := HitInfo.new()
	kill.position = info.position
	kill.weapon_id = &"glock17"
	kill.tier = HitInfo.TIER_KILL
	kill.killed = true
	bus.emit_signal(&"enemy_killed", null, kill)


func _refresh() -> void:
	if _ids.is_empty():
		_label.text = "No cues (SfxLibrary missing)"
		return
	var lines: PackedStringArray = []
	lines.append("AUD-01 SFX demo  —  Up/Down select, Space play, F event sequence, 1-9 jump")
	var first: int = clampi(_index - 8, 0, maxi(0, _ids.size() - 17))
	for i: int in range(first, mini(_ids.size(), first + 17)):
		lines.append(("> " if i == _index else "   ") + String(_ids[i]))
	_label.text = "\n".join(lines)
