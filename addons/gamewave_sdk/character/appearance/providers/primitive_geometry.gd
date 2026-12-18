extends RefCounted

## Returns a standard material with [param color] and [param metallic].
static func material(color: Color, metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.72
	mat.metallic = metallic
	return mat

## Adds [param geometry] to [param parent] at [param at] and returns the instance.
static func mesh(parent: Node3D, geometry: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = geometry
	instance.material_override = material(color)
	instance.position = at
	parent.add_child(instance)
	return instance

## Adds a box to [param parent].
static func box(parent: Node3D, at: Vector3, dimensions: Vector3, color: Color) -> MeshInstance3D:
	var geometry := BoxMesh.new()
	geometry.size = dimensions
	return mesh(parent, geometry, at, color)

## Adds a cylinder to [param parent].
static func cylinder(parent: Node3D, at: Vector3, radius: float, height: float, color: Color) -> MeshInstance3D:
	var geometry := CylinderMesh.new()
	geometry.top_radius = radius
	geometry.bottom_radius = radius
	geometry.height = height
	geometry.radial_segments = 48
	return mesh(parent, geometry, at, color)

## Adds a rod between points [param a] and [param b].
static func rod(parent: Node3D, a: Vector3, b: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var result := cylinder(parent, (a + b) * 0.5, radius, a.distance_to(b), color)
	result.quaternion = Quaternion(Vector3.UP, (b - a).normalized())
	return result

## Adds a rounded box to [param parent].
static func rounded_box(parent: Node3D, at: Vector3, dimensions: Vector3, color: Color, radius: float = .035) -> MeshInstance3D:
	return mesh(parent,_from_arrays(_rounded_box_arrays(dimensions,radius)),at,color)

static func _rounded_box_arrays(dimensions: Vector3, radius: float) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := dimensions * .5
	var r := minf(radius, minf(half.x, minf(half.y, half.z)) * .45)
	var inner := half - Vector3.ONE * r
	for normal in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
		var u := Vector3.UP if absf(normal.x) > .5 else Vector3.RIGHT
		var v: Vector3 = normal.cross(u)
		var hu: float = half.dot(u.abs())
		var hv: float = half.dot(v.abs())
		var hn: float = half.dot(normal.abs())
		var xs := [-hu, -hu + r, hu - r, hu]
		var ys := [-hv, -hv + r, hv - r, hv]
		for x in 3:
			for y in 3:
				for index in [Vector2i(x,y), Vector2i(x+1,y+1), Vector2i(x+1,y), Vector2i(x,y), Vector2i(x,y+1), Vector2i(x+1,y+1)]:
					var point: Vector3 = normal * hn + u * xs[index.x] + v * ys[index.y]
					var core := point.clamp(-inner, inner)
					var bevel_normal := (point - core).normalized()
					st.set_normal(bevel_normal)
					st.add_vertex(core + bevel_normal * r)
	st.index()
	return st.commit_to_arrays()

static func _from_arrays(arrays: Array) -> ArrayMesh:
	var geometry := ArrayMesh.new()
	geometry.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return geometry
