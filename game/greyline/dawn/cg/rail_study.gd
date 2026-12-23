extends Node3D
## E11 insert. The live game never references this stage. Only rail scenery
## enters this tree. Neither the mission nor its character is started.

const GROUND := "Generated/Navigation/Geometry/Ground/"
const LAYER := 131072
# Retain texture owners until this viewport has finished drawing.
var _source: PackedScene
var track: Curve3D
var travel: float
var _start: float
var _accel: float
var _half: float
var _speed: float
var _metal: Dictionary[GeometryInstance3D, Material] = {}

@onready var cart: Node3D = $Cart
@onready var lens: Camera3D = $Cart/Lens
@onready var hand: Node3D = $Cart/Hand
@onready var rail: Node3D = $Cart/SeatRail/RailReply


func _ready() -> void:
	_source = load("res://game/greyline/dawn/FieldDawn.tscn")
	var site: Node3D = _source.instantiate()
	var vehicle: Node3D = site.get_node("Track/Cart")
	_start = vehicle.start_progress_m
	_accel = vehicle.acceleration
	_half = vehicle.bogie_half_spacing
	_speed = site.get_node("Mission").ride_speed
	track = site.get_node("Track/Path").curve
	for path: String in [
		"WorldEnvironment",
		"Lights/Sun",
		"Track/Bed",
		GROUND + "Yard",
		GROUND + "TrackRoad",
	]:
		_take(site.get_node(path), self)
	for path: String in ["Deck", "Headlights"]:
		_take(vehicle.get_node(path), cart)
	$Cart/Headlights.show()
	site.free()
	$Cart/SeatRail.pose(true, 1.0, true)
	for node: GeometryInstance3D in [
		rail.get_node("Cap"),
		rail.get_node("Rim"),
		rail.get_node("Left"),
		rail.get_node("Right"),
		$Cart/SeatRail/LeftSlots,
		$Cart/SeatRail/LeftRail,
	]:
		_metal[node] = node.material_override
		node.layers = LAYER
	sample(0.0)


func _take(item: Node, parent: Node) -> void:
	# Keep the scene-authored local transforms, materials and lighting.
	# Physics is never started for the original floor or cart.
	if item is MeshInstance3D:
		for child: Node in item.get_children():
			if child is CollisionObject3D:
				child.free()
	for child: Node in item.find_children("*", "", true, false):
		child.owner = null
	item.owner = null
	item.get_parent().remove_child(item)
	parent.add_child(item)


func camera_for(view: String, impacts: bool) -> Camera3D:
	var clay: bool = view != "beauty"
	rail.show_water = impacts and not clay
	hand.review_mode(clay, impacts and not clay)
	for part: GeometryInstance3D in _metal:
		if clay:
			part.material_override = hand.rim_clay if part.name == &"Cap" else hand.plate_clay
		else:
			part.material_override = _metal[part]
	match view:
		"side":
			return $Cart/Hand/Side
		"front":
			return $Cart/Hand/Front
	return lens


func sample(t: float) -> void:
	# Closed form of the production cart acceleration avoids accumulating
	# a rounding error across editor seeks. Use both bogies on its real path.
	var ramp: float = minf(_speed / _accel, t)
	travel = 0.5 * _accel * ramp * ramp + _speed * (t - ramp)
	var distance: float = _start + travel
	var forward: Vector3 = (
			track.sample_baked(distance + _half)
			- track.sample_baked(distance - _half)
	)
	cart.transform = Transform3D(Basis.looking_at(forward), track.sample_baked(distance))
	rail.sample(t)
	hand.sample(t)
