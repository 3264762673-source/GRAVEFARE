extends AudioStreamPlayer
## The report stays mounted across chapters. Its parent controls visibility
## and may refresh the same station on a language change.

@export var bridge: AudioStreamOggVorbis
@export var home: AudioStreamOggVorbis
@export var director_path: NodePath

@onready var _report: Control = get_parent()
@onready var _layers: MusicPlayer = get_node_or_null(director_path) as MusicPlayer


func _ready() -> void:
	set_process(false)
	_report.visibility_changed.connect(_on_visibility_changed)
	if _layers != null:
		_layers.layer_changed.connect(_on_layer)


func _process(_delta: float) -> void:
	# The game is paused. The victory cue and the outgoing layers still
	# advance on the audio device, independently of the report's animation.
	if is_instance_valid(_layers):
		if _layers.current_layer() not in [&"stinger", &"none"]:
			set_process(false)
			return
		if _layers.is_playing_voice(&"stinger"):
			return
		# The silent partner in a synchronized pair can keep its clock
		# running at the director's -80 dB floor, even after victory.
		var levels: Dictionary = _layers.voice_levels()
		for voice: StringName in [&"explore", &"combat", &"overclock", &"menu"]:
			if levels[voice] > -79.0 and _layers.is_playing_voice(voice):
				return
	set_process(false)
	play()


func set_station(terminus: bool) -> void:
	var next: AudioStream = home if terminus else bridge
	if stream != next:
		stop()
		stream = next
	_on_visibility_changed()


func _on_visibility_changed() -> void:
	if not _report.is_visible_in_tree():
		stop()
	set_process(_report.is_visible_in_tree() and stream != null and not playing)


func _on_layer(_layer: StringName) -> void:
	stop()
	_on_visibility_changed()
