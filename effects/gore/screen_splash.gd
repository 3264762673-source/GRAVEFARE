class_name GoreScreenSplash
extends CanvasLayer
## Screen-edge blood splash for close kills (design: "近距离溅血", 0.3 s). Child
## TextureRects are the sprite pool; splash() lays them out along the screen edge on
## the enemy's side, keeping the bottom centre (portrait) clear.

## Total seconds from pop-in to fully faded (real time; ignores slow motion).
@export var duration: float = 0.3
## Fraction of duration used for the pop-in scale.
@export_range(0.0, 0.6, 0.01) var pop_fraction: float = 0.2
## Sprite edge length in pixels at a 720 px tall view.
@export var base_size: float = 300.0
## Colour multiplier for every sprite.
@export var tint: Color = Color(1, 1, 1, 1)

var _sprites: Array[TextureRect] = []
var _tweens: Array[Tween] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	for child: Node in get_children():
		if child is TextureRect:
			var rect: TextureRect = child as TextureRect
			rect.visible = false
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_sprites.append(rect)
			_tweens.append(null)


## Number of sprites currently visible (checks).
func active_count() -> int:
	var n: int = 0
	for rect: TextureRect in _sprites:
		if rect.visible:
			n += 1
	return n


func clear() -> void:
	for i: int in _sprites.size():
		if _tweens[i] != null:
			_tweens[i].kill()
			_tweens[i] = null
		_sprites[i].visible = false


## side: -1 = enemy on the left of the view, +1 = right, 0 = centred.
## strength: 0..1 scales the number and size of sprites.
func splash(side: float, strength: float = 1.0) -> void:
	if _sprites.is_empty():
		return
	var view: Vector2 = get_viewport().get_visible_rect().size
	var unit: float = base_size * view.y / 720.0
	var main_side: float = signf(side) if absf(side) > 0.15 else (1.0 if _rng.randf() < 0.5 else -1.0)
	var main_x: float = view.x if main_side > 0.0 else 0.0
	var other_x: float = view.x - main_x
	var plans: Array[Dictionary] = [
		{"p": Vector2(main_x, view.y * _rng.randf_range(0.32, 0.5)), "s": 1.15},
		{"p": Vector2(main_x, view.y * _rng.randf_range(0.04, 0.14)), "s": 0.85},
		{"p": Vector2(lerpf(main_x, view.x * 0.5, 0.42), -unit * 0.08), "s": 0.6},
		{"p": Vector2(other_x, view.y * _rng.randf_range(0.06, 0.2)), "s": 0.55},
	]
	var count: int = clampi(int(round(2.0 + 2.0 * strength)), 1, mini(plans.size(), _sprites.size()))
	for i: int in count:
		var plan: Dictionary = plans[i]
		var size_px: float = unit * float(plan["s"]) * lerpf(0.8, 1.1, strength)
		_show(i, plan["p"], size_px)


func _show(index: int, anchor: Vector2, size_px: float) -> void:
	var rect: TextureRect = _sprites[index]
	if _tweens[index] != null:
		_tweens[index].kill()
	rect.size = Vector2(size_px, size_px)
	rect.pivot_offset = rect.size * 0.5
	rect.position = anchor - rect.size * 0.5
	rect.rotation = float(_rng.randi_range(0, 3)) * PI * 0.5
	rect.flip_h = _rng.randf() < 0.5
	rect.flip_v = _rng.randf() < 0.5
	rect.modulate = tint
	rect.scale = Vector2(0.55, 0.55)
	rect.visible = true
	var pop: float = duration * pop_fraction
	var tween: Tween = create_tween()
	tween.set_ignore_time_scale(true)
	tween.tween_property(rect, ^"scale", Vector2.ONE, pop).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(rect, ^"modulate:a", 0.0, maxf(duration - pop, 0.01)).set_ease(Tween.EASE_IN)
	tween.tween_callback(rect.hide)
	_tweens[index] = tween
