extends CharacterBody3D
## Keyboard warrior's slow mojibake projectile (design: 8 m/s, 14 damage, layer 8).
## Travels straight, damages the player once and disappears on the first solid hit.

var direction: Vector3 = Vector3.FORWARD
var speed: float = 8.0
var damage: float = 14.0
var shooter: Node3D
var life: float = 6.0


func _ready() -> void:
	add_to_group(&"enemy_projectile")


func setup(dir: Vector3, travel_speed: float, hit_damage: float, from: Node3D) -> void:
	direction = dir.normalized()
	speed = travel_speed
	damage = hit_damage
	shooter = from


func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	var collision := move_and_collide(direction * speed * delta)
	if collision == null:
		return
	var body := collision.get_collider() as Node
	if body != null and body.is_in_group(&"player") and body.has_method(&"take_damage"):
		body.call(&"take_damage", damage, global_position, &"glitch_bolt")
	queue_free()
