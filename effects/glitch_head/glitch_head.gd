class_name GlitchHead
extends Node3D
## Floating mojibake head of headless enemies (FX-02). Attach under the model's HeadAnchor.
## One shared ShaderMaterial (glitch_glyph.gdshader); per-head glyphs, colour and glitch level
## are instance uniforms rewritten at most every `update_interval` seconds while on screen.
##
## Public API (presentation only):
##   set_state(&"normal" | &"alert" | &"wounded" | &"executable")
##   set_chapter(1 | 2)
##   burst(direction: Vector3)  - characters scatter as glitch shards, head hides until reset
##   restore()                   - show again (also automatic when its enemy goes back to idle)
## It also follows the chapter on its own (EffectsDirector.chapter_changed / level_started) and
## reacts to its own enemy's CombatEvents (stagger/dead states, weak-point or burst kills).

const STATES: Array[StringName] = [&"normal", &"alert", &"wounded", &"executable"]

@export var palettes: Array[GlitchPalette] = []
@export var columns: int = 3
@export var rows: int = 3
## Seconds between glyph rewrites per state (the card asks for >= 0.08 s).
@export var update_interval: float = 0.08
@export var alert_interval: float = 0.05
## Rows scroll up one line every this many updates (normal / alert).
@export var scroll_every: int = 5
@export var alert_scroll_every: int = 2
@export var alert_scale: float = 1.22
@export var face_camera: bool = true
## Hide the head on any kill of its enemy (true) or only after a weak-point / burst kill.
@export var hide_on_any_kill: bool = true
## Strength of shards on a weak-point kill (0-1); burst kills use 1.
@export_range(0.0, 1.0) var headshot_intensity: float = 0.75

var state: StringName = &"normal"
var chapter: int = 1

var _rng := RandomNumberGenerator.new()
var _cells := PackedInt32Array()
var _clock: float = 0.0
var _ticks: int = 0
var _stagger_left: float = 0.0
var _flash_left: float = 0.0
var _burst_done: bool = false
var _enemy: Node3D = null
var _director: Node = null
var _on_screen: bool = true
var _scale_now: float = 1.0

@onready var _board: MeshInstance3D = $Board
@onready var _notifier: VisibleOnScreenNotifier3D = $Notifier


func _ready() -> void:
	_rng.seed = hash(get_instance_id())
	_cells.resize(columns * rows)
	for r: int in rows:
		_write_row(r, _random_line())
	_clock = _rng.randf() * update_interval
	_board.set_instance_shader_parameter(&"grid", Vector4(columns, rows, 1.0 if face_camera else 0.0, 0.0))
	_board.set_instance_shader_parameter(&"bar", Vector4(0.0, 0.0, 10.0, 1.0))
	_notifier.screen_entered.connect(func() -> void: _on_screen = true)
	_notifier.screen_exited.connect(func() -> void: _on_screen = false)
	_enemy = _find_enemy()
	_connect_events()
	_apply_look()
	_push_glyphs()


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director) and _director.has_method(&"unregister_owner"):
		_director.call(&"unregister_owner", self)


# ---------------------------------------------------------------- public API

func set_state(next: StringName) -> void:
	if not STATES.has(next):
		next = &"normal"
	if next == state:
		return
	state = next
	if state == &"alert":
		_flash_left = 0.08
		_ticks = 0
	_apply_look()


func set_chapter(value: int) -> void:
	chapter = clampi(value, 1, maxi(1, palettes.size()))
	_apply_look()


func burst(direction: Vector3 = Vector3.ZERO, intensity: float = 1.0) -> void:
	if _burst_done:
		return
	_burst_done = true
	var pos: Vector3 = _board.global_position + Vector3(0.0, _lift(), 0.0)
	_shards_script().call(&"emit_at", self, pos, direction, intensity, chapter)
	_board.visible = false


func restore() -> void:
	_burst_done = false
	_board.visible = true
	state = &"normal"
	_stagger_left = 0.0
	_apply_look()


## Brief extra corruption (used on stagger hits); seconds of heavy glitch.
func spike(seconds: float = 0.25) -> void:
	_stagger_left = maxf(_stagger_left, seconds)


## White flash of the glyphs for `seconds` (called by HitFlash.apply on every hit).
func flash(seconds: float = 0.06) -> void:
	_flash_left = maxf(_flash_left, seconds)
	_push_fx()


func current_palette() -> GlitchPalette:
	if palettes.is_empty():
		return null
	return palettes[clampi(chapter - 1, 0, palettes.size() - 1)]


## Loaded at call time: a static GlitchShards reference in this script made the game report
## renderer resource leaks at exit (seen in tests/doom/m0_hit_shot.gd runs).
func _shards_script() -> Script:
	return load("res://effects/glitch_head/glitch_shards.gd") as Script


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	if not _board.visible:
		return
	_stagger_left = maxf(0.0, _stagger_left - delta)
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_push_fx()
	var target_scale: float = alert_scale if state == &"alert" else 1.0
	_scale_now = move_toward(_scale_now, target_scale, delta * 3.0)
	if not is_equal_approx(_board.scale.x, _scale_now):
		_board.scale = Vector3.ONE * _scale_now
	_clock += delta
	var interval: float = alert_interval if state == &"alert" else update_interval
	if _clock < interval:
		return
	_clock = fmod(_clock, interval)
	if not _on_screen:
		return
	_ticks += 1
	var every: int = alert_scroll_every if state == &"alert" else scroll_every
	if _ticks % maxi(1, every) == 0:
		_scroll()
	var mutations: int = 1 + (2 if state == &"wounded" else 0) + (1 if _stagger_left > 0.0 else 0)
	for i: int in mutations:
		_cells[_rng.randi_range(0, _cells.size() - 1)] = GlitchGlyphs.random_index(_rng)
	_push_glyphs()
	_push_fx()


