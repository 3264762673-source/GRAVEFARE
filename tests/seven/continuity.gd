extends SceneTree
## Exercise the production radio with only the sibling nodes it needs.
## No 3D world, device emulation or visual assertions. See calls.gd for live cuts.

const Util = preload("res://tests/doom/check_util.gd")
const Story = preload("res://game/induction/last_train_story.gd")
const RECORD := "Top/Record"
const AUTO := "Top/Auto"
const BACK := "Review/Sheet/Titlebar/Back"
const FIRST := "Review/Sheet/Takes/First"

var u: RefCounted
var strip: Control
var story: Story = Story.new()
var advances: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/continuity/radio")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var hud: CanvasLayer = load("res://tests/seven/continuity_radio.tscn").instantiate()
	root.add_child(hud)
	strip = hud.get_node("Film/Radio")
	strip.advance_requested.connect(func() -> void: advances += 1)
	strip.begin(0, true)
	strip.refresh(Vector4.ZERO)
	strip.current(story.sequences[0][0], 0, 4, false)
	u.check(strip._history.is_empty(), "preparation does not reveal a future line")
	_line(0)
	await process_frame
	_interrupt(Node.NOTIFICATION_APPLICATION_FOCUS_OUT, "application")
	_interrupt(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT, "window")
	_touch(AUTO, 4, true)
	hud.get_node("Film").size.x -= 64.0
	await process_frame
	_touch(AUTO, 4, false)
	u.check(strip.automatic, "resize cancels the old tap")
	strip.automatic = true
	_touch(AUTO, 4, true)
	_touch(AUTO, 4, false, true)
	u.check(strip.automatic, "cancel never toggles")
	_touch("Advance", 2, true)
	_tap(AUTO, 5)
	u.check(strip.automatic and advances == 0, "second thumb cannot steal the first")
	_line(1)
	_touch("Advance", 2, false)
	u.check(advances == 0, "a late release cannot skip the next line")
	var before: int = advances
	_tap("Advance")
	u.check(advances == before + 1, "the next deliberate tap is accepted once")
	_line(2)
	await _review()
	await _reveal_skip()
	strip.reset()
	u.check(not strip.reviewing() and not strip.holding(), "reset clears all holds")
	hud.queue_free()
	await process_frame
	u.finish("SEVEN_CONTINUITY_RESULT")


func _interrupt(code: int, label: String) -> void:
	_touch(AUTO, 4, true)
	strip.notification(code)
	_tap(RECORD, 7)
	u.check(strip.reviewing(), label + " focus loss releases ownership for another finger")
	_touch(AUTO, 4, false)
	u.check(strip.automatic, label + " late release does not toggle playback")
	strip.close_log()
	strip.automatic = true


func _review() -> void:
	_line(3)
	_line(3)
	_tap(RECORD)
	await process_frame
	u.check(strip._history.size() == 4 and strip._page == 1, "same line recorded only once")
	_tap("Review/Sheet/Pages/Earlier")
	await process_frame
	_refresh_replay()
	_touch(FIRST, 4, true)
	var pause: InputEventAction = InputEventAction.new()
	pause.action = &"pause"
	pause.pressed = true
	u.check(strip.handle(pause) and not strip.reviewing(), "pause closes only the transcript")
	_tap(RECORD, 5)
	u.check(strip.reviewing(), "a different finger can reopen after keyboard dismissal")
	_touch(FIRST, 4, false)
	u.check(not strip.get_node("Memory").playing, "old replay request discarded")
	strip.close_log()
	_tap(AUTO)
	strip.wait_for_tap()
	_tap(RECORD)
	_tap(BACK)
	u.check(strip.waiting and not strip.automatic, "resume preserves manual wait")
	var before: int = advances
	_tap(AUTO)
	u.check(strip.automatic and not strip.holding() and advances == before + 1, "auto resumes once")


func _reveal_skip() -> void:
	# On a 16:9 phone, Resume covers the Skip target under the transcript.
	_tap(RECORD)
	await process_frame
	var resume: Button = strip.get_node(BACK)
	var skip: Button = strip.get_node("../Skip")
	skip.size = resume.size
	skip.global_position = resume.global_position
	var at: Vector2 = resume.get_global_rect().get_center()
	_tap(BACK)
	u.check(skip.is_visible_in_tree() and not strip.reviewing(), "resume reveals Skip")
	strip._process(0.09)
	u.check(_handled(at + Vector2(4, 2)), "repeat on Resume cannot skip the scene")
	u.check(not _handled(at + Vector2(60, 0)), "deliberate tap elsewhere on Skip passes through")
	_tap("Top/Eye")
	u.check(strip.clean and _handled(at) and not strip.clean, "tap restores the clean view")
	strip._process(0.09)
	u.check(_handled(at), "repeat after clean view cannot skip the scene")
	strip._process(0.12)
	u.check(not _handled(at), "fresh Skip passes through at the same location")


func _handled(at: Vector2) -> bool:
	var contact: InputEventScreenTouch = InputEventScreenTouch.new()
	contact.position = at
	contact.pressed = true
	var consumed: bool = strip.handle(contact)
	contact.pressed = false
	strip.handle(contact)
	return consumed


func _refresh_replay() -> void:
	var memory: AudioStreamPlayer = strip.get_node("Memory")
	var top: Control = strip.get_node("Top")
	var rest: Vector2 = top.position
	_tap(FIRST)
	u.check(memory.playing and memory.stream == story.sequences[0][0].stream, "replay starts")
	if not memory.playing:
		return
	var playback: AudioStreamPlayback = memory.get_stream_playback()
	strip.refresh(Vector4(44, 0, 0, 0))
	u.check(top.position.x > rest.x, "refresh applies insets during replay")
	u.check(
			memory.playing and memory.get_stream_playback() == playback,
			"refresh preserves live playback"
	)
	strip.suspend_memory(true)
	strip.refresh(Vector4.ZERO)
	u.check(top.position == rest, "refresh while replay is suspended")
	u.check(
			memory.stream_paused and memory.get_stream_playback() == playback,
			"refresh preserves suspended playback"
	)
	strip.suspend_memory(false)
	_tap(FIRST)
	u.check(not memory.playing and strip.reviewing(), "second tap ends the same replay")


func _line(index: int) -> void:
	strip.current(story.sequences[0][index], index, 4, true)
	# Simulate the time after the debounce interval, including across an automatic cut.
	strip._process(0.40)


func _tap(path: String, finger: int = 1) -> void:
	_touch(path, finger, true)
	_touch(path, finger, false)


func _touch(path: String, finger: int, down: bool, cancel: bool = false) -> void:
	var event: InputEventScreenTouch = InputEventScreenTouch.new()
	event.index = finger
	event.position = strip.get_node(path).get_global_rect().get_center()
	event.pressed = down
	event.canceled = cancel
	strip.handle(event)
