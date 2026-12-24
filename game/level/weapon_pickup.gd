class_name WeaponPickup
extends Area3D
## Weapon on a pad (map symbols g / s / f). Hands the weapon over through
## WeaponSystem.give_weapon(id) (IMP-02). Until that exists, the pad stays and shows a notice.

@export var weapon_id: StringName = &"ak74n"
## Shown model on the pad (assets/models/WPN-*/).
@export var weapon_scene: PackedScene
@export var spin_speed: float = 1.2
## Scale of the weapon model on the pad (long guns use less).
@export var display_scale: float = 1.6

var _shown: Node3D


func _ready() -> void:
	add_to_group(&"weapon_pickup")
	body_entered.connect(_on_body_entered)
	var anchor := get_node_or_null("Pad/WeaponAnchor") as Node3D
	if weapon_scene != null and anchor != null:
		_shown = weapon_scene.instantiate() as Node3D
		anchor.add_child(_shown)
		_shown.scale = Vector3.ONE * display_scale
		_shown.rotation = Vector3(0, 0, deg_to_rad(90))


func _process(delta: float) -> void:
	var anchor := get_node_or_null("Pad/WeaponAnchor") as Node3D
	if anchor != null:
		anchor.rotation.y += spin_speed * delta


func aim_point() -> Vector3:
	return global_position + Vector3(0, 0.9, 0)


func _on_body_entered(body: Node) -> void:
	if body is FpsPlayer and (body as FpsPlayer).alive:
		try_collect(body as FpsPlayer)


func try_collect(player: FpsPlayer) -> bool:
	var weapons: Node = player.get_node_or_null("Weapons")
	if weapons == null or not weapons.has_method(&"give_weapon"):
		GameState.notify(&"weapon.unavailable", "This weapon is still being tuned", {})
		return false
	var is_new: bool = weapons.call(&"give_weapon", weapon_id)
	CombatEvents.pickup_collected.emit(StringName("weapon_%s" % weapon_id), 1)
	if is_new:
		var data: WeaponData = null
		for entry in weapons.get(&"catalog"):
			if (entry as WeaponData).id == weapon_id:
				data = entry
				break
		var label: Callable = notice_name.bind(weapon_id, data, player.field_mode)
		GameState.notify(&"weapon.new", "New weapon · {name}", {"name": label})
	queue_free()
	return true


static func notice_name(id: StringName, data: WeaponData, field: bool) -> String:
	var hud_script: Script = load("res://game/v2/hud/v2_hud.gd")
	if data != null:
		return hud_script.call(&"field_caption" if field else &"weapon_name", data)
	var names: Dictionary = hud_script.get_script_constant_map().get("FULL_NAMES", {})
	return GameText.text("weapon.%s.name" % id, String(names.get(id, id)), {})