func _scroll() -> void:
	for r: int in rows - 1:
		for c: int in columns:
			_cells[r * columns + c] = _cells[(r + 1) * columns + c]
	_write_row(rows - 1, _random_line())


func _random_line() -> String:
	if _rng.randf() < 0.85:
		return GlitchGlyphs.PHRASES[_rng.randi_range(0, GlitchGlyphs.PHRASES.size() - 1)]
	var s: String = ""
	var n: int = _rng.randi_range(2, columns)
	for i: int in n:
		var idx: int = GlitchGlyphs.random_index(_rng)
		s += GlitchGlyphs.GLYPHS.substr(idx - 1, 1)
	return s


func _write_row(r: int, text: String) -> void:
	var n: int = mini(text.length(), columns)
	var start: int = (columns - n) / 2
	for c: int in columns:
		var k: int = c - start
		_cells[r * columns + c] = GlitchGlyphs.index_of(text.substr(k, 1)) if k >= 0 and k < n else 0


func _push_glyphs() -> void:
	var packed: Array[float] = []
	packed.resize(8)
	packed.fill(0.0)
	for i: int in mini(_cells.size(), 24):
		@warning_ignore("integer_division")
		var f: int = i / 3
		packed[f] += float(_cells[i] * [1, 256, 65536][i % 3])
	_board.set_instance_shader_parameter(&"glyphs_a", Vector4(packed[0], packed[1], packed[2], packed[3]))
	_board.set_instance_shader_parameter(&"glyphs_b", Vector4(packed[4], packed[5], packed[6], packed[7]))


func _push_fx() -> void:
	var glitch: float = 0.12
	var opacity: float = 1.0
	var flash: float = 0.0
	match state:
		&"alert":
			glitch = 0.35
		&"wounded":
			glitch = 0.85
			opacity = 0.35 if _rng.randf() < 0.3 else 1.0
		&"executable":
			glitch = 0.4
			var blink: bool = int(Time.get_ticks_msec() / 110) % 2 == 0
			flash = 0.45 if blink else 0.0
			opacity = 1.0 if blink else 0.55
	if _stagger_left > 0.0:
		glitch = maxf(glitch, 0.9)
	if _flash_left > 0.0:
		flash = 1.0
	_board.set_instance_shader_parameter(&"fx", Vector4(glitch, flash, float(get_instance_id() % 97), opacity))


func _apply_look() -> void:
	if _board == null:
		return
	var p: GlitchPalette = current_palette()
	var main := Color("#35e8ff")
	var ghost := Color("#ff2ad6")
	if p != null:
		main = p.normal
		ghost = p.ghost
		match state:
			&"alert":
				main = p.alert
				ghost = p.alert_ghost
			&"executable":
				main = p.executable
				ghost = p.executable_ghost
	_board.set_instance_shader_parameter(&"tint", main)
	_board.set_instance_shader_parameter(&"ghost_color", ghost)
	_push_fx()


func _lift() -> float:
	var mat: ShaderMaterial = _board.material_override as ShaderMaterial
	return float(mat.get_shader_parameter(&"lift")) if mat != null else 0.0


# ---------------------------------------------------------------- events

func _find_enemy() -> Node3D:
	var n: Node = get_parent()
	while n != null:
		if n.is_in_group(&"enemy"):
			return n as Node3D
		n = n.get_parent()
	return null


func _connect_events() -> void:
	add_to_group(&"effects_module")
	var dir_script: Script = load("res://effects/effects_director.gd") as Script
	var director: Node = dir_script.call(&"find", self) if dir_script != null else null
	if director != null:
		effects_director_ready(director)
	else:
		# No director yet (or none in this scene): listen on the bus directly.
		var bus: Node = get_node_or_null(^"/root/CombatEvents")
		if bus != null:
			bus.connect(&"enemy_killed", _on_enemy_killed)
			bus.connect(&"enemy_state_changed", _on_enemy_state_changed)
			bus.connect(&"level_started", _on_level_started)


## EffectsDirector late-binding hook (effects_module group).
func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		for pair: Array in [[&"enemy_killed", _on_enemy_killed], [&"enemy_state_changed", _on_enemy_state_changed], [&"level_started", _on_level_started]]:
			if bus.is_connected(pair[0], pair[1]):
				bus.disconnect(pair[0], pair[1])
	director.call(&"register_handler", &"enemy_killed", _on_enemy_killed)
	director.call(&"register_handler", &"enemy_state_changed", _on_enemy_state_changed)
	if not director.is_connected(&"chapter_changed", set_chapter):
		director.connect(&"chapter_changed", set_chapter)
	set_chapter(int(director.get(&"chapter")))


func _on_level_started(_level_id: StringName, new_chapter: int) -> void:
	set_chapter(new_chapter)


func _on_enemy_state_changed(enemy: Node3D, cue: StringName) -> void:
	if enemy != _enemy or _enemy == null:
		return
	match cue:
		&"stagger":
			spike(0.25)
		&"stunned":
			spike(0.6)
		&"idle", &"chase", &"alert":
			if _burst_done:
				restore()


func _on_enemy_killed(enemy: Node3D, info: Object) -> void:
	if enemy != _enemy or _enemy == null or _burst_done:
		return
	var weak: bool = info != null and bool(info.get(&"is_weakpoint"))
	var big: bool = info != null and (bool(info.get(&"overkill")) or int(info.get(&"tier")) >= 4)
	var dir: Vector3 = info.get(&"direction") if info != null else Vector3.ZERO
	if weak or big:
		burst(dir, 1.0 if big else headshot_intensity)
	elif hide_on_any_kill:
		burst(dir, 0.35)
