extends Node
## RailDrama restores and poses both lamps before each call. A seek therefore
## reads the new take's lighting even when it goes backwards across a cut.

@export var enabled: bool = true
## Per take, X scales the warm key, Y scales the blue rim and Z controls
## the indirect reflection on the performer's coat. All tiers use two lamps.
@export var gains: Dictionary[StringName, Vector3] = {}

@onready var _stage: Node3D = $"../Stage"
@onready var _key: OmniLight3D = $"../Stage/Key"
@onready var _rim: OmniLight3D = $"../Stage/Rim"
@onready var _key_home: float = _key.light_energy
@onready var _rim_home: float = _rim.light_energy
@onready var _contact: Node3D = $"../Contact"


func frame(id: StringName, t: float) -> void:
	if not enabled or not gains.has(id) or not is_finite(t):
		_contact.reflected_light = 0.0
		return
	# Only the second half of the flood call uses the miniature cab setup.
	# Follow the actual projection cut rather than duplicating its timestamp.
	if id == &"flood" and _stage.scale.x >= 1.0:
		_contact.reflected_light = 0.0
		return
	var gain: Vector3 = gains[id]
	_contact.reflected_light = gain.z
	_key.light_energy *= gain.x
	_rim.light_energy *= gain.y


func reset() -> void:
	_contact.reflected_light = 0.0
	_key.light_energy = _key_home
	_rim.light_energy = _rim_home
