extends Node3D
## FX-02 demo: glitch heads on the real enemy models, screens on keyboard warrior / colossus,
## shards, hit flash and the three screen layers. Events go through the real CombatEvents bus.
## Keys: 1 normal, 2 alert, 3 wounded, 4 executable, B burst heads (shards), F hit flash,
## O overclock on/off, E execution, D damage hit, L low health toggle, K keyboard_broken,
## C chapter 1/2, R restore all, N spawn 20-head stress row.

@export var stress_head_count: int = 20

var chapter: int = 1
var overclock_on: bool = false
var low_health_on: bool = false
var _flash_left: float = 0.0

@onready var director: Node = $EffectsDirector
@onready var enemies: Node3D = $Enemies
@onready var stress_row: Node3D = $StressRow
@onready var hud_label: Label = $HudMock/Help


func _ready() -> void:
	_set_hud_text()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_1:
			set_all_states(&"normal")
		KEY_2:
			set_all_states(&"alert")
		KEY_3:
			set_all_states(&"wounded")
		KEY_4:
			set_all_states(&"executable")
		KEY_B:
			burst_all()
		KEY_F:
			hit_flash_all()
		KEY_O:
			toggle_overclock()
		KEY_E:
			execution()
		KEY_D:
			damage(25.0)
		KEY_L:
			toggle_low_health()
		KEY_K:
			keyboard_broken()
		KEY_C:
			toggle_chapter()
		KEY_R:
			restore_all()
		KEY_N:
			spawn_stress_row()


func _process(delta: float) -> void:
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			for e: Node in enemies.get_children():
				HitFlash.clear(e)


func heads() -> Array[Node]:
	var out: Array[Node] = []
	for n: Node in find_children("*", "Node3D", true, false):
		if n is GlitchHead or n is ScreenGlitch:
			out.append(n)
	return out


func set_all_states(state: StringName) -> void:
	for h: Node in heads():
		h.call(&"set_state", state)


func burst_all() -> void:
	for h: Node in heads():
		if h is GlitchHead:
			h.call(&"burst", Vector3(randf_range(-0.5, 0.5), 0.3, 1.0), 1.0)
		else:
			h.call(&"burst", Vector3(0, 0.3, 1.0), 1.0)


func restore_all() -> void:
	for h: Node in heads():
		h.call(&"restore")


func hit_flash_all(seconds: float = 0.08) -> void:
	for e: Node in enemies.get_children():
		HitFlash.apply(e, chapter)
	_flash_left = seconds


func toggle_overclock() -> void:
	overclock_on = not overclock_on
	var bus: Node = get_node(^"/root/CombatEvents")
	if overclock_on:
		bus.emit_signal(&"overclock_started")
	else:
		bus.emit_signal(&"overclock_ended")


func execution() -> void:
	get_node(^"/root/CombatEvents").emit_signal(&"execution_started", enemies.get_child(0))


func damage(amount: float) -> void:
	get_node(^"/root/CombatEvents").emit_signal(&"player_damaged", amount, Vector3.LEFT, &"demo")


func toggle_low_health() -> void:
	low_health_on = not low_health_on
	($DamageScreen as DamageScreen).set_health(15.0 if low_health_on else 100.0, 100.0)


func keyboard_broken() -> void:
	var kb: Node = enemies.get_node_or_null(^"KeyboardWarrior")
	if kb != null:
		get_node(^"/root/CombatEvents").emit_signal(&"enemy_cue", kb, &"keyboard_broken")


func toggle_chapter() -> void:
	chapter = 2 if chapter == 1 else 1
	director.call(&"set_chapter", chapter)


func spawn_stress_row() -> void:
	if stress_row.get_child_count() > 0:
		return
	var scene: PackedScene = load("res://effects/glitch_head/GlitchHead.tscn")
	for i: int in stress_head_count:
		var h: Node3D = scene.instantiate() as Node3D
		stress_row.add_child(h)
		h.position = Vector3(-4.75 + 0.5 * float(i), 0.0, 0.0)


func _set_hud_text() -> void:
	hud_label.text = "1-4 state  B burst  F flash  O overclock  E execution  D damage  L low hp  K keyboard broken  C chapter  R restore  N 20 heads"
