class_name CombatRules
extends RefCounted
## Shared hit resolution. Every damage source builds a HitInfo, then calls resolve(): the target
## applies damage (receive_hit sets killed/overkill), the tier is derived from the outcome
## (research.md §4.2), the attacker is told (heal on close kill, overclock gain) and the events go
## out on CombatEvents. Presentation listens to the events only.
## Damageable props (group `damageable`, e.g. power cabinets) take the hit through receive_hit but
## do not bleed: resolve() announces them with surface_hit only (no hit_landed, no overclock gain,
## no kill count). design.md 共享约定「可受伤物件」.


## Tier from the resolved outcome. `execution` marks execution kills.
static func tier_for(info: HitInfo, execution: bool, overclock_active: bool) -> int:
	if execution:
		return HitInfo.TIER_EXECUTION
	if info.killed:
		if overclock_active:
			return HitInfo.TIER_OVERCLOCK
		if info.overkill:
			return HitInfo.TIER_EXECUTION
		return HitInfo.TIER_KILL
	if info.is_melee or info.is_weakpoint:
		return HitInfo.TIER_HEAVY
	return HitInfo.TIER_LIGHT


## Apply the hit to info.target and broadcast it. Returns info (killed and tier filled in).
static func resolve(info: HitInfo, execution: bool = false, overclock_active: bool = false) -> HitInfo:
	var target: Node3D = info.target
	if target == null or not target.has_method(&"receive_hit"):
		return info
	if not target.is_in_group(&"enemy"):
		target.call(&"receive_hit", info)
		CombatEvents.surface_hit.emit(info.position, info.normal, info.weapon_id, target)
		return info
	target.call(&"receive_hit", info)
	info.tier = tier_for(info, execution, overclock_active)
	CombatEvents.hit_landed.emit(info)
	if info.attacker != null and info.attacker.has_method(&"on_hit_dealt"):
		info.attacker.call(&"on_hit_dealt", info, execution)
	if info.killed:
		GameState.add_kill()
		CombatEvents.enemy_killed.emit(target, info)
	return info


## The enemy or damageable prop that owns a collider (body or hitbox), or null for world geometry.
static func enemy_of(collider: Object) -> Node3D:
	var node := collider as Node
	while node != null:
		if node.is_in_group(&"enemy") or node.is_in_group(&"damageable"):
			return node as Node3D
		node = node.get_parent()
	return null
