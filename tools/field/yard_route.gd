extends "res://game/d54/m3_railyard/build_d54_m3.gd"
## Retain the parent map's static-collider bake. Only the Grey Line yard
## shortens the western wall to the edge of the original switch port.
## godot --headless --script res://tools/field/yard_route.gd -- --write
## Omit --write to check every vertex and polygon against the live mesh.

const LIVE := "res://game/greyline/yard/FieldRailyard.tscn"
const OUTPUT := "res://game/greyline/yard/YardRoute.tres"


func _run() -> void:
	var field: Node3D = (load(LIVE) as PackedScene).instantiate()
	var region: NavigationRegion3D = field.get_node(^"Generated/Navigation")
	var original: NavigationMesh = region.navigation_mesh
	var wall: MeshInstance3D = region.get_node(^"Geometry/Walls/W_a")
	var collision: CollisionShape3D = wall.get_node(^"Collision/Shape")
	var shape := collision.shape as BoxShape3D
	var size := Vector3(1, 6, 100)
	var valid: bool = (
			shape != null
			and shape.size.is_equal_approx(size)
			and wall.get_aabb().size.is_equal_approx(size)
			and wall.position.is_equal_approx(Vector3(-30.5, 3, 30))
	)
	if not valid:
		push_error("West wall must stop at the southern W1 post")
		field.free()
		quit(2)
		return
	# The movers, cart and encounters never enter this source group.
	region.get_parent().remove_child(region)
	field.free()
	_level = region
	root.add_child(region)
	_bake(region)
	var baked: NavigationMesh = region.navigation_mesh
	var count: int = baked.get_polygon_count()
	var vertices: PackedVector3Array = baked.vertices
	valid = count > 0 and not vertices.is_empty()
	if OS.get_cmdline_user_args().has("--write"):
		valid = valid and ResourceSaver.save(baked, OUTPUT) == OK
	else:
		valid = valid and original.resource_path == OUTPUT and count == original.get_polygon_count()
		var previous: PackedVector3Array = original.vertices
		valid = valid and vertices.size() == previous.size()
		if valid:
			for i in vertices.size():
				valid = valid and vertices[i].is_equal_approx(previous[i])
			for i in count:
				valid = valid and baked.get_polygon(i) == original.get_polygon(i)
	print("YARD_ROUTE polygons=%d vertices=%d" % [count, vertices.size()])
	print("YARD_ROUTE_RESULT checks=%d failures=%d" % [count + vertices.size(), int(not valid)])
	region.free()
	quit(int(not valid))
