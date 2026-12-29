extends "res://audio/greyline_music/layered_score.gd"
## Chapter one starts its own layered score after the prologue.
@export var kits: Array[AudioStream]
@export var basses: Array[AudioStream]
@export var riffs: Array[AudioStream]
@export var menu: AudioStream
@export var chapters: Array[AudioStream]
@export var clear: AudioStream
@export var death: AudioStream
@export var home: AudioStream

var web_audio := OS.has_feature("web") or (OS.is_debug_build() and "web_audio_test" in OS.get_cmdline_user_args())
var _chapter := 0
var _finale := false


## Streamed builds defer the four synchronized stems until ticket approval.
## The desktop editor keeps its authored stream arrays.
func prepare_chapter(chapter: int) -> void:
	if chapter < 2 or chapter > 5:
		return
	var index := chapter - 2
	if index < chapters.size() and chapters[index] != null:
		return
	var track: String = ["foundry", "yard", "dispatch", "bridge"][index]
	var stem := "mill" if index == 0 else track
	for layers in [chapters, kits, basses, riffs]:
		layers.resize(4)
	var folder := "res://audio/greyline_music/"
	chapters[index] = load(folder + track + ".ogg")
	kits[index] = load(folder + stem + "_kit.ogg")
	basses[index] = load(folder + stem + ("_synth.ogg" if index == 0 else "_bass.ogg"))
	riffs[index] = load(folder + stem + "_riff.ogg")
	if chapter == 5:
		home = load(folder + "home.ogg")


func _select(next: AudioStream) -> void:
	stop_layers()
	# Keep the menu looping in Web Audio during blocking scene reads.
	# Restore stream playback before starting synchronized chapter layers.
	if web_audio:
		playback_type = AudioServer.PLAYBACK_TYPE_SAMPLE if next == menu else AudioServer.PLAYBACK_TYPE_STREAM
	stream = next
	if stream == null:
		return
	var index := chapters.find(next)
	if index < 0:
		play()
		return
	$Kit.stream = kits[index]
	$Bass.stream = basses[index]
	$Riff.stream = riffs[index]
	start_layers()


func show_menu() -> void:
	_chapter = 0
	_finale = false
	if stream != menu or not playing:
		_select(menu)


func enter(chapter: int) -> void:
	_chapter = chapter
	_finale = false
	# A local chapter jump can bypass the pack cover entirely.
	prepare_chapter(chapter)
	_select(chapters[chapter - 2] if chapter >= 2 and chapter <= 5 else null)


func roll_call() -> void:
	if _chapter == 5 and not _finale:
		_finale = true
		_select(home)


func result(won: bool) -> void:
	if _chapter == 0:
		return
	if won and _chapter == 5:
		roll_call()
	else:
		_select(clear if won else death)
