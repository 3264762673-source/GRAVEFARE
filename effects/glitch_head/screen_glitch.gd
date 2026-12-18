class_name ScreenGlitch
extends Node3D
## CRT screen face of the keyboard warrior (red mojibake) and the traffic colossus (LOADING bar),
## FX-02. Put it under the model's ScreenAnchor; it copies the transform and size of a sibling
## `Screen` MeshInstance3D (QuadMesh) when present and hides it. Same shader as GlitchHead.
##
## Public API (presentation only): set_state(normal|alert|wounded|executable), set_chapter(n),
## burst(direction), restore(), set_kind(&"keyboard" | &"colossus").
## Reacts to its own enemy's CombatEvents: enemy_state_changed windup/stunned/dead/idle and
## enemy_cue keyboard_broken (keyboard screen goes permanently wilder until restore()).

const STATES: Array[StringName] = [&"normal", &"alert", &"wounded", &"executable"]

## &"auto" picks from the owning enemy's data.id / node names ("keyboard" or "colossus").
@export_enum("auto", "keyboard", "colossus") var kind: String = "auto"
@export var palettes: Array[GlitchPalette] = []
@export var hide_sibling_screen: bool = true
@export var default_size: Vector2 = Vector2(0.24, 0.185)
@export var update_interval: float = 0.08
@export var keyboard_columns: int = 6
@export var keyboard_rows: int = 4
## Seconds the colossus bar takes to fill in the normal state (loops).
@export var loading_period: float = 3.2

var state: StringName = &"normal"
var chapter: int = 1
var resolved_kind: StringName = &"keyboard"

var _rng := RandomNumberGenerator.new()
var _cells := PackedInt32Array()
var _cols: int = 6
var _rows: int = 5
var _clock: float = 0.0
var _progress: float = 0.0
var _spike_left: float = 0.0
var _flash_left: float = 0.0
var _broken: bool = false
var _dead: bool = false
var _enemy: Node3D = null
var _director: Node = null
var _aspect: float = 1.3

@onready var _face: MeshInstance3D = $Face


func _ready() -> void:
	_rng.seed = hash(get_instance_id())
	_enemy = _find_enemy()
	_fit_to_sibling()
	set_kind(StringName(kind))
	_connect_events()


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director):
		_director.call(&"unregister_owner", self)


# ---------------------------------------------------------------- public API

func set_kind(value: StringName) -> void:
	resolved_kind = value if value != &"auto" else _guess_kind()
	if resolved_kind == &"colossus":
		_cols = 7
		_rows = 3
	else:
		_cols = keyboard_columns
		_rows = keyboard_rows
	_cells.resize(_cols * _rows)
	_cells.fill(0)
	_refill()
	_face.set_instance_shader_parameter(&"grid", Vector4(_cols, _rows, 0.0, 1.0))
	_apply_look()
	_push_glyphs()


func set_state(next: StringName) -> void:
	if not STATES.has(next):
		next = &"normal"
	if next == state:
		return
	state = next
	_apply_look()


func set_chapter(value: int) -> void:
	chapter = clampi(value, 1, maxi(1, palettes.size()))
	_apply_look()


func burst(direction: Vector3 = Vector3.ZERO, intensity: float = 1.0) -> void:
	if _dead:
		return
	_dead = true
	_shards_script().call(&"emit_at", self, _face.global_position, direction, intensity, chapter)
	_spike_left = 0.0
	_apply_look()


func restore() -> void:
	_dead = false
	_broken = false
	state = &"normal"
	_progress = 0.0
	_refill()
	_apply_look()


func spike(seconds: float = 0.3) -> void:
	_spike_left = maxf(_spike_left, seconds)


## Loaded at call time (see GlitchHead._shards_script()).
func _shards_script() -> Script:
	return load("res://effects/glitch_head/glitch_shards.gd") as Script


## Brief white flash (called by HitFlash.apply on every hit).
func flash(seconds: float = 0.06) -> void:
	_flash_left = maxf(_flash_left, seconds)
	_push_fx()


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	_spike_left = maxf(0.0, _spike_left - delta)
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_push_fx()
	if resolved_kind == &"colossus" and not _dead:
		var speed: float = 1.0 / maxf(loading_period, 0.2)
		if state == &"alert":
			speed *= 2.5
		_progress = fmod(_progress + delta * speed, 1.0)
	_clock += delta
	if _clock < update_interval:
		return
	_clock = fmod(_clock, update_interval)
	if resolved_kind == &"colossus":
		_update_colossus()
	else:
		_update_keyboard()
	_push_glyphs()
	_push_fx()


