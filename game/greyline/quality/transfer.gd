extends Control
## The outer bar includes in-flight bytes and finishes after mounting. The optional
## sight exercise is local only and does not credit a campaign attempt.
signal decision(retry: bool)
var cancelled := false
var _first := false
var _cover: CanvasLayer
var _target := Vector2(0.14, 0.23)
var _hits := 0
var _phase := 0.0
var _flash := 0.0
var _error := ""
var _done := 0
var _total := 1


func begin(cover: CanvasLayer, first: bool) -> void:
	_cover = cover
	_first = first
	$Row/Cancel.visible = not first
	$Row/Cancel.pressed.connect(_back)
	$Row/Retry.pressed.connect(func() -> void: decision.emit(true))
	GameText.language_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	$Row/Retry.text = GameText.text("squad.result.retry", "Try again", {})
	$Row/Cancel.text = GameText.text("field.grip.cancel", "Cancel", {})
	if not _error.is_empty():
		_cover.get_node("%Status").text = GameText.text("field.transfer_failed", "Could not load game files.", {})
	else:
		set_bytes(_done, _total)


func set_bytes(done: int, total: int) -> void:
	_done = done
	_total = maxi(1, total)
	var fraction := float(done) / _total
	_cover.set_progress(fraction * (0.22 if _first else 0.10))
	_cover.get_node("%Bar").value = fraction
	_cover.get_node("%Status").text = "%.1f / %.1f MB     %d%%" % [done / 1e6, total / 1e6, floori(100.0 * fraction)]


func offer_retry(code: String, retryable: bool) -> bool:
	_error = code
	$Row/Retry.visible = retryable
	$Row/Cancel.visible = not _first or not retryable
	_refresh()
	var again: bool = await decision
	$Row/Retry.hide()
	_error = ""
	return again


func _back() -> void:
	if _first:
		get_tree().quit()
	cancelled = true
	decision.emit(false)


func _process(delta: float) -> void:
	if _first:
		_phase += delta
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()


func _center() -> Vector2:
	return size * _target + Vector2(sin(_phase * 1.8) * size.x * 0.046, cos(_phase * 2.2) * size.y * 0.035)


func _gui_input(event: InputEvent) -> void:
	if not _first:
		return
	if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed):
		accept_event()
		if event.position.distance_to(_center()) <= 53.0:
			_hits += 1
			_flash = 0.2
			_target = Vector2(0.85 if _hits % 2 else 0.15, 0.22 + fmod(_hits * 0.173, 0.44))


func _draw() -> void:
	if not _first:
		return
	var mint := Color("87ead7")
	var amber := Color("ffcf81")
	var pos := _center()
	draw_circle(pos, 39, Color(0.02, 0.08, 0.1, 0.84))
	draw_arc(pos, 35, 0, TAU, 64, amber, 2.0, true)
	draw_arc(pos, 23, 0, TAU, 48, Color(amber, 0.6), 1.0, true)
	draw_circle(pos, 7, mint)
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(pos + d * 15.0, pos + d * 44.0, amber, 2.0)
	var mark := Vector2(size.x * 0.5, size.y * 0.082)
	for n in 7:
		draw_circle(mark + Vector2((n-3)*19,0), 5, mint if n < _hits % 7 or _flash > 0.0 and _hits % 7 == 0 else Color(amber,0.35))
