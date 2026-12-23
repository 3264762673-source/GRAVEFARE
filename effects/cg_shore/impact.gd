extends Node3D
## Short, seekable effects in the shore's frame. No simulation is advanced
## between samples and none of these surfaces follows the eye.
const Sweep = preload("res://effects/cg_shore/sweep_contact.gd")
const Volley = preload("res://effects/cg_shore/crossfire.gd")
@export_range(8, 96) var droplet_count: int = 72
@export_range(2, 15) var chip_count: int = 9
var gain := 1.0
var detail := true
var _settings: Node
var _quality: Node
var _budget := 1.0


func _ready() -> void:
	$Mist.multimesh.instance_count = droplet_count
	$Ash.multimesh.instance_count = 32
	$Slivers.multimesh.instance_count = chip_count
	clear()


func configure(active: bool) -> void:
	if not _settings:
		var film := get_parent().get_parent().get_parent()
		if film and film.get("_game"):
			_settings = film._game.get_node_or_null("GameSettings")
			_quality = film._game.get_node_or_null("GraphicsQuality")
	_budget = 1.0
	if _quality:
		_budget = 0.33 if _quality.tier == &"low" else (0.66 if _quality.tier == &"medium" else 1.0)
	gain = clampf(_settings.flash_strength, 0.0, 1.0) if active and _settings else 1.0
	detail = not _settings or (_settings.impact_detail and _settings.camera_strength > 0.0)


func clear() -> void:
	$Mouth.hide()
	$Glint.hide()
	$Spent.hide()
	$Mist.hide()
	$Ash.hide()
	$Ash.multimesh.visible_instance_count = 0
	$Slivers.hide()
	$Mist.multimesh.visible_instance_count = 0
	$Slivers.multimesh.visible_instance_count = 0


func _flare(
		node: MeshInstance3D,
		at: Vector3,
		width: float,
		power: float,
		turn: float,
		cell: int = 0
) -> void:
	if gain * power <= 0.001:
		return
	node.position = at
	node.scale = Vector3.ONE * width
	var material := node.material_override as ShaderMaterial
	if node == $Mouth:
		material.set_shader_parameter(&"cell", cell)
	material.set_shader_parameter(&"spin", turn)
	material.set_shader_parameter(&"intensity", power * gain)
	node.show()


func fire(
		mouth: Vector3,
		hot: float,
		age: float,
		shot: int,
		contact_age: float,
		plane: Transform3D
) -> void:
	if contact_age < 0.0:
		var seed_angle := 0.0217 * shot
		_flare($Mouth, mouth, 0.16 + 0.32 * hot, hot * 1.28, seed_angle, int(seed_angle) % 4)
		var since := snappedf(age - Volley.FLIGHT, 0.000001)
		if since >= 0.0 and since < 0.048 and shot not in Volley.SURF and shot not in Volley.MISS:
			var heat := 1.0 - smoothstep(0.003, 0.048, since)
			_flare($Spent, Volley.TO[shot], 0.085 + 0.11 * heat, heat, seed_angle)
	elif contact_age < 0.101 and gain > 0.0:
		var spot := plane * Sweep.CONTACT
		var flash := 1.0 - smoothstep(0.008, 0.038, contact_age)
		_flare($Glint, spot, 0.012 + 0.017 * flash, 1.41 * flash, -0.55)
		if detail:
			_spray($Slivers, spot, contact_age, true, plane.basis)


func battery_origin(at: Vector3) -> Vector3:
	# The 6.44 shell lands on exposed shingle. Only the 9.13 shell
	# strikes the incoming wave, sampled on the displaced plane.
	at.y = -0.062112 if at.x > 0.0 else 0.071098
	return at


func battery(at: Vector3, age: float) -> void:
	if not detail or age < 0.0 or age >= 0.78:
		return
	_spray($Ash if at.x > 0.0 else $Mist, battery_origin(at), age, false, Basis.IDENTITY)


func rifle_spray(t: float) -> void:
	if not detail or t < 7.58 or t > 8.96:
		return
	# Two overlapping fans fit in separate halves of the surface pool.
	for shot: int in Volley.SURF:
		var age := snappedf(t - shot * 0.001 - Volley.FLIGHT, 0.000001)
		if age >= 0.0 and age < 0.30:
			_spray($Mist, Volley.TO[shot], age, false, Basis.IDENTITY, true)


func _spray(
		node: MultiMeshInstance3D,
		at: Vector3,
		age: float,
		metal: bool,
		frame: Basis,
		small: bool = false
) -> void:
	var batch := node.multimesh
	var count := batch.visible_instance_count
	var limit := int(_budget * batch.instance_count)
	if small:
		limit /= 2
	for i: int in limit:
		var phi := i * 2.39996323 + at.x
		var factor := 0.5 + 0.5 * cos(i * 3.67)
		var pressure := 2.1 + 3.6 * factor
		var velocity := Vector3(
				cos(phi) * pressure,
				2.4 + 2.8 * absf(sin(phi * 1.52)),
				sin(phi) * pressure
		)
		var width := 0.017 + 0.038 * factor
		var length := width * (2.0 + 3.1 * absf(cos(phi)))
		var tint := Color(0.62, 0.81, 0.91).lerp(Color.WHITE, factor)
		if small:
			velocity *= Vector3(0.24, 0.72, 0.24)
			width *= 0.85
		elif node == $Ash:
			velocity *= Vector3(0.9, 0.65, 0.9)
			tint = Color(0.16, 0.12, 0.11).lerp(Color(0.47, 0.4, 0.31), factor)
			length = width * 1.2
		if metal:
			var eject := Vector3(
					-0.8 + 0.7 * cos(phi),
					-0.22 + 0.87 * sin(phi),
					-0.08 - 0.56 * factor
			)
			velocity = frame * eject
			width = 0.00025 + 0.0003 * factor
			length = width * (5.0 + 7.0 * factor)
			tint = Color(1.0, 0.61 + 0.35 * factor, 0.28 + 0.53 * factor) * gain
		var fade := (
				1.0 - smoothstep(0.012, 0.058 + factor * 0.042, age) if metal
				else 1.0 - smoothstep(0.24, 0.78, age)
		)
		if small:
			fade = 1.0 - smoothstep(0.12, 0.30, age)
		var position_now := at + velocity * age + Vector3.DOWN * 4.905 * age * age
		if fade <= 0.001 or (not metal and position_now.y < at.y):
			continue
		var axis := Basis.looking_at(velocity + Vector3.DOWN * age * 9.81, Vector3.UP)
		axis = axis.scaled_local(Vector3(width, width, length) * fade)
		batch.set_instance_transform(count, Transform3D(axis, position_now))
		batch.set_instance_color(count, tint)
		count += 1
	batch.visible_instance_count = count
	node.visible = count > 0
