extends Node

const CUES := {
	"start": preload("res://audio/start.wav"),
	"jump": preload("res://audio/jump.wav"),
	"dash": preload("res://audio/dash.wav"),
	"land": preload("res://audio/land.wav"),
	"checkpoint": preload("res://audio/checkpoint.wav"),
	"fall": preload("res://audio/fall.wav"),
	"finish": preload("res://audio/finish.wav"),
}

var voices: Array[AudioStreamPlayer] = []
var next_voice := 0

func _ready() -> void:
	for i in 4:
		var voice := AudioStreamPlayer.new()
		voice.volume_db = -5.0
		add_child(voice)
		voices.append(voice)

func play_cue(cue: String) -> void:
	if not CUES.has(cue) or voices.is_empty():
		return
	var voice := voices[next_voice]
	next_voice = (next_voice + 1) % voices.size()
	voice.stream = CUES[cue]
	voice.play()