func _update_keyboard() -> void:
	if _dead:
		return
	var n: int = 2 + (3 if _broken else 0) + (3 if state == &"alert" else 0) + (2 if _spike_left > 0.0 else 0)
	for i: int in n:
		_cells[_rng.randi_range(0, _cells.size() - 1)] = GlitchGlyphs.random_index(_rng) if _rng.randf() > 0.12 else 0
	if _rng.randf() < (0.5 if state == &"alert" else 0.15):
		# Scroll one line up.
		for r: int in _rows - 1:
			for c: int in _cols:
				_cells[r * _cols + c] = _cells[(r + 1) * _cols + c]
		for c: int in _cols:
			_cells[(_rows - 1) * _cols + c] = GlitchGlyphs.random_index(_rng) if _rng.randf() > 0.25 else 0


func _update_colossus() -> void:
	var top: String = "LOADING"
	var mid: String = ""
	if _dead:
		top = "?ERR0R?"
		mid = "■▓▒░▒▓■"
	elif _spike_left > 0.0 or state == &"wounded":
		top = "ERROR" if _rng.randf() < 0.6 else "LOADING"
		mid = "%d%%" % _rng.randi_range(0, 99)
	else:
		mid = "%d%%" % int(_progress * 100.0)
	_write_row(0, top)
	_write_row(1, mid)
	var glitchy: bool = _spike_left > 0.0 or state != &"normal" or _dead
	if glitchy:
		for i: int in 2:
			_cells[_rng.randi_range(0, _cols * 2 - 1)] = GlitchGlyphs.random_index(_rng)
	var shown: float = _progress
	if _dead:
		shown = 0.0
	elif _spike_left > 0.0:
		shown = _rng.randf()
	_face.set_instance_shader_parameter(&"bar", Vector4(shown, 1.0, 10.0, _aspect))


func _refill() -> void:
	if resolved_kind == &"colossus":
		_update_colossus()
		return
	for i: int in _cells.size():
		_cells[i] = GlitchGlyphs.random_index(_rng) if _rng.randf() > 0.2 else 0
	_face.set_instance_shader_parameter(&"bar", Vector4(0.0, 0.0, 10.0, _aspect))


func _write_row(r: int, text: String) -> void:
	var n: int = mini(text.length(), _cols)
	var start: int = (_cols - n) / 2
	for c: int in _cols:
		var k: int = c - start
		_cells[r * _cols + c] = GlitchGlyphs.index_of(text.substr(k, 1)) if k >= 0 and k < n else 0


func _push_glyphs() -> void:
	var packed: Array[float] = []
	packed.resize(8)
	packed.fill(0.0)
	var mult: Array[int] = [1, 256, 65536]
	for i: int in mini(_cells.size(), 24):
		@warning_ignore("integer_division")
		packed[i / 3] += float(_cells[i] * mult[i % 3])
	_face.set_instance_shader_parameter(&"glyphs_a", Vector4(packed[0], packed[1], packed[2], packed[3]))
	_face.set_instance_shader_parameter(&"glyphs_b", Vector4(packed[4], packed[5], packed[6], packed[7]))


func _push_fx() -> void:
	var glitch: float = 0.15
	var flash: float = 0.0
	var opacity: float = 1.0
	if _broken:
		glitch = 0.55
	match state:
		&"alert":
			glitch = maxf(glitch, 0.4)
			if resolved_kind == &"colossus":
				# LOADING blinks during the windup.
				opacity = 1.0 if int(Time.get_ticks_msec() / 120) % 2 == 0 else 0.35
		&"wounded":
			glitch = 0.85
		&"executable":
			glitch = 0.4
			flash = 0.4 if int(Time.get_ticks_msec() / 110) % 2 == 0 else 0.0
	if _spike_left > 0.0:
		glitch = 0.95
	if _dead:
		glitch = 1.0
		opacity = 0.75 if _rng.randf() < 0.7 else 0.2
	if _flash_left > 0.0:
		flash = 1.0
	_face.set_instance_shader_parameter(&"fx", Vector4(glitch, flash, float(get_instance_id() % 89), opacity))


