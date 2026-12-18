extends Node3D
## FX-03 demo: fires the three guns, hits walls, blows up a power cabinet and swings the laser
## axe through the real CombatEvents -> EffectsDirector path. Keys:
##   1 Glock, 2 AK-74N, 3 MP-133, 4 laser axe; left mouse / F = fire or swing (hold for AK)
##   E = explosion in front, O = toggle overclock (blade unfolds), C = chapter, R = clear

const WeaponDataScript = preload("res://game/data/weapon_data.gd")

@export var hands_scene: PackedScene
@export var glock_scene: PackedScene
@export var ak_scene: PackedScene
@export var mp_scene: PackedScene
@export var laser_axe_scene: PackedScene
@export var explosion_radius: float = 4.0

@onready var camera: Camera3D = $Camera
@onready var view_model: Node3D = $Camera/ViewModel

var weapons: Dictionary = {}
var current: StringName = &"glock17"
var _cooldown: float = 0.0
var _overclock: bool = false
var _chapter: int = 1


func _ready() -> void:
	weapons[&"glock17"] = _data(&"glock17", glock_scene, &"idle_pistol", 420.0, false, 1)
	weapons[&"ak74n"] = _data(&"ak74n", ak_scene, &"idle_rifle", 650.0, true, 1)
	weapons[&"mp133"] = _data(&"mp133", mp_scene, &"idle_rifle", 70.0, false, 8)
	weapons[&"laser_axe"] = _data(&"laser_axe", laser_axe_scene, &"idle_axe", 100.0, false, 0)
	view_model.call(&"set_hands", hands_scene)
	select(&"glock17")


func _data(id: StringName, scene: PackedScene, idle: StringName, rpm: float, auto: bool, pellets: int) -> Resource:
	var d: Resource = WeaponDataScript.new()
	d.set(&"id", id)
	d.set(&"model_scene", scene)
	d.set(&"idle_clip", idle)
	d.set(&"rpm", rpm)
	d.set(&"automatic", auto)
	d.set(&"pellets", pellets)
	return d


func select(id: StringName) -> void:
	current = id
	view_model.call(&"show_weapon", weapons[id])


## Fires the current weapon once: weapon_fired + one surface_hit per pellet (as gameplay does).
func fire() -> void:
	var bus: Node = get_node(^"/root/CombatEvents")
	if current == &"laser_axe":
		view_model.call(&"play_swing", &"swing_laseraxe", 0.5)
		bus.emit_signal(&"melee_swung", &"laser_axe")
		var hit := _ray(0.0, 3.0)
		if not hit.is_empty():
			var info: Object = load("res://game/core/hit_info.gd").new()
			info.set(&"position", hit["position"])
			info.set(&"normal", hit["normal"])
			info.set(&"direction", -camera.global_basis.z)
			info.set(&"weapon_id", &"laser_axe")
			info.set(&"is_melee", true)
			info.set(&"tier", 2)
			bus.emit_signal(&"hit_landed", info)
		return
	view_model.call(&"play_fire")
	var muzzle: Transform3D = view_model.call(&"muzzle_transform")
	bus.emit_signal(&"weapon_fired", current, muzzle)
	var data: Resource = weapons[current]
	var pellets: int = int(data.get(&"pellets"))
	for i in pellets:
		var spread := 0.0 if pellets == 1 else 4.5
		var hit := _ray(spread, 80.0)
		if not hit.is_empty():
			bus.emit_signal(&"surface_hit", hit["position"], hit["normal"], current, hit["collider"])


func explode_ahead(distance: float = 6.0) -> void:
	var pos := camera.global_position - camera.global_basis.z * distance
	pos.y = 0.0
	get_node(^"/root/CombatEvents").emit_signal(&"explosion", pos, explosion_radius)


func set_overclock(on: bool) -> void:
	_overclock = on
	var bus: Node = get_node(^"/root/CombatEvents")
	bus.emit_signal(&"overclock_started" if on else &"overclock_ended")


func _ray(spread_deg: float, length: float) -> Dictionary:
	var dir := -camera.global_basis.z
	if spread_deg > 0.0:
		dir = dir.rotated(camera.global_basis.x, deg_to_rad(randf_range(-spread_deg, spread_deg)))
		dir = dir.rotated(camera.global_basis.y, deg_to_rad(randf_range(-spread_deg, spread_deg)))
	var q := PhysicsRayQueryParameters3D.create(camera.global_position, camera.global_position + dir * length, 1)
	return get_world_3d().direct_space_state.intersect_ray(q)


func _process(delta: float) -> void:
	_cooldown -= delta
	var data: Resource = weapons[current]
	if bool(data.get(&"automatic")) and (Input.is_key_pressed(KEY_F) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) and _cooldown <= 0.0:
		_cooldown = 60.0 / float(data.get(&"rpm"))
		fire()


func _unhandled_input(event: InputEvent) -> void:
	var fire_pressed := false
	if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		fire_pressed = true
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_1: select(&"glock17")
			KEY_2: select(&"ak74n")
			KEY_3: select(&"mp133")
			KEY_4: select(&"laser_axe")
			KEY_F: fire_pressed = true
			KEY_E: explode_ahead()
			KEY_O: set_overclock(not _overclock)
			KEY_C:
				_chapter = 2 if _chapter == 1 else 1
				$EffectsDirector.call(&"set_chapter", _chapter)
			KEY_R: $EffectsDirector.call(&"clear")
	if fire_pressed and not bool((weapons[current] as Resource).get(&"automatic")) and _cooldown <= 0.0:
		_cooldown = 60.0 / float((weapons[current] as Resource).get(&"rpm"))
		fire()
