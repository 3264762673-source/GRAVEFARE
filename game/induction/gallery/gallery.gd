extends Node3D
## The crank energises the route. The two outer rings complete only when
## the iron span actually locks into place, including checkpoint restores.

@export var approach_material: Material
@export var return_material: Material

@onready var _mission: D54BelfryMission = $"../Mission"


func _ready() -> void:
	_mission.phase_changed.connect(_show_route)
	_show_route(_mission.phase)


func _show_route(phase: StringName) -> void:
	var connected: bool = _mission.bridge_down
	var powered: bool = phase == &"bridge" or connected
	$CrankRing.set_powered(powered)
	$Hall/Dial.set_powered(connected)
	$Corner/Dial.set_powered(connected)
	$Hall/West.visible = not powered
	$Corner/North.visible = not powered
	# Both return boards face the arriving player on the southbound leg.
	# The bridge dials above still require the span to be fully locked.
	$Return.visible = powered and phase in [&"bridge", &"relay"]
	$Conduit.material_override = return_material if powered else approach_material
