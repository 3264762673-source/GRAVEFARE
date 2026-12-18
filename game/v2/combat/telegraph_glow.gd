extends Node3D
## Readable defence cues on one enemy (docs/design_v2.md §16.2, §16.5, §17.1): a blue (parry) or
## red (unblockable) glow ring and light during the attack windup, a yellow flicker while
## vulnerable, and an orange diamond over the head while a finisher is available. Presentation
## only: Enemy decides the states and calls these methods. D40-FX may replace the look.

@export var parry_color: Color = Color(0.25, 0.62, 1.0)
@export var unblockable_color: Color = Color(1.0, 0.28, 0.08)
@export var vulnerable_color: Color = Color(1.0, 0.86, 0.2)
@export var light_energy: float = 2.6
@export var vulnerable_energy: float = 1.1
@export var flicker_hz: float = 7.0

var _telegraph: StringName = &""
var _vulnerable: bool = false
var _time: float = 0.0
var _ring_material: StandardMaterial3D

@onready var glow_light: OmniLight3D = $GlowLight
@onready var ring: MeshInstance3D = $Ring
@onready var marker: MeshInstance3D = $Marker


func _ready() -> void:
	# Per-instance ring material: each enemy tints its own ring.
	(
			_ring_material
	) = (
			(
					ring.get_surface_override_material(0) as StandardMaterial3D
			).duplicate() as StandardMaterial3D
	)
	ring.set_surface_override_material(0, _ring_material)
	_apply()


## Heights above the enemy origin for the ring/light and the finisher marker.
func configure(glow_height: float, marker_height: float) -> void:
	glow_light.position.y = glow_height
	ring.position.y = glow_height
	marker.position.y = marker_height


func show_telegraph(kind: StringName) -> void:
	_telegraph = kind
	_apply()


func hide_telegraph() -> void:
	_telegraph = &""
	_apply()


func set_vulnerable(active: bool) -> void:
	_vulnerable = active
	_apply()


func set_marker(active: bool) -> void:
	marker.visible = active
	_apply()


func marker_visible() -> bool:
	return marker.visible


func telegraph_color() -> Color:
	return parry_color if _telegraph == &"parry" else unblockable_color


## Presentation state for checks: {"telegraph": StringName, "vulnerable": bool, "marker": bool,
## "light": bool, "color": Color}.
func glow_state() -> Dictionary:
	return {
		"telegraph": _telegraph,
		"vulnerable": _vulnerable,
		"marker": marker.visible,
		"light": glow_light.visible,
		"color": glow_light.light_color,
	}


func clear_all() -> void:
	_telegraph = &""
	_vulnerable = false
	marker.visible = false
	_apply()


func _apply() -> void:
	if not is_node_ready():
		return
	var lit := _telegraph != &"" or _vulnerable
	glow_light.visible = lit
	ring.visible = _telegraph != &""
	set_process(lit or marker.visible)
	if _telegraph != &"":
		var color := telegraph_color()
		glow_light.light_color = color
		glow_light.light_energy = light_energy
		_ring_material.albedo_color = Color(color, 0.85)
		_ring_material.emission = color
	elif _vulnerable:
		glow_light.light_color = vulnerable_color
		glow_light.light_energy = vulnerable_energy


func _process(delta: float) -> void:
	_time += delta
	if marker.visible:
		# Diamond (box turned 45 degrees about Z) spinning about the vertical axis.
		marker.rotation = Vector3(0.0, _time * 3.0, PI * 0.25)
	if _telegraph != &"":
		var wave := sin(_time * TAU * 4.0)
		glow_light.light_energy = light_energy * (0.75 + 0.25 * wave)
		ring.scale = Vector3.ONE * (1.0 + 0.12 * wave)
	elif _vulnerable:
		(
				glow_light.light_energy
		) = vulnerable_energy * (0.35 + 0.65 * absf(sin(_time * PI * flicker_hz)))
	elif not marker.visible:
		set_process(false)
