extends RefCounted
## Component fixture: identity and binding live on the game-owned entity.
static func create(component: Player3D = null) -> Player3D:
	var entity := component if component != null else Player3D.new()
	var binding := EntitySync.new()
	binding.model = preload("res://addons/gamewave_sdk/docs/examples/first_3d/player_model.gd")
	entity.add_child(binding)
	return entity
