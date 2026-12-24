extends Node3D
## Hold the production pose when FrontLine is played by itself. During the
## campaign only Orders and RailDrama may direct the scene or set the camera.

@export var view: PackedScene
# Frame 1610 is centred 3.333 ms after contact at 53.680 s.
@export var contact_time: float = 1610.5 / 30.0


func _ready() -> void:
	var stage: Node3D = get_parent() as Node3D
	if stage.get_parent() == get_tree().root:
		stage.ready.connect(_hold_contact.bind(stage), CONNECT_ONE_SHOT)


func _hold_contact(stage: Node3D) -> void:
	var rig: Node3D = view.instantiate() as Node3D
	var night: WorldEnvironment = rig.get_node("Night") as WorldEnvironment
	var visor: Camera3D = rig.get_node("Visor") as Camera3D
	night.environment = stage.get(&"night") as Environment
	add_child(rig)
	stage.call(&"sample", contact_time, false, visor.transform)
