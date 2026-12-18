extends Node3D
## GoreDemo: press 1-5 to trigger tiers T1-T5 on the nearest dummy, 6 = close kill (screen
## splash), 7 = melee heavy hit (blood arc), C = toggle chapter, Q = cycle quality,
## R = clear residue. Events go through the real CombatEvents bus and EffectsDirector,
## exactly as gameplay emits them; the dummies stand in for enemies (group "enemy").

## Dummies hit in turn (left to right).
@export var dummy_paths: Array[NodePath]
## Camera used as the attacker position.
@export var camera_path: NodePath = ^"Camera3D"
## Distance used for normal (non close-kill) hits, metres.
@export var far_distance: float = 9.0

@onready var _camera: Camera3D = get_node(camera_path) as Camera3D
@onready var _label: Label = $UI/Help as Label

var _next_dummy: int = 0
var _chapter: int = 1
var _quality_index: int = 0
var _rng := RandomNumberGenerator.new()
const QUALITIES: Array[StringName] = [&"high", &"medium", &"low"]


func _ready() -> void:
	_rng.seed = 4242
	_update_label()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_1:
			trigger(1)
		KEY_2:
			trigger(2)
		KEY_3:
			trigger(3)
		KEY_4:
			trigger(4)
		KEY_5:
			trigger(5)
		KEY_6:
			trigger_close_kill()
		KEY_7:
			trigger(2, true)
		KEY_C:
			toggle_chapter()
		KEY_Q:
			cycle_quality()
		KEY_R:
			var director: EffectsDirector = EffectsDirector.find(self)
			if director != null:
				director.clear()


## Emits the events gameplay would emit for one hit of the given tier on the next dummy.
func trigger(tier: int, melee: bool = false, dummy_index: int = -1, distance_override: float = -1.0) -> HitInfo:
	var dummy: Node3D = _pick_dummy(dummy_index)
	if dummy == null:
		return null
	var info := HitInfo.new()
	info.attacker = _camera
	info.target = dummy
	var chest: Vector3 = dummy.global_position + Vector3(0.0, 1.25 + _rng.randf_range(-0.15, 0.15), 0.0)
	var from: Vector3 = _camera.global_position
	info.direction = (chest - from).normalized()
	info.position = chest - info.direction * 0.35
	info.normal = -info.direction
	info.tier = tier
	info.is_melee = melee or tier == 4
	info.weapon_id = &"axe" if info.is_melee else (&"mp133" if tier >= 3 else &"glock17")
	info.is_weakpoint = tier == 2 and not melee
	info.killed = tier >= 3
	info.overkill = tier >= 4
	info.damage = 20.0 * tier
	info.distance = distance_override if distance_override >= 0.0 else far_distance
	info.region = [&"arm_l", &"arm_r", &"leg_l", &"leg_r", &"torso"][_rng.randi() % 5]
	var director: EffectsDirector = EffectsDirector.find(self)
	if tier == 5 and director != null and not director.overclock_active:
		CombatEvents.overclock_started.emit()
	if tier < 5 and director != null and director.overclock_active:
		CombatEvents.overclock_ended.emit()
	if tier == 4:
		CombatEvents.execution_started.emit(dummy)
	CombatEvents.hit_landed.emit(info)
	if info.killed:
		CombatEvents.enemy_killed.emit(dummy, info)
	if tier == 4:
		CombatEvents.execution_finished.emit(dummy)
	if info.killed and dummy.has_method(&"knock_down"):
		dummy.call(&"knock_down", info)
	return info


## A kill within 3 m of the camera: blood flies at the screen.
func trigger_close_kill() -> HitInfo:
	return trigger(3, false, 1, 3.0)


func toggle_chapter() -> void:
	_chapter = 2 if _chapter == 1 else 1
	CombatEvents.level_started.emit(&"gore_demo", _chapter)
	var env := $WorldEnvironment as WorldEnvironment
	if env != null and env.environment != null:
		env.environment.background_color = Color8(0x05, 0x0C, 0x14) if _chapter == 1 else Color8(0x0E, 0x0A, 0x02)
	for dummy: Node in get_tree().get_nodes_in_group(&"enemy"):
		if dummy.has_method(&"stand_up"):
			dummy.call(&"stand_up")
	_update_label()


func cycle_quality() -> void:
	_quality_index = (_quality_index + 1) % QUALITIES.size()
	var director: EffectsDirector = EffectsDirector.find(self)
	if director != null:
		director.set_quality(QUALITIES[_quality_index])
	_update_label()


func _pick_dummy(index: int) -> Node3D:
	if dummy_paths.is_empty():
		return null
	var i: int = index if index >= 0 else _next_dummy
	if index < 0:
		_next_dummy = (_next_dummy + 1) % dummy_paths.size()
	var dummy: Node3D = get_node_or_null(dummy_paths[i % dummy_paths.size()]) as Node3D
	if dummy != null and dummy.has_method(&"stand_up"):
		dummy.call(&"stand_up")
	return dummy


func _update_label() -> void:
	if _label != null:
		_label.text = "1-5: T1-T5   6: close kill   7: melee hit   C: chapter %d   Q: quality %s   R: clear" % [_chapter, QUALITIES[_quality_index]]


func _process(_delta: float) -> void:
	var gore: GoreFX = get_node_or_null(^"EffectsDirector/Gore") as GoreFX
	if gore != null and _label != null and Engine.get_process_frames() % 15 == 0:
		var s: Dictionary = gore.stats()
		$UI/Stats.text = "emitters %d/%d   gibs %d/%d   decals %d/%d   fps %d" % [
			s["active_emitters"], s["emitter_limit"], s["simulated_gibs"], s["gib_limit"],
			s["decals"], s["decal_limit"], Engine.get_frames_per_second()]
