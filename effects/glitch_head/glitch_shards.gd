class_name GlitchShards
extends Node3D
## Glitch shard bursts (FX-02): cyan/magenta (chapter 1) or green (chapter 2) pixel squares and
## mojibake glyphs. Registers the EffectsDirector provider &"glitch_shards" with arguments
## [position: Vector3, direction: Vector3, intensity: float] (FX-01 T4 gibs use it).
## Without a director, call GlitchShards.emit_at(from_node, position, direction, intensity, chapter).

const SCENE_PATH := "res://effects/glitch_head/GlitchShards.tscn"
const GROUP := &"glitch_shards"

@export var palettes: Array[GlitchPalette] = []
@export var chapter: int = 1

var _slots: Array[GlitchShardSlot] = []
var _serial: int = 0
var _budget: float = 1.0
var _director: Node = null
var _hold_left: float = 0.0
var fired_count: int = 0


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group(&"effects_module")
	for c: Node in $Slots.get_children():
		if c is GlitchShardSlot:
			_slots.append(c as GlitchShardSlot)
	var dir_script: Script = load("res://effects/effects_director.gd") as Script
	var director: Node = dir_script.call(&"find", self) if dir_script != null else null
	if director != null:
		effects_director_ready(director)


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director):
		_director.call(&"unregister_owner", self)


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	director.call(&"register_provider", &"glitch_shards", _provide)
	director.connect(&"chapter_changed", func(c: int) -> void: chapter = c)
	director.connect(&"quality_changed", func(_l: StringName, s: float) -> void: _budget = s)
	director.connect(&"cleared", clear)
	director.connect(&"hold_requested", hold)
	chapter = int(director.get(&"chapter"))
	_budget = float(director.get(&"budget_scale"))


func _process(delta: float) -> void:
	if _hold_left > 0.0:
		_hold_left -= delta / maxf(Engine.time_scale, 0.01)
		if _hold_left <= 0.0:
			for s: GlitchShardSlot in _slots:
				s.set_hold(false)


func _provide(pos: Vector3, direction: Vector3, intensity: float) -> void:
	fire(pos, direction, intensity)


## Fires one burst. `chapter_override` 0 = current chapter.
func fire(pos: Vector3, direction: Vector3, intensity: float = 1.0, chapter_override: int = 0) -> void:
	if _slots.is_empty():
		return
	var slot: GlitchShardSlot = null
	for s: GlitchShardSlot in _slots:
		if not s.is_busy() and (slot == null or s.serial < slot.serial):
			slot = s
	if slot == null:
		slot = _slots[0]
		for s: GlitchShardSlot in _slots:
			if s.serial < slot.serial:
				slot = s
	_serial += 1
	slot.serial = _serial
	var ch: int = chapter_override if chapter_override > 0 else chapter
	var pal: GlitchPalette = palettes[clampi(ch - 1, 0, palettes.size() - 1)] if not palettes.is_empty() else null
	slot.fire(pos, direction, intensity, pal.shards if pal != null else null, _budget)
	fired_count += 1


func clear() -> void:
	for s: GlitchShardSlot in _slots:
		s.stop()


func hold(seconds: float) -> void:
	_hold_left = maxf(_hold_left, seconds)
	for s: GlitchShardSlot in _slots:
		s.set_hold(true)


func busy_slots() -> int:
	var n: int = 0
	for s: GlitchShardSlot in _slots:
		if s.is_busy():
			n += 1
	return n


## Fires through the active GlitchShards; creates one under the current scene if none exists.
## Untyped on purpose: naming this script's own class here made the game report renderer
## resource leaks at exit.
static func emit_at(from: Node, pos: Vector3, direction: Vector3, intensity: float = 1.0, chapter_value: int = 0, _cells: PackedInt32Array = PackedInt32Array()) -> void:
	if from == null or not from.is_inside_tree():
		return
	var tree: SceneTree = from.get_tree()
	var shards: Node = tree.get_first_node_in_group(GROUP)
	if shards == null:
		var parent: Node = tree.current_scene if tree.current_scene != null else tree.root
		shards = (load(SCENE_PATH) as PackedScene).instantiate()
		parent.add_child(shards)
	shards.call(&"fire", pos, direction, intensity, chapter_value)
