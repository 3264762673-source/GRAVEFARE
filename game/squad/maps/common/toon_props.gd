extends RefCounted
## Code-built themed props for the SQ-MAP hero-squad maps (SQ-MAP34: garden, junkyard).
## Static builders add their nodes straight under a caller-supplied parent (the map's `Props` or
## `Background`), so the generated map scene keeps every prop as an editable node. Meshes are
## low-poly block/primitive shapes with wide colour blocks; a `mats` dictionary supplies one
## material per surface key so a theme only changes the palette, not the geometry.
## Collision: cover props root at a StaticBody3D with simple primitive shapes on layer 1, so the
## offline nav bake (`squad_nav_source` group) picks them up. Pure decoration has no body.

const TAU_ := TAU


# ------------------------------------------------------------------ primitives

static func box_mesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func cyl_mesh(radius: float, height: float, sides: int = 12) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = sides
	m.rings = 1
	return m


static func sphere_mesh(radius: float, segments: int = 12, rings: int = 6) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = rings
	return m


static func cone_mesh(radius: float, height: float, sides: int = 14) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = 0.02
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = sides
	m.rings = 1
	return m


static func mesh(parent: Node, node_name: String, m: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO,
		rot_deg: Vector3 = Vector3.ZERO, scale: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = m
	inst.material_override = mat
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = scale
	parent.add_child(inst)
	inst.owner = parent.owner if parent.owner != null else parent
	return inst


static func box(parent: Node, node_name: String, size: Vector3, mat: Material, pos: Vector3 = Vector3.ZERO,
		rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return mesh(parent, node_name, box_mesh(size), mat, pos, rot_deg)


static func cyl(parent: Node, node_name: String, radius: float, height: float, mat: Material,
		pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO, sides: int = 12) -> MeshInstance3D:
	return mesh(parent, node_name, cyl_mesh(radius, height, sides), mat, pos, rot_deg)


static func sphere(parent: Node, node_name: String, radius: float, mat: Material,
		pos: Vector3 = Vector3.ZERO, scale: Vector3 = Vector3.ONE) -> MeshInstance3D:
	return mesh(parent, node_name, sphere_mesh(radius), mat, pos, Vector3.ZERO, scale)


static func cone(parent: Node, node_name: String, radius: float, height: float, mat: Material,
		pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return mesh(parent, node_name, cone_mesh(radius, height), mat, pos)


static func body(parent: Node, node_name: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = node_name
	b.collision_layer = 1
	b.collision_mask = 0
	parent.add_child(b)
	b.owner = parent.owner if parent.owner != null else parent
	return b


static func shape(b: StaticBody3D, node_name: String, s: Shape3D, pos: Vector3 = Vector3.ZERO,
		rot_deg: Vector3 = Vector3.ZERO) -> CollisionShape3D:
	var c := CollisionShape3D.new()
	c.name = node_name
	c.shape = s
	c.position = pos
	c.rotation_degrees = rot_deg
	b.add_child(c)
	c.owner = b.owner
	return c


static func box_shape(size: Vector3) -> BoxShape3D:
	var s := BoxShape3D.new()
	s.size = size
	return s


static func cyl_shape(radius: float, height: float) -> CylinderShape3D:
	var s := CylinderShape3D.new()
	s.radius = radius
	s.height = height
	return s


static func sphere_shape(radius: float) -> SphereShape3D:
	var s := SphereShape3D.new()
	s.radius = radius
	return s


static func root(parent: Node, node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	n.owner = parent.owner if parent.owner != null else parent
	return n


# ------------------------------------------------------------------ garden

## Giant pastel mushroom: cream stalk, rounded cap with a few spots. Cover-sized solid.
static func mushroom(parent: Node, node_name: String, mats: Dictionary, scale: float, cap: Material,
		seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var stalk_h: float = 3.2 * scale
	var stalk_r: float = 0.7 * scale
	cyl(n, "Stalk", stalk_r, stalk_h, mats["stem"], Vector3(0, stalk_h * 0.5, 0), Vector3.ZERO, 10)
	var cap_r: float = 2.6 * scale
	sphere(n, "Cap", cap_r, cap, Vector3(0, stalk_h + cap_r * 0.35, 0), Vector3(1, 0.62, 1))
	for i in 5:
		var ang: float = TAU_ * float(i) / 5.0 + rng.randf() * 0.5
		var d: float = cap_r * 0.55
		sphere(n, "Spot_%d" % (i + 1), cap_r * 0.17, mats["spot"],
				Vector3(cos(ang) * d, stalk_h + cap_r * 0.62, sin(ang) * d))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "StalkShape", cyl_shape(stalk_r, stalk_h), Vector3(0, stalk_h * 0.5, 0))
	shape(b, "CapShape", sphere_shape(cap_r * 0.8), Vector3(0, stalk_h + cap_r * 0.3, 0))
	return n


## Candy-coloured flower: thin stem, a ring of flat petals and a bright centre. Decoration only.
static func flower(parent: Node, node_name: String, mats: Dictionary, scale: float, petal: Material,
		seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var h: float = 2.4 * scale
	cyl(n, "Stem", 0.16 * scale, h, mats["stem"], Vector3(0, h * 0.5, 0), Vector3.ZERO, 6)
	var pr: float = 1.1 * scale
	for i in 6:
		var ang: float = TAU_ * float(i) / 6.0 + rng.randf() * 0.3
		sphere(n, "Petal_%d" % (i + 1), pr, petal,
				Vector3(cos(ang) * pr * 0.8, h + 0.1 * scale, sin(ang) * pr * 0.8), Vector3(1, 0.35, 0.7))
	sphere(n, "Core", pr * 0.5, mats["flower_core"], Vector3(0, h + 0.25 * scale, 0), Vector3(1, 0.6, 1))
	return n


## Hedge trimmed into a speech bubble: a green block plus a small tail, with a pale window panel.
static func hedge_bubble(parent: Node, node_name: String, mats: Dictionary, size: Vector3,
		seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	box(n, "Hedge", size, mats["hedge"], Vector3(0, size.y * 0.5, 0))
	box(n, "Panel", Vector3(size.x * 0.62, size.y * 0.5, 0.35), mats["paper"],
			Vector3(0, size.y * 0.52, size.z * 0.5 + 0.05))
	box(n, "Tail", Vector3(size.x * 0.22, size.y * 0.22, 0.9), mats["hedge"],
			Vector3(-size.x * 0.18, 0.35, size.z * 0.5 + 0.4))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "HedgeShape", box_shape(size), Vector3(0, size.y * 0.5, 0))
	return n


## One giant standing book: coloured covers, cream page block and a spine. Wall / cover sized.
static func book_wall(parent: Node, node_name: String, mats: Dictionary, w: float, h: float, d: float,
		cover: Material) -> Node3D:
	var n: Node3D = root(parent, node_name)
	box(n, "Cover", Vector3(w, h, d), cover, Vector3(0, h * 0.5, 0))
	box(n, "Pages", Vector3(w * 0.9, h * 0.86, d + 0.12), mats["paper"], Vector3(0, h * 0.5, 0))
	box(n, "Spine", Vector3(w * 0.12, h, d + 0.06), cover, Vector3(-w * 0.44, h * 0.5, 0))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "Shape", box_shape(Vector3(w, h, d)), Vector3(0, h * 0.5, 0))
	return n


## Cream-stone castle on a hill: curtain walls, four corner towers with pastel roofs, gate arch,
## and battlements. Big landmark; solid with a few coarse collision boxes.
static func castle(parent: Node, node_name: String, mats: Dictionary, seed: int = 7) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var half: float = 11.0
	var wall_h: float = 6.5
	var th: float = 1.6
	# curtain walls
	box(n, "Wall_N", Vector3(half * 2.0, wall_h, th), mats["cream"], Vector3(0, wall_h * 0.5, -half))
	box(n, "Wall_S", Vector3(half * 2.0, wall_h, th), mats["cream"], Vector3(0, wall_h * 0.5, half))
	box(n, "Wall_E", Vector3(th, wall_h, half * 2.0), mats["cream"], Vector3(half, wall_h * 0.5, 0))
	box(n, "Wall_W", Vector3(th, wall_h, half * 2.0), mats["cream"], Vector3(-half, wall_h * 0.5, 0))
	# battlements on the north wall
	for i in 7:
		var x: float = -half + th * 0.5 + float(i) * (half * 2.0 - th) / 6.0
		box(n, "Meri_%d" % (i + 1), Vector3(1.4, 1.2, 1.4), mats["cream"], Vector3(x, wall_h + 0.6, -half))
	# corner towers
	for i in 4:
		var sx: float = -1.0 if i % 2 == 0 else 1.0
		var sz: float = -1.0 if i < 2 else 1.0
		var p := Vector3(sx * half, 0.0, sz * half)
		cyl(n, "Tower_%d" % (i + 1), 2.6, 11.0, mats["cream"], p + Vector3(0, 5.5, 0), Vector3.ZERO, 14)
		cone(n, "Roof_%d" % (i + 1), 3.1, 3.2, mats["roof"], p + Vector3(0, 12.6, 0))
		sphere(n, "Finial_%d" % (i + 1), 0.35, mats["roof"], p + Vector3(0, 14.4, 0))
	# keep (taller central tower)
	box(n, "Keep", Vector3(9.0, 12.0, 9.0), mats["cream"], Vector3(0, 6.0, 0))
	cone(n, "KeepRoof", 6.6, 4.2, mats["roof"], Vector3(0, 14.0, 0))
	# gate arch on the south wall
	box(n, "GateL", Vector3(1.6, 5.0, 2.2), mats["cream"], Vector3(-2.4, 2.5, half))
	box(n, "GateR", Vector3(1.6, 5.0, 2.2), mats["cream"], Vector3(2.4, 2.5, half))
	box(n, "GateLintel", Vector3(6.4, 1.4, 2.2), mats["cream"], Vector3(0, 5.6, half))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "Keep", box_shape(Vector3(9.0, 12.0, 9.0)), Vector3(0, 6.0, 0))
	shape(b, "WallN", box_shape(Vector3(half * 2.0, wall_h, th)), Vector3(0, wall_h * 0.5, -half))
	shape(b, "WallS", box_shape(Vector3(half * 2.0, wall_h, th)), Vector3(0, wall_h * 0.5, half))
	shape(b, "WallE", box_shape(Vector3(th, wall_h, half * 2.0)), Vector3(half, wall_h * 0.5, 0))
	shape(b, "WallW", box_shape(Vector3(th, wall_h, half * 2.0)), Vector3(-half, wall_h * 0.5, 0))
	for i in 4:
		var sx: float = -1.0 if i % 2 == 0 else 1.0
		var sz: float = -1.0 if i < 2 else 1.0
		shape(b, "TowerShape_%d" % (i + 1), cyl_shape(2.6, 11.0), Vector3(sx * half, 5.5, sz * half))
	return n


## Floating paper letter: a pale card quad with a few dark text bars. Drifts via the map Background.
static func paper_letter(parent: Node, node_name: String, mats: Dictionary, w: float, h: float) -> Node3D:
	var n: Node3D = root(parent, node_name)
	box(n, "Card", Vector3(w, h, 0.08), mats["paper"], Vector3.ZERO)
	for i in 3:
		box(n, "Text_%d" % (i + 1), Vector3(w * 0.6, h * 0.12, 0.04), mats["ink"],
				Vector3(0, h * (0.25 - 0.22 * float(i)), 0.06))
	return n


# ------------------------------------------------------------------ junkyard

## Low mound of keyboards: a rounded plastic hill with a couple of big keyboard slabs on top.
static func keyboard_hill(parent: Node, node_name: String, mats: Dictionary, radius: float,
		height: float, seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	sphere(n, "Mound", radius, mats["plastic"], Vector3(0, -radius * 0.35, 0),
			Vector3(1, height / radius + 0.35, 1))
	for s in 3:
		var ang: float = rng.randf_range(0.0, TAU_)
		var d: float = radius * rng.randf_range(0.15, 0.55)
		var p := Vector3(cos(ang) * d, height * 0.92, sin(ang) * d)
		var slab := root(n, "Keyboard_%d" % (s + 1))
		slab.position = p
		slab.rotation_degrees = Vector3(0.0, rng.randf_range(0.0, 180.0), rng.randf_range(-6.0, 6.0))
		var kw: float = 3.4
		box(slab, "Base", Vector3(kw, 0.35, kw * 0.42), mats["plastic"])
		for gx in 6:
			for gz in 2:
				box(slab, "Key_%d_%d" % [gx, gz], Vector3(0.42, 0.16, 0.5), mats["key"],
						Vector3(-kw * 0.42 + float(gx) * kw * 0.17, 0.24, -0.5 + float(gz) * 1.0))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "MoundShape", cyl_shape(radius * 0.92, height * 2.0), Vector3(0, height * 0.5 - 0.3, 0))
	return n


## Dead CRT monitor: dark case, recessed glowing screen, stand. Cover-sized.
static func monitor(parent: Node, node_name: String, mats: Dictionary, scale: float,
		screen: Material) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var w: float = 2.6 * scale
	var h: float = 2.2 * scale
	var d: float = 2.0 * scale
	box(n, "Case", Vector3(w, h, d), mats["case"], Vector3(0, h * 0.5, 0))
	box(n, "Screen", Vector3(w * 0.74, h * 0.66, 0.2), screen, Vector3(0, h * 0.52, d * 0.5))
	box(n, "Bezel", Vector3(w * 0.86, h * 0.78, 0.12), mats["plastic"], Vector3(0, h * 0.52, d * 0.5 + 0.02))
	box(n, "Stand", Vector3(w * 0.5, 0.4, d * 0.7), mats["plastic"], Vector3(0, 0.2, 0))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "Shape", box_shape(Vector3(w, h, d)), Vector3(0, h * 0.5, 0))
	return n


## Half-buried corrugated shipping container (rust). Sunk `buried` m into the ground.
static func container(parent: Node, node_name: String, mats: Dictionary, l: float, buried: float,
		seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var h: float = 2.8
	var d: float = 2.6
	var sink: float = clampf(buried, 0.0, h - 0.6)
	var y: float = h * 0.5 - sink
	box(n, "Shell", Vector3(l, h, d), mats["rust"], Vector3(0, y, 0))
	for i in 8:
		var x: float = -l * 0.5 + l * (float(i) + 0.5) / 8.0
		box(n, "Rib_%d" % (i + 1), Vector3(l / 18.0, h * 0.94, d + 0.1), mats["rust_dark"], Vector3(x, y, 0))
	box(n, "DoorLine", Vector3(0.35, h * 0.9, d + 0.14), mats["rust_dark"], Vector3(l * 0.42, y, 0))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "Shape", box_shape(Vector3(l, h - sink, d)), Vector3(0, (h - sink) * 0.5, 0))
	return n


## Stack of tyres. Cover-sized.
static func tire_stack(parent: Node, node_name: String, mats: Dictionary, count: int,
		seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var r: float = 1.3
	var y: float = 0.0
	for i in count:
		cyl(n, "Tire_%d" % (i + 1), r, 0.6, mats["tire"], Vector3(rng.randf_range(-0.2, 0.2), y + 0.3, rng.randf_range(-0.2, 0.2)), Vector3.ZERO, 16)
		y += 0.6
	var b: StaticBody3D = body(n, "Body")
	shape(b, "Shape", cyl_shape(r, y), Vector3(0, y * 0.5, 0))
	return n


## Lean-to barrier of scrap sheet metal plates. Cover-sized.
static func sheet_barrier(parent: Node, node_name: String, mats: Dictionary, seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for i in 3:
		var p := Vector3(-2.2 + float(i) * 2.2, 1.3, rng.randf_range(-0.4, 0.4))
		box(n, "Sheet_%d" % (i + 1), Vector3(2.4, 2.6, 0.12), mats["rust"],
				p, Vector3(14.0, rng.randf_range(-12.0, 12.0), 0.0))
	var b: StaticBody3D = body(n, "Body")
	shape(b, "Shape", box_shape(Vector3(6.6, 2.6, 1.2)), Vector3(0, 1.3, 0))
	return n


## Toxic barrel: rusted drum with a glowing green band (the junkyard's poison-green accent).
static func toxic_barrel(parent: Node, node_name: String, mats: Dictionary, seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	cyl(n, "Drum", 0.8, 2.2, mats["rust"], Vector3(0, 1.1, 0), Vector3.ZERO, 14)
	cyl(n, "Band", 0.83, 0.4, mats["toxic"], Vector3(0, 1.5, 0), Vector3.ZERO, 14)
	cyl(n, "Lid", 0.82, 0.2, mats["rust_dark"], Vector3(0, 2.25, 0), Vector3.ZERO, 14)
	var b: StaticBody3D = body(n, "Body")
	shape(b, "Shape", cyl_shape(0.8, 2.2), Vector3(0, 1.1, 0))
	return n


## Lattice radio mast silhouette for the background. No collision (far scenery).
static func radio_tower(parent: Node, node_name: String, mats: Dictionary, height: float,
		seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	var levels: int = 6
	var base_r: float = 2.6
	for i in levels:
		var t: float = float(i) / float(levels)
		var r: float = lerpf(base_r, 0.5, t)
		var y: float = height * t
		box(n, "Ring_%d" % (i + 1), Vector3(r * 2.0, 0.18, r * 2.0), mats["steel"], Vector3(0, y, 0))
	for i in 4:
		var ang: float = TAU_ * float(i) / 4.0
		box(n, "Leg_%d" % (i + 1), Vector3(0.2, height, 0.2), mats["steel"],
				Vector3(cos(ang) * (base_r + 0.5) * 0.5, height * 0.5, sin(ang) * (base_r + 0.5) * 0.5),
				Vector3(0.0, 0.0, rad_to_deg(atan2(cos(ang) * (base_r - 0.5), height) * 0.6)))
	return n


## Giant broken robot skeleton: spine, rib cage, skull and shoulder arms, half sunk in the sand.
static func robot_bones(parent: Node, node_name: String, mats: Dictionary, scale: float,
		seed: int = 1) -> Node3D:
	var n: Node3D = root(parent, node_name)
	box(n, "Spine", Vector3(2.2 * scale, 1.6 * scale, 34.0 * scale), mats["bone"],
			Vector3(0, 2.0 * scale, 0))
	for i in 6:
		var z: float = -12.0 * scale + float(i) * 4.8 * scale
		var rr: float = (9.0 - float(i) * 0.6) * scale
		# rib arc: a squashed torus ring is heavy; use two slanted bars instead
		box(n, "RibL_%d" % (i + 1), Vector3(0.7 * scale, 11.0 * scale, 0.7 * scale), mats["bone"],
				Vector3(-rr * 0.5, 6.5 * scale, z), Vector3(0.0, 0.0, -26.0))
		box(n, "RibR_%d" % (i + 1), Vector3(0.7 * scale, 11.0 * scale, 0.7 * scale), mats["bone"],
				Vector3(rr * 0.5, 6.5 * scale, z), Vector3(0.0, 0.0, 26.0))
	box(n, "Skull", Vector3(7.0 * scale, 6.0 * scale, 8.0 * scale), mats["bone"],
			Vector3(0, 4.0 * scale, -20.0 * scale), Vector3(-18.0, 0.0, 0.0))
	var eye: Material = mats["toxic"]
	box(n, "EyeL", Vector3(1.6 * scale, 1.0 * scale, 0.4 * scale), eye, Vector3(-1.6 * scale, 4.6 * scale, -23.6 * scale))
	box(n, "EyeR", Vector3(1.6 * scale, 1.0 * scale, 0.4 * scale), eye, Vector3(1.6 * scale, 4.6 * scale, -23.6 * scale))
	for s: float in [-1.0, 1.0]:
		box(n, "Arm_%d" % int(s), Vector3(1.2 * scale, 1.2 * scale, 20.0 * scale), mats["bone"],
				Vector3(s * 8.0 * scale, 3.6 * scale, -2.0 * scale), Vector3(0.0, s * 34.0, 0.0))
	return n
