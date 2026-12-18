extends RefCounted
## Builds ArenaCore.tscn (final arena skeleton, design.md §7 row 5): a 60 m disc of 16 tiles
## (inner 4 + middle 6 + outer 6), each its own AnimatableBody3D so SQ-ENEMY can drop it, ringed by
## data falls. Called from build_squad_maps.gd (`arena`), which bakes navigation and saves.

const IB := preload("res://game/squad/maps/common/island_builder.gd")
const DIR := "res://game/squad/maps/arena_core"
const RINGS := [[0.0, 10.0, 4], [10.0, 20.0, 6], [20.0, 30.0, 6]]
const THICK := 2.0
const TILE_RADIUS := [4.0, 6.0, 8.5]
const LIB := "res://game/squad/maps/materials/library/"
const SM := preload("res://game/squad/maps/common/stylized_materials.gd")


static func _emissive(name: String, color: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	m.roughness = 0.45
	return m


static func _textured(name: String, albedo: Texture2D, normal: Texture2D, rough: Texture2D,
		color: Color, uv_scale: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.albedo_texture = albedo
	m.albedo_color = color
	m.uv1_scale = Vector3(uv_scale, uv_scale, 1.0)
	m.metallic = 0.2
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if rough != null:
		m.roughness_texture = rough
	if normal != null:
		m.normal_enabled = true
		m.normal_texture = normal
		m.normal_scale = 0.6
	return m


func build(b: Object) -> Node3D:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + "/meshes"))
	var arena := Node3D.new()
	arena.name = "ArenaCore"
	arena.set_script(load("res://game/squad/maps/squad_map.gd"))
	arena.set(&"map_id", &"arena_core")
	arena.set(&"theme", &"core")
	arena.set(&"display_key", "squad.arena")
	arena.set(&"display_default", "Algorithm Core")
	b.call(&"add_environment", arena, {
		"sky_top": Color("#2a1840"), "sky_horizon": Color("#7a3a5c"), "ground_bottom": Color("#120a1c"),
		"ambient": Color("#8c80cc"), "ambient_energy": 0.3, "fog": Color("#5a2c58"), "fog_density": 0.004,
		"sun_color": Color("#ffd9a0"), "sun_energy": 0.9, "sun_dir": Vector3(-0.5, -0.7, 0.5),
		"shadow_distance": 60.0,
		"accent_lights": [
			[&"Core", Vector3(0, 2.5, -6), Color("#ff4fa8"), 1.6, 8],
			[&"Ring_1", Vector3(14, 2.5, 8), Color("#ffc04a"), 1.2, 6],
			[&"Ring_2", Vector3(-14, 2.5, 8), Color("#ffc04a"), 1.2, 6],
			[&"Ring_3", Vector3(0, 2.5, -20), Color("#ffc04a"), 1.2, 6],
		],
	})
	var floor_mat: Material = load(DIR + "/materials/arena_floor.tres")
	var concrete: Texture2D = load(LIB + "ambientcg-concrete048/color.jpg") as Texture2D
	var concrete_n: Texture2D = load(LIB + "ambientcg-concrete048/normal.jpg") as Texture2D
	var concrete_r: Texture2D = load(LIB + "ambientcg-concrete048/roughness.jpg") as Texture2D
	var gold: Material = b.call(&"save_res", SM.stylize(_emissive("arena_gold", Color(1.0, 0.8, 0.28), Color(1.0, 0.72, 0.2, 1.0), 1.5), DIR + "/materials/arena_gold.tres"), DIR + "/materials/arena_gold.tres") as Material
	var red: Material = b.call(&"save_res", SM.stylize(_emissive("arena_red", Color(0.9, 0.22, 0.2), Color(1.0, 0.14, 0.1, 1.0), 1.4), DIR + "/materials/arena_red.tres"), DIR + "/materials/arena_red.tres") as Material
	var warn_mat: Material = b.call(&"save_res", SM.stylize(_emissive("arena_warn", Color(1.0, 0.2, 0.15), Color(1.0, 0.1, 0.06, 1.0), 2.0), DIR + "/materials/arena_warn.tres"), DIR + "/materials/arena_warn.tres") as Material
	var side_mat: Material = b.call(&"save_res", SM.stylize(_textured("arena_tile_side", concrete, concrete_n, concrete_r, Color(0.42, 0.3, 0.54), 0.35), DIR + "/materials/arena_tile_side.tres"), DIR + "/materials/arena_tile_side.tres") as Material
	var pillar_mat: Material = b.call(&"save_res", SM.stylize(_textured("arena_pillar", concrete, concrete_n, concrete_r, Color(0.34, 0.24, 0.44), 0.3), DIR + "/materials/arena_pillar.tres"), DIR + "/materials/arena_pillar.tres") as Material
	var terrain: Node = b.call(&"child", arena, Node3D.new(), "Terrain")
	terrain.add_to_group(&"squad_nav_source", true)
	var tiles: Node = b.call(&"child", terrain, Node3D.new(), "Tiles")
	var n: int = 0
	for ring_index in RINGS.size():
		var ring: Array = RINGS[ring_index]
		var count: int = ring[2]
		var offset: float = 0.0 if ring_index != 1 else PI / float(count)
		for k in count:
			n += 1
			var a0: float = offset + TAU * float(k) / float(count)
			var a1: float = offset + TAU * float(k + 1) / float(count)
			var gap: float = 0.15 / maxf(float(ring[1]), 1.0)
			var top: ArrayMesh = IB.sector_mesh(float(ring[0]) + 0.08, float(ring[1]) - 0.08,
					a0 + gap, a1 - gap, 0.0, THICK, floor_mat, side_mat)
			top = b.call(&"save_res", top, DIR + "/meshes/tile_%02d.res" % n) as ArrayMesh
			var outer: float = float(ring[1]) - 0.08
			var trim: ArrayMesh = IB.sector_mesh(outer - 0.7, outer - 0.15, a0 + gap, a1 - gap,
					0.04, 0.06, gold, gold)
			trim = b.call(&"save_res", trim, DIR + "/meshes/tile_%02d_trim.res" % n) as ArrayMesh
			var warn: ArrayMesh = IB.sector_mesh(outer - 1.35, outer - 0.85, a0 + gap, a1 - gap,
					0.06, 0.06, warn_mat, warn_mat)
			warn = b.call(&"save_res", warn, DIR + "/meshes/tile_%02d_warn.res" % n) as ArrayMesh
			var body := AnimatableBody3D.new()
			body.sync_to_physics = false
			body.set_script(load(DIR + "/arena_tile.gd"))
			body.set(&"tile_radius", float(TILE_RADIUS[ring_index]))
			body.add_to_group(&"arena_tile", true)
			body.set_meta(&"ring", ring_index)
			body.set_meta(&"index", n)
			b.call(&"child", tiles, body, "Tile_%02d" % n)
			b.call(&"mesh_node", body, "Mesh", top, "scene_ground")
			var trim_inst: MeshInstance3D = b.call(&"mesh_node", body, "Trim", trim, "") as MeshInstance3D
			trim_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var warn_inst: MeshInstance3D = b.call(&"mesh_node", body, "Warn", warn, "") as MeshInstance3D
			warn_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(top.get_faces())
			shape = b.call(&"save_res", shape, DIR + "/meshes/tile_%02d_shape.res" % n) as ConcavePolygonShape3D
			var col := CollisionShape3D.new()
			col.shape = shape
			b.call(&"child", body, col, "Shape")
	var rim: Node = b.call(&"child", arena, Node3D.new(), "Rim")
	var torus := TorusMesh.new()
	torus.inner_radius = 30.4
	torus.outer_radius = 31.0
	torus.rings = 96
	torus.ring_segments = 6
	var ring_inst: MeshInstance3D = b.call(&"mesh_node", rim, "GoldRing", torus, "")
	ring_inst.material_override = gold
	ring_inst.position.y = -0.4
	ring_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var inner := TorusMesh.new()
	inner.inner_radius = 7.4
	inner.outer_radius = 7.9
	inner.rings = 72
	inner.ring_segments = 6
	var inner_inst: MeshInstance3D = b.call(&"mesh_node", rim, "RedRing", inner, "")
	inner_inst.material_override = red
	inner_inst.position.y = 0.05
	inner_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pedestal := CylinderMesh.new()
	pedestal.top_radius = 31.0
	pedestal.bottom_radius = 22.0
	pedestal.height = 12.0
	pedestal.radial_segments = 48
	var ped_inst: MeshInstance3D = b.call(&"mesh_node", rim, "Pedestal", pedestal, "scene_surface")
	ped_inst.material_override = pillar_mat
	ped_inst.position.y = -8.1
	for k in 2:
		var r: float = 34.0 + float(k) * 3.0
		var halo := TorusMesh.new()
		halo.inner_radius = r
		halo.outer_radius = r + 0.5
		halo.rings = 96
		halo.ring_segments = 6
		var halo_inst: MeshInstance3D = b.call(&"mesh_node", rim, "OuterRing_%d" % (k + 1), halo, "")
		halo_inst.material_override = gold
		halo_inst.position.y = 0.4 + float(k) * 0.5
		halo_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in 8:
		var ang: float = TAU * float(i) / 8.0 + PI / 8.0
		var col_mesh := CylinderMesh.new()
		col_mesh.top_radius = 1.1
		col_mesh.bottom_radius = 1.5
		col_mesh.height = 20.0
		col_mesh.radial_segments = 12
		var col_inst: MeshInstance3D = b.call(&"mesh_node", rim, "Pillar_%02d" % (i + 1), col_mesh, "scene_surface")
		col_inst.material_override = pillar_mat
		col_inst.position = Vector3(cos(ang) * 33.0, 3.0, sin(ang) * 33.0)
		var cap := SphereMesh.new()
		cap.radius = 1.4
		cap.height = 2.2
		var cap_inst: MeshInstance3D = b.call(&"mesh_node", rim, "PillarCap_%02d" % (i + 1), cap, "")
		cap_inst.material_override = gold
		cap_inst.position = Vector3(cos(ang) * 33.0, 13.6, sin(ang) * 33.0)
	var falls: Node = b.call(&"child", arena, Node3D.new(), "DataFalls")
	var fall_mat: Material = load(DIR + "/materials/arena_data_fall.tres")
	for i in 12:
		var ang: float = TAU * float(i) / 12.0
		var quad := QuadMesh.new()
		quad.size = Vector2(16.0, 120.0)
		var inst: MeshInstance3D = b.call(&"mesh_node", falls, "Fall_%02d" % (i + 1), quad, "")
		inst.material_override = fall_mat
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.position = Vector3(cos(ang) * 46.0, 10.0, sin(ang) * 46.0)
		inst.rotation.y = -ang + PI * 0.5
	var bg: Node = b.call(&"child", arena, Node3D.new(), "Background")
	var neb: Material = b.call(&"save_res", SM.stylize(_emissive("arena_nebula", Color(0.3, 0.14, 0.42), Color(0.5, 0.16, 0.62, 1.0), 0.7), DIR + "/materials/arena_nebula.tres"), DIR + "/materials/arena_nebula.tres") as Material
	for k in 3:
		var r2: float = 70.0 + float(k) * 26.0
		var ring2 := TorusMesh.new()
		ring2.inner_radius = r2
		ring2.outer_radius = r2 + 1.6
		ring2.rings = 120
		ring2.ring_segments = 6
		var ring2_inst: MeshInstance3D = b.call(&"mesh_node", bg, "Halo_%d" % (k + 1), ring2, "")
		ring2_inst.material_override = gold if k % 2 == 0 else red
		ring2_inst.position.y = 2.0 + float(k) * 6.0
		ring2_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plate := CylinderMesh.new()
	plate.top_radius = 150.0
	plate.bottom_radius = 150.0
	plate.height = 2.0
	plate.radial_segments = 48
	var plate_inst: MeshInstance3D = b.call(&"mesh_node", bg, "NebulaDisc", plate, "")
	plate_inst.material_override = neb
	plate_inst.position.y = -40.0
	plate_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var nav: NavigationRegion3D = b.call(&"child", arena, NavigationRegion3D.new(), "NavigationRegion3D")
	nav.navigation_layers = 1
	var nav_boss: NavigationRegion3D = b.call(&"child", arena, NavigationRegion3D.new(), "NavigationRegionBoss")
	nav_boss.navigation_layers = 2
	b.call(&"child", arena, Node3D.new(), "Props")
	var markers: Node = b.call(&"child", arena, Node3D.new(), "Markers")
	for i in 3:
		var ang: float = PI * 0.5 + (float(i) - 1.0) * 0.35
		var m := Marker3D.new()
		m.position = Vector3(cos(ang) * 24.0, 0.0, sin(ang) * 24.0)
		m.rotation.y = atan2(m.position.x, m.position.z)
		b.call(&"child", markers, m, "SquadStart_%d" % (i + 1))
	var boss := Marker3D.new()
	boss.position = Vector3(0, 0, -6)
	b.call(&"child", markers, boss, "BossSpawn")
	var kill := Marker3D.new()
	kill.position = Vector3(0, -25, 0)
	kill.set_meta(&"kill_y", -25.0)
	b.call(&"child", markers, kill, "KillZ")
	return arena
