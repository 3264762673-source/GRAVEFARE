extends "res://tests/seven/derelict.gd"
## Inspect both loading approaches, the suspended hook and the return well.
## Use input=touch tier=medium for the phone simulation. See derelict.gd.

const BAYS := {
	3: {
		"approach": [Vector3(2.77,0,64.21),-.22, .04],
		"dock": [Vector3(5.01,0,62.6),-.24,-.085],
		"walkup": [Vector3(6.7,0,59.37), .11,-.48],
		"side": [Vector3(1.46,0,52.3),-1.02,-.143],
		"boxes": [Vector3(8.21,1.28,53.4), .101,-.18],
		"between": [Vector3(4.7,0,42.46), -1.71, .038],
		"rise": [Vector3(8.47,0,43.27),-.376,.095],
		"height": [Vector3(11,2.48,34.6),.442,-.145],
		"bend": [Vector3(-2.9,0,46.7),-.31,.035],
		"transit": [Vector3(1.87,0,37.1),-.27,.023],
		"arc": [Vector3(5.16,0,34.91),-1.029,.27],
		"sway": [Vector3(-1.99,0,43.29),-.491,.46],
		"gantry": [Vector3(2.6,0,31.9),-1.16,.114],
		"switch": [Vector3(9.8,0,20.1),-.03,.04],
		"return": [Vector3(9.03,0,19.77),-2.87,.178],
		"cargo": [Vector3(4.91,0,9.9),-.01,.08],
		"north": [Vector3(8.18,0,-6.1),.28,.023],
		"terminal": [Vector3(1.7,0,-27.3),.03,.065],
		"exposure": [Vector3(7.33,0,15.61),.776,.197],
		"tanks": [Vector3(2.18,0,6.97),.913,.269],
		"across": [Vector3(-6.62,0,3.21),.268,.471],
		"hanger": [Vector3(-12.62,0,-1.27),.06,.388],
		"east": [Vector3(8.86,0,16.79),-.77,.341],
		"container": [Vector3(12.24,0,6.362),-1.30,.253],
		"long": [Vector3(9.08,0,-10.07),-2.203,.247],
		"corner": [Vector3(9.91,0,-8.3),1.012,.063],
		"head": [Vector3(14.1,0,-8.14),.561,.127],
		"behind": [Vector3(-6.41,0,-18.59),2.79,.176],
		"far": [Vector3(-.71,0,-34.179),-3.093,.13],
		"yard": [Vector3(12.67,0,-22.48),1.873,.208],
	},
	4: {
		"through": [Vector3(-6.4, -5, 0), PI/2.0, .018],
		"door": [Vector3(-10.03, -5, 0), PI/2.0, .034],
		"wall": [Vector3(-11.72, -5, 0), PI/2.0, .038],
		"corner": [Vector3(-11.47, -5, 2.58), 1.078, -.21],
		"north": [Vector3(-12.9, -5, 1.12), .013, .1],
		"south": [Vector3(-13.36, -5, -1.53), PI, .107],
		"elbow": [Vector3(-11.57, -5, -.19), 2.04, -.04],
	},
	5: {
		"descent": [Vector3(3.05,4,22.36),.04,-.45],
		"rise": [Vector3(2.22,0,7.87),-3.09,.11],
		"side": [Vector3(-3,0,12.13),-2.019,.135],
		"wall": [Vector3(-2.3,0,17.13),2.8,.019],
		"undercroft": [Vector3(9.02,0,16.24),1.95,.08],
		"wing": [Vector3(-8.5,0,4.31),.326,.18],
		"back": [Vector3(-6.73,0,-10.1),1.713,.135],
		"cradle": [Vector3(-12.39,4,-18.83),-3.047,-.321],
		"outbound": [Vector3(-12.39,4,-18.83),-1.948,-.148],
	},
}


func _views_to_capture() -> Dictionary:
	return BAYS


func _result_marker() -> String:
	return "LOADING_BAYS_RESULT"


