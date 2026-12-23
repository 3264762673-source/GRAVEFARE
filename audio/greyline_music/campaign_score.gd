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

var _chapter := 0
var _finale := false


func _select(next: AudioStream) -> void:
	stop_layers()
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
