extends RefCounted
## Shared SQ-FEEL rules (docs/execution/SQ-FEEL.md, docs/art/d35_reference_board.md §2.3): the hit
## feel tier used by the hit-stop director (SquadFeel), the shoulder camera and the crosshair hit
## marker, plus GameTuning access for the `feel.*` values. Values are read on every use and marked
## applied on the GameTuning receipt, so creator tuning is live. Presentation only.

const TIER_LIGHT := &"light"
const TIER_HEAVY := &"heavy"
const TIER_KILL := &"kill"
const TIER_BOSS := &"boss"

## Fallbacks when the GameTuning autoload is absent (same as tuning/gameplay.json defaults).
const DEFAULTS: Dictionary = {
	&"feel.hitstop_light_ms": 20.0,
	&"feel.hitstop_heavy_ms": 75.0,
	&"feel.hitstop_kill_ms": 120.0,
	&"feel.hitstop_boss_ms": 180.0,
	&"feel.shake_light": 0.05,
	&"feel.shake_heavy": 0.15,
	&"feel.shake_kill": 0.25,
	&"feel.shake_boss": 0.5,
	&"feel.knockback_scale": 1.0,
}
const HITSTOP_KEYS: Dictionary = {
	TIER_LIGHT: &"feel.hitstop_light_ms",
	TIER_HEAVY: &"feel.hitstop_heavy_ms",
	TIER_KILL: &"feel.hitstop_kill_ms",
	TIER_BOSS: &"feel.hitstop_boss_ms",
}
const SHAKE_KEYS: Dictionary = {
	TIER_LIGHT: &"feel.shake_light",
	TIER_HEAVY: &"feel.shake_heavy",
	TIER_KILL: &"feel.shake_kill",
	TIER_BOSS: &"feel.shake_boss",
}

## Last boss phase change (instance id + process frame). The phase change is announced inside the
## hit that caused it (SquadBoss._after_damage), before CombatEvents.hit_landed, so a hit on that
## boss in the same frame is the "boss blow" (首领重创) and takes the boss tier everywhere.
static var _boss_blow_id: int = 0
static var _boss_blow_frame: int = -1


## Record a boss phase change (SquadFeel calls this from SquadEvents.boss_phase).
static func mark_boss_blow(boss: Object) -> void:
	if boss == null or not is_instance_valid(boss):
		return
	_boss_blow_id = boss.get_instance_id()
	_boss_blow_frame = Engine.get_process_frames()


## True when `target` changed boss phase during this frame.
static func is_boss_blow(target: Object) -> bool:
	return target != null and is_instance_valid(target) and _boss_blow_id == target.get_instance_id() \
			and _boss_blow_frame == Engine.get_process_frames()


## Live `feel.*` value from the GameTuning autoload, marked applied right away (every caller uses
## the value immediately). Falls back to DEFAULTS outside the tree or without the autoload.
static func tuned(node: Node, key: StringName) -> float:
	var fallback: float = float(DEFAULTS.get(key, 0.0))
	if node == null or not node.is_inside_tree():
		return fallback
	var tuning: Node = node.get_node_or_null(^"/root/GameTuning")
	if tuning == null or not tuning.has_method(&"number_value"):
		return fallback
	var value: float = float(tuning.call(&"number_value", key))
	tuning.call(&"mark_applied", key, int(tuning.call(&"value_token", key)))
	return value


## &"small" / &"medium" / &"large" / &"boss" of an enemy, or &"" for anything else.
static func size_class_of(node: Object) -> StringName:
	if node == null or not is_instance_valid(node):
		return &""
	var value: Variant = node.get(&"size_class")
	return StringName(str(value)) if value != null else &""


## Feel tier of a resolved hit: boss = the hit that changed a boss phase (首领重创) or a killing
## blow on a boss, kill = any other killing blow (the colossus too; its death still gets the
## global slow motion from SquadFeel), heavy = melee or weak point, light = everything else
## (automatic fire, ordinary bolts). A crit alone does not raise the tier: automatic fire with
## crit upgrades would otherwise hold its target most of the time.
static func tier_of(info: HitInfo) -> StringName:
	if info == null:
		return TIER_LIGHT
	if is_boss_blow(info.target):
		return TIER_BOSS
	if info.killed:
		if size_class_of(info.target) == &"boss":
			return TIER_BOSS
		return TIER_KILL
	if info.is_melee or info.is_weakpoint:
		return TIER_HEAVY
	return TIER_LIGHT


## True when SquadCombat rolled a crit for this hit (HitInfo meta `crit`).
static func is_crit(info: HitInfo) -> bool:
	return info != null and bool(info.get_meta(&"crit", false))


## Hit-stop seconds (real clock) of a tier, from `feel.hitstop_*_ms`.
static func hitstop_seconds(node: Node, tier: StringName) -> float:
	var key: StringName = HITSTOP_KEYS.get(tier, &"feel.hitstop_light_ms")
	return maxf(0.0, tuned(node, key)) / 1000.0


## Camera trauma added by a tier, from `feel.shake_*`.
static func shake_amount(node: Node, tier: StringName) -> float:
	var key: StringName = SHAKE_KEYS.get(tier, &"feel.shake_light")
	return maxf(0.0, tuned(node, key))
