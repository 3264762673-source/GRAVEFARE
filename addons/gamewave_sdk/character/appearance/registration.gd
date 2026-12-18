## Installed presentation assets only. Never constructed from network script paths.
class_name CharacterRegistration
extends Resource
## Kind of installed appearance: provider script, packed scene, or GLB description.
enum Kind { PROVIDER, SCENE, GLB }
## Which of the fields below is used.
@export var kind: Kind = Kind.PROVIDER
@export var provider_script: Script
@export var scene: PackedScene
@export var animation_player: NodePath
@export var animations: Dictionary[String, String] = {}
@export var sockets: Dictionary[String, NodePath] = {}
@export var glb_description: Dictionary = {}

## Returns a copy that shares no dictionaries with this registration.
func detached_copy() -> CharacterRegistration:
	var result := CharacterRegistration.new()
	result.kind = kind
	result.provider_script = provider_script
	result.scene = scene
	result.animation_player = animation_player
	result.animations = animations.duplicate()
	result.sockets = sockets.duplicate()
	result.glb_description = glb_description.duplicate(true)
	return result