func _check_scenery(ruin: Node3D, chapter: int) -> void:
	super._check_scenery(ruin, chapter)
	if chapter == 4:
		_check_well(ruin.get_node("ReturnWell"))
		return
	var geometry: Node = level.get_node("Generated/Navigation/Geometry")
	if chapter == 3:
		var high: Node = geometry.get_node("Platforms")
		var works: Node3D = ruin.get_node("TransferBay")
		_check_incline(high.get_node("DockRamp"), works.get_node("DockCheek"))
		_check_incline(high.get_node("HighRamp"), works.get_node("ServiceCheek"))
		for id: String in ["Dock", "HighDeck"]:
			var deck: MeshInstance3D = high.get_node(id + "Top")
			var parent: MeshInstance3D = high.get_node(id)
			var wall: MeshInstance3D = works.get_node("MailDock" if id == "Dock" else "Headshunt")
			var centre: Vector3 = parent.global_transform * parent.get_aabb().get_center()
			var base: Vector3 = centre - Vector3.UP * parent.get_aabb().size.y * .5
			u.check(base.distance_to(wall.global_position) < .01, id + " supporting plinth")
			u.check(deck.material_override.resource_path.ends_with("rigging/Floor.tres"), id + " tread")
		var hook: MeshInstance3D = works.get_node("Hoist")
		var car: MeshInstance3D = works.get_node("Tanker")
		var frame: MeshInstance3D = works.get_node("Runway")
		var reach := frame.global_transform * frame.get_aabb()
		for arch: String in ["Inbound", "Points"]:
			var beam: Node3D = level.get_node("NightStation/Canopy/" + arch)
			u.check(beam.global_position.z > reach.position.z and beam.global_position.z < reach.end.z,
					arch + " crane bearing")
		u.check((hook.global_transform * hook.get_aabb()).position.y > 4.4, "overhead clearance")
		u.check((car.global_transform * car.get_aabb()).position.y > 4.8, "raised siding")
	else:
		var quay: Node = geometry.get_node("Overlook")
		var works: Node3D = ruin.get_node("Underpass")
		_check_incline(quay.get_node("YardRamp"), works.get_node("TowerCheek"))
		_check_incline(quay.get_node("WingRamp"), works.get_node("BrakeCheek"))
		var wall: MeshInstance3D = works.get_node("LandingWall")
		var base: MeshInstance3D = quay.get_node("OverlookBlock")
		var face := base.global_transform * base.get_aabb()
		u.check(absf(wall.global_position.z - face.position.z) < .01, "abutment meets wall")


func _check_well(fitting: MeshInstance3D) -> void:
	var walls := level.get_node("Generated/Navigation/Structure/M_v2r_crypt_brick")
	for face: String in ["SideWallW", "SideWallN", "SideWallS"]:
		var panel: MeshInstance3D = walls.get_node(face)
		var finish := panel.get_active_material(0) as ShaderMaterial
		u.check(finish != null and finish.resource_path.ends_with("/rigging/Waterline.tres")
				and is_equal_approx(finish.get_shader_parameter(&"sill"), -5.0), face + " tide mark")
	# The west, north and south walls have a 20 cm service strip. Check
	# every triangle so an overhead cable or crosspiece cannot enter the
	# 2.7 m tall space used by the wave, even between the spawn positions.
	var lane := AABB(Vector3(-14.80, -5.0, -2.80), Vector3(4.80, 2.70, 5.60))
	var points := fitting.mesh.get_faces()
	var fouls := 0
	var pose := fitting.global_transform
	for i in range(0, points.size(), 3):
		var tri := AABB(pose * points[i], Vector3.ZERO)
		tri = tri.expand(pose * points[i+1]).expand(pose * points[i+2])
		if lane.intersects(tri):
			fouls += 1
	u.check(points.size() > 0 and fouls == 0, "clear side room (%d)" % fouls)


func _record(tag: String) -> void:
	await super._record(tag)
	if tag == "4_entry":
		# The fixture holds the mission. Exercise the actual physics mover
		# and verify the door has cleared before inspecting the room.
		var door: Node3D = level.get_node("Machines/SideDoor")
		door.call(&"move_to_open", mission.door_seconds)
		for tick in range(2 * Engine.physics_ticks_per_second):
			await physics_frame
			if door.call(&"is_open"):
				break
		await physics_frame
		var leaf: MeshInstance3D = door.get_node("Leaf")
		var bounds := leaf.global_transform * leaf.get_aabb()
		u.check(door.call(&"is_open") and bounds.end.y < -5.0, "open below threshold")


func _check_incline(plate: MeshInstance3D, trim: MeshInstance3D) -> void:
	var body: CollisionShape3D = plate.get_node("Collision/Shape")
	var size := (body.shape as BoxShape3D).size
	u.check(body.global_transform.is_equal_approx(plate.global_transform), plate.name + " pose")
	u.check(size.is_equal_approx((plate.mesh as BoxMesh).size), plate.name + " support")
	u.check(plate.material_override.resource_path.begins_with("res://assets/client/greyline/rigging/"),
			plate.name + " material")
	# Check every vertex in the receiving slope's frame. Stepped feet live
	# in the shallow end below the plate. No cap may cross into the lane.
	var bound := trim.global_transform
	var local := plate.global_transform.affine_inverse() * bound
	var points := trim.mesh.get_faces()
	var fouls := 0
	for v: Vector3 in points:
		var p: Vector3 = local * v
		if absf(p.x) < size.x*.5-.24 or p.y > size.y*.5+.026:
			fouls += 1
	u.check(points.size() > 0 and fouls == 0, "%s clean edges (%d)" % [plate.name, fouls])