func _apply_look() -> void:
	var p: GlitchPalette = palettes[clampi(chapter - 1, 0, palettes.size() - 1)] if not palettes.is_empty() else null
	var main := Color("#ff3b30")
	var ghost := Color("#ffd23a")
	if p != null:
		main = p.loading if resolved_kind == &"colossus" else p.keyboard
		ghost = p.ghost
		match state:
			&"alert":
				main = p.alert_ghost if resolved_kind == &"keyboard" else p.alert
				ghost = p.alert
			&"executable":
				main = p.executable
				ghost = p.executable_ghost
	if _dead:
		main = main.darkened(0.4)
	_face.set_instance_shader_parameter(&"tint", main)
	_face.set_instance_shader_parameter(&"ghost_color", ghost)
	_push_fx()


# ---------------------------------------------------------------- setup helpers

func _fit_to_sibling() -> void:
	var size: Vector2 = default_size
	var parent: Node = get_parent()
	var sib: MeshInstance3D = parent.get_node_or_null(^"Screen") as MeshInstance3D if parent != null else null
	if sib != null and sib != _face:
		transform = sib.transform
		var q: QuadMesh = sib.mesh as QuadMesh
		if q != null:
			size = q.size
		if hide_sibling_screen:
			sib.visible = false
	_aspect = size.x / maxf(size.y, 0.001)
	_face.scale = Vector3(size.x, size.y, 1.0)
	# Sit 2 mm in front of the original screen surface to avoid z-fighting.
	_face.position = Vector3(0.0, 0.0, 0.002)


func _guess_kind() -> StringName:
	var probe: String = ""
	if _enemy != null:
		var data: Variant = _enemy.get(&"data")
		if data is Object and (data as Object).get(&"id") != null:
			probe = String((data as Object).get(&"id"))
		probe += " " + String(_enemy.name)
	var n: Node = get_parent()
	while n != null and n != _enemy:
		probe += " " + String(n.name) + " " + n.scene_file_path
		n = n.get_parent()
	probe = probe.to_lower()
	if probe.contains("colossus"):
		return &"colossus"
	return &"keyboard"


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
		var bus: Node = get_node_or_null(^"/root/CombatEvents")
		if bus != null:
			bus.connect(&"enemy_killed", _on_enemy_killed)
			bus.connect(&"enemy_state_changed", _on_enemy_state_changed)
			bus.connect(&"enemy_cue", _on_enemy_cue)
			bus.connect(&"level_started", func(_id: StringName, c: int) -> void: set_chapter(c))


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		for pair: Array in [[&"enemy_killed", _on_enemy_killed], [&"enemy_state_changed", _on_enemy_state_changed], [&"enemy_cue", _on_enemy_cue]]:
			if bus.is_connected(pair[0], pair[1]):
				bus.disconnect(pair[0], pair[1])
	director.call(&"register_handler", &"enemy_killed", _on_enemy_killed)
	director.call(&"register_handler", &"enemy_state_changed", _on_enemy_state_changed)
	director.call(&"register_handler", &"enemy_cue", _on_enemy_cue)
	if not director.is_connected(&"chapter_changed", set_chapter):
		director.connect(&"chapter_changed", set_chapter)
	set_chapter(int(director.get(&"chapter")))


func _on_enemy_state_changed(enemy: Node3D, cue: StringName) -> void:
	if enemy != _enemy or _enemy == null:
		return
	match cue:
		&"windup":
			set_state(&"alert")
		&"stagger":
			spike(0.25)
		&"stunned":
			spike(1.2)
		&"executable", &"wounded":
			set_state(&"executable")
		&"dead":
			burst(Vector3.ZERO, 0.8)
		&"idle":
			if _dead:
				restore()
			set_state(&"normal")
		&"chase", &"attack":
			set_state(&"normal")


func _on_enemy_cue(enemy: Node3D, cue: StringName) -> void:
	if enemy != _enemy or _enemy == null:
		return
	if cue == &"keyboard_broken":
		_broken = true
		spike(0.6)


func _on_enemy_killed(enemy: Node3D, info: Object) -> void:
	if enemy != _enemy or _enemy == null:
		return
	var dir: Vector3 = info.get(&"direction") if info != null else Vector3.ZERO
	burst(dir, 1.0)
