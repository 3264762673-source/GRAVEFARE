extends Node
## Supply the inherited runtime warm slot with field actors. All expensive
## draws still use the shared MonsterPrewarm camera, once per opening.

@export var scout: PackedScene
@export var raider: PackedScene
@export var spitter: PackedScene
@export var guard: PackedScene

func begin() -> void:
	$"../MonsterPrewarm".begin()
