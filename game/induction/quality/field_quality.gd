extends Node
## Local decorative fixtures only. The two cool fills behind approaching enemies,
## moving mechanisms, emissive navigation, telegraphs and shot lights stay on.

@export var high_only: Array[NodePath] = []
@export var medium_and_up: Array[NodePath] = []
## All tiers share the same cap on simultaneous local lights. Leave the
## authored fade duration intact and move only the far end of scenic pools.
@export var scenery: Array[NodePath] = []
@export var fade_ends: Dictionary[String, float] = {}

var _high: Array[Node3D] = []
var _medium: Array[Node3D] = []


func _ready() -> void:
	_reserve_lights()
	var director: EffectsDirector = EffectsDirector.find(self)
	if director == null:
		return
	_collect(high_only, _high)
	_collect(medium_and_up, _medium)
	director.quality_changed.connect(_apply_tier)
	_apply_tier(director.quality_level, director.budget_scale)


func _reserve_lights() -> void:
	for path: NodePath in scenery:
		var branch: Node = get_node_or_null(path)
		if branch == null:
			continue
		for pattern: String in fade_ends:
			for lamp: OmniLight3D in branch.find_children(pattern, "OmniLight3D", true, false):
				var start: float = fade_ends[pattern] - lamp.distance_fade_length
				if lamp.distance_fade_enabled and start > 0.0 and start < lamp.distance_fade_begin:
					lamp.distance_fade_begin = start


func _collect(paths: Array[NodePath], fixtures: Array[Node3D]) -> void:
	for path: NodePath in paths:
		var fixture: Node3D = get_node_or_null(path) as Node3D
		# Never turn on a fixture that the author disabled in the scene.
		if fixture != null and fixture.visible:
			fixtures.append(fixture)


func _apply_tier(tier: StringName, _budget: float) -> void:
	for fixture: Node3D in _high:
		fixture.visible = tier == &"high"
	for fixture: Node3D in _medium:
		fixture.visible = tier != &"low"
