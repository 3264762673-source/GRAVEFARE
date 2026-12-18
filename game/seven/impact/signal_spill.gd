extends MeshInstance3D
## The existing lamp owns travel and charge. This surface receives one
## confirmed resting point and shares its pulse phase with the glass.

@export_range(0.0, 0.4, 0.01) var return_gain: float = 0.29
var _deck: Node3D
var _deck_pose: Transform3D
var _phase: float = 0.0
var _strength: float = 0.0
var _settled: bool = false
var _running: bool = false
@onready var _coat: ShaderMaterial = material_override
@onready var _glass: ShaderMaterial = $"../Body".material_override


func _ready() -> void:
	var director: Node = get_node_or_null(^"../../../EffectsDirector")
	if director != null and director.has_signal(&"cleared"):
		director.connect(&"cleared", retire)


func begin(strength: float) -> void:
	retire()
	_running = true
	_strength = strength
	advance(0.0)


func reduce(strength: float) -> void:
	if not _running or strength >= _strength:
		return
	_strength = strength
	_draw_return()


func settle(hit: KinematicCollision3D) -> void:
	if not _running:
		return
	_settled = true
	var up: Vector3 = hit.get_normal()
	var deck: Node3D = hit.get_collider() as Node3D
	if _strength <= 0.0 or return_gain <= 0.0 or up.y < 0.94 or not deck is StaticBody3D:
		return
	var at: Vector3 = hit.get_position()
	var surface := Basis.looking_at(-up, Vector3.FORWARD)
	# Trace from the actual contact to each corner once, on settlement.
	# A vertical probe could start inside a step or miss a narrow divider.
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(at + up * 0.08, at, 1)
	query.hit_from_inside = true
	var half: Vector2 = (mesh as QuadMesh).size * 0.5
	for corner: Vector2 in [Vector2.ONE, -Vector2.ONE, Vector2(1, -1), Vector2(-1, 1)]:
		var probe: Vector3 = at + surface * Vector3(half.x * corner.x, half.y * corner.y, 0)
		query.to = probe + (probe - query.from) * 0.2
		var support: Dictionary = space.intersect_ray(query)
		if support.get("collider") != deck or probe.distance_to(support.position) > 0.01:
			return
	_deck = deck
	_deck_pose = deck.global_transform
	var plane := Transform3D(surface, at + up * 0.011)
	# Keep the real landing and the four support checks on the solid deck.
	# Only the reflected patch follows the visible runner in the nave.
	var host: Node = get_node_or_null(^"../../..")
	var stage: Node = host.get(&"level") if host != null else null
	if up.is_equal_approx(Vector3.UP) and is_instance_valid(stage):
		var hall: Node = stage.get_node_or_null(^"GlassHall")
		if hall != null:
			plane.origin.y = hall.deck_light_height(plane * get_aabb())
	global_transform = plane


func advance(seconds: float) -> void:
	if not _running:
		return
	_phase = 0.5 - 0.5 * cos(seconds * TAU * 1.65)
	_draw_return()


func _draw_return() -> void:
	if (
			_deck != null
			and (
					not is_instance_valid(_deck)
					or not _deck.is_visible_in_tree()
					or _deck.is_queued_for_deletion()
					or not _deck.global_transform.is_equal_approx(_deck_pose)
			)
	):
		_deck = null
	var low: float = 0.77 if _settled else 0.96
	var rise: float = 0.34 if _settled else 0.44
	_glass.set_shader_parameter(&"signal_energy", low + _strength * rise * _phase)
	var gain: float = 0.0
	if is_instance_valid(_deck):
		gain = _strength * return_gain * lerpf(0.56, 1.0, _phase)
	_coat.set_shader_parameter(&"gain", gain)
	visible = gain > 0.0


func retire() -> void:
	hide()
	_deck = null
	_running = false
	_settled = false
	_strength = 0.0
	_coat.set_shader_parameter(&"gain", 0.0)
	_glass.set_shader_parameter(&"signal_energy", 0.0)
