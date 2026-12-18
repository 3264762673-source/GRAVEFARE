extends CanvasLayer
## Orders owns this layer. Draw below the gameplay HUD (layer 1), so the
## glass never dims the thumb controls, crosshair, notices or hit feedback.

@onready var _orders: Node = get_parent().get_parent()
@onready var _glass: ColorRect = $Glass
@onready var _dial: ShaderMaterial = _glass.material as ShaderMaterial
var _contact: float = 0.0
var _fresh: bool = false


func _ready() -> void:
	CombatEvents.hit_landed.connect(_confirmed)


func _confirmed(hit: HitInfo) -> void:
	if hit.weapon_id != &"rail" or hit.damage <= 0.0 or hit.attacker != _orders.get(&"_player"):
		return
	if _visibility_amount() > 0.55 and _contact <= 0.0:
		_contact = 1.0
		_fresh = true


func _process(delta: float) -> void:
	var amount: float = _visibility_amount()
	visible = amount > 0.001
	if visible:
		_glass.self_modulate.a = amount
		if _contact > 0.0:
			# A hit can change time_scale after this frame's delta was computed.
			# Always present the leading edge, then decay on bounded display time.
			if not _fresh:
				var step: float = minf(0.05, delta / maxf(Engine.time_scale, 0.001))
				_contact = move_toward(_contact, 0.0, step / 0.18)
			_fresh = false
			_dial.set_shader_parameter(&"contact", _contact)
	elif _contact > 0.0:
		_fresh = false
		_contact = 0.0
		_dial.set_shader_parameter(&"contact", 0.0)


func _visibility_amount() -> float:
	if get_tree().paused or _orders.call(&"blocks_play"):
		return 0.0
	var player: FpsPlayer = _orders.get(&"_player") as FpsPlayer
	if not is_instance_valid(player) or not player.alive or player.locked:
		return 0.0
	if not player.intent.aim or not player.can_use_scope() or not player.camera.current:
		return 0.0
	return player.camera.call(&"aim_amount")
