extends Node3D
## FXT-02 demo: shot punch per weapon, damage, T4, explosion, overclock start, strength 0/0.5/1.
## Events go through the real CombatEvents bus. Keys: 1 Glock, 2 AK (burst of 6), 3 MP-133,
## D damage 30, T tier-4 hit, X explosion 3 m away, O overclock on/off, 0/5/9 strength 0/0.5/1.

@onready var feedback: Node = $FeedbackDirector
@onready var help: Label = $HudMock/Help


func _ready() -> void:
	help.text = "1 Glock  2 AK x6  3 MP-133  D damage  T T4 hit  X explosion  O overclock  0/5/9 strength"


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_1:
			fire(&"glock17")
		KEY_2:
			ak_burst(6)
		KEY_3:
			fire(&"mp133")
		KEY_D:
			damage(30.0)
		KEY_T:
			tier4()
		KEY_X:
			explosion(3.0)
		KEY_O:
			toggle_overclock()
		KEY_0:
			set_strength(0.0)
		KEY_5:
			set_strength(0.5)
		KEY_9:
			set_strength(1.0)


func bus() -> Node:
	return get_node(^"/root/CombatEvents")


func fire(weapon_id: StringName) -> void:
	# Muzzle roughly where a held gun would be (right, low, ahead of the camera).
	var cam: Camera3D = $Camera3D
	var muzzle: Transform3D = cam.global_transform.translated_local(Vector3(0.3, -0.25, -0.9))
	bus().emit_signal(&"weapon_fired", weapon_id, muzzle)


func ak_burst(count: int) -> void:
	for i: int in count:
		fire(&"ak74n")
		await get_tree().create_timer(0.1).timeout


func damage(amount: float) -> void:
	bus().emit_signal(&"player_damaged", amount, Vector3.LEFT, &"demo")


func tier4() -> void:
	var info: Object = (load("res://game/core/hit_info.gd") as GDScript).new()
	info.set(&"tier", 4)
	info.set(&"position", Vector3(0, 1.5, 0))
	info.set(&"target", $Enemies.get_child(0))
	bus().emit_signal(&"hit_landed", info)


func explosion(distance: float) -> void:
	var cam: Camera3D = $Camera3D
	bus().emit_signal(&"explosion", cam.global_position - cam.global_basis.z * distance, 3.0)


var _oc: bool = false


func toggle_overclock() -> void:
	_oc = not _oc
	bus().emit_signal(&"overclock_started" if _oc else &"overclock_ended")


func set_strength(v: float) -> void:
	feedback.set(&"camera_strength", v)
