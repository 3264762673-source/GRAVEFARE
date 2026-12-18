class_name Pickup
extends Area3D
## Trigger-volume pickup (design.md: pickups use triggers, never block). Health packs heal and may
## overheal to 150; map ammo boxes are universal (held gun gets a magazine, every other owned gun
## about a third of one), while injected drops use a fixed calibre and round count.
## Stays in place when it would have no effect (full health / full reserve).

enum Kind { HEALTH, AMMO }

@export var kind: Kind = Kind.HEALTH
## Health for HEALTH; rounds for AMMO (0 = one magazine of the held weapon).
@export var amount: int = 25
@export var caliber: StringName = &"9x19"
@export var spin_speed: float = 1.6

var _model: Node3D
var _t: float = 0.0


func _ready() -> void:
	add_to_group(&"pickup")
	body_entered.connect(_on_body_entered)
	_model = get_node_or_null("Model") as Node3D


func _process(delta: float) -> void:
	_t += delta
	if _model != null:
		_model.rotation.y += spin_speed * delta
		_model.position.y = 0.35 + sin(_t * 2.2) * 0.05


func _on_body_entered(body: Node) -> void:
	if body is FpsPlayer:
		try_collect(body as FpsPlayer)


## Apply the pickup to the player; returns true when it was consumed.
func try_collect(player: FpsPlayer) -> bool:
	if not player.alive:
		return false
	var gained := 0
	match kind:
		Kind.HEALTH:
			gained = int(player.heal(float(amount), &"health_pack", true))
			if gained > 0:
				CombatEvents.pickup_collected.emit(&"health", gained)
		Kind.AMMO:
			var weapons := player.weapons
			if amount > 0:
				gained = weapons.add_reserve(caliber, amount)
				if gained > 0:
					CombatEvents.pickup_collected.emit(&"ammo_%s" % caliber, gained)
			else:
				var held: WeaponData = weapons.current if weapons.current != null and weapons.current.kind == WeaponData.Kind.FIREARM else weapons.last_firearm()
				if held == null:
					held = weapons.weapon_in_slot(2)
				var granted: Dictionary = {}
				if held != null:
					var full: int = weapons.add_reserve(held.caliber, held.ammo_box if held.ammo_box > 0 else held.magazine_size)
					gained += full
					granted[held.caliber] = full
				for gun in weapons.owned_firearms():
					if gun == held or granted.has(gun.caliber):
						continue
					var part: int = weapons.add_reserve(gun.caliber, ceili((gun.ammo_box if gun.ammo_box > 0 else gun.magazine_size) / 3.0))
					gained += part
					granted[gun.caliber] = part
				for caliber_key in granted:
					var caliber_id := StringName(caliber_key)
					var added: int = int(granted[caliber_id])
					if added > 0:
						CombatEvents.pickup_collected.emit(StringName("ammo_%s" % caliber_id), added)
	if gained <= 0:
		return false
	queue_free()
	return true
