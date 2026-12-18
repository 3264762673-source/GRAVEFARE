extends "res://game/d54/m5_dawn/build_d54_m5.gd"
## Regenerate only the Grey Line route using the original bridge bake.
## godot --headless --script res://tools/field/service_route.gd -- --write
## Omit --write to compare every vertex and polygon with the live resource.

const LIVE := "res://game/greyline/dawn/FieldDawn.tscn"
const OUTPUT := "res://game/greyline/dawn/ServiceRoute.tres"


func _run() -> void:
	var station: Node3D = (load(LIVE) as PackedScene).instantiate()
	var region: NavigationRegion3D = station.get_node(^"Generated/Navigation")
	var old: NavigationMesh = region.navigation_mesh
	var geo: Node3D = region.get_node(^"Geometry")
	if not geo.has_node(^"Ground/ServiceYard/Collision/Shape"):
		push_error("Missing service yard slab")
		station.free()
		quit(2)
		return
	# The mission and the moving gates never enter the bake. The raised
	# bridge is represented by its lowered deck just as in the parent map.
	region.get_parent().remove_child(region)
	station.free()
	_level = region
	root.add_child(region)
	_slab(
			geo,
			"BridgeNavProxy",
			Vector3(-2.4, -0.3, HINGE_Z - BRIDGE_LEN - 0.2),
			Vector3(2.4, 0.0, HINGE_Z + 0.2),
			M_WOOD,
			&"",
			true
	)
	_bake(region)
	var fresh: NavigationMesh = region.navigation_mesh
	var entries: int = fresh.get_polygon_count()
	var valid: bool = entries > 0 and not fresh.vertices.is_empty()
	if OS.get_cmdline_user_args().has("--write"):
		valid = valid and ResourceSaver.save(fresh, OUTPUT) == OK
	else:
		valid = valid and old.resource_path == OUTPUT and entries == old.get_polygon_count()
		var prior: PackedVector3Array = old.vertices
		var now: PackedVector3Array = fresh.vertices
		valid = valid and now.size() == prior.size()
		if valid:
			for i in prior.size():
				valid = valid and now[i].is_equal_approx(prior[i])
			for i in entries:
				valid = valid and old.get_polygon(i) == fresh.get_polygon(i)
	print(
			"SERVICE_ROUTE_RESULT polygons=%d vertices=%d failures=%d"
			% [entries, fresh.vertices.size(), int(not valid)]
	)
	region.free()
	quit(int(not valid))
