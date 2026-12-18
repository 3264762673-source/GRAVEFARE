extends Node3D
## SquadHitFxDemo: interactive preview of the SQ-FX-A hit / death / telegraph feedback.
## Events are emitted on the real CombatEvents / SquadEvents buses exactly as gameplay does, so the
## SquadHitFx module reacts through its normal subscriptions. Keys:
##   1-5  tier 1-5 hit on the next dummy       W  weak-point hit
##   K    kill (small)                         L  overkill (large / colossus debris + shake request)
##   T    cycle the six telegraph kinds        P  boss-phase warning bar
##   Q    cycle quality high/medium/low        R  clear

const QUALITIES: Array[StringName] = [&"high", &"medium", &"low"]
const TELEGRAPHS: Array[StringName] = [&"imp_bite", &"keyboard_laser", &"trending_sweep",
	&"trending_rings", &"algorithm_tiles", &"boss_phase"]

## Dummies hit in turn (left to right).
@export var dummy_paths: Array[NodePath]
@export var camera_path: NodePath = ^"Camera3D"

@onready var _camera: Camera3D = get_node(camera_path) as Camera3D
@onready var _label: Label = $UI/Help as Label

var _next_dummy: int = 0
var _telegraph_index: int = 0
var _quality_index: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 20261124


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_1: hit(1)
		KEY_2: hit(2)
		KEY_3: hit(3)
		KEY_4: hit(4)
		KEY_5: hit(5)
		KEY_W: weak_hit()
		KEY_K: kill(false)
		KEY_L: kill(true)
		KEY_T: telegraph()
		KEY_P: boss_phase()
		KEY_Q: cycle_quality()
		KEY_R: clear_all()


## One resolved non-kill hit of `tier` on the next dummy.
func hit(tier: int, weak: bool = false) -> void:
	var dummy: Node3D = _next_target()
	emit_hit(dummy, tier, weak, false)


func weak_hit() -> void:
	hit(2, true)


## A kill; `overkill` marks a large / colossus-style burst.
func kill(overkill: bool) -> void:
	var dummy: Node3D = _next_target()
	var info: HitInfo = emit_hit(dummy, HitInfo.TIER_KILL, false, false)
	info.killed = true
	info.overkill = overkill
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		bus.emit_signal(&"enemy_killed", dummy, info)


## Next telegraph kind at the next dummy's feet.
func telegraph() -> void:
	var kind: StringName = TELEGRAPHS[_telegraph_index % TELEGRAPHS.size()]
	_telegraph_index += 1
	telegraph_kind(kind)


func telegraph_kind(kind: StringName) -> void:
	var dummy: Node3D = _next_target()
	var dir: Vector3 = (dummy.global_position - _camera.global_position)
	dir.y = 0.0
	if dummy.has_method(&"set"):
		dummy.set(&"telegraph_direction", dir.normalized())
	var bus: Node = get_node_or_null(^"/root/SquadEvents")
	if bus != null:
		var radius: float = 3.0 if kind != &"trending_rings" else 5.0
		bus.emit_signal(&"telegraph", dummy, kind, dummy.global_position, radius, 1.6)


func boss_phase() -> void:
	var bus: Node = get_node_or_null(^"/root/SquadEvents")
	if bus != null:
		bus.emit_signal(&"boss_phase", _next_target(), 2)


func cycle_quality() -> void:
	_quality_index = (_quality_index + 1) % QUALITIES.size()
	var fx: Node = get_node_or_null(^"SquadHitFx")
	if fx != null and fx.has_method(&"set_quality"):
		fx.call(&"set_quality", QUALITIES[_quality_index])


func clear_all() -> void:
	var fx: Node = get_node_or_null(^"SquadHitFx")
	if fx != null and fx.has_method(&"clear"):
		fx.call(&"clear")


## Builds and emits one HitInfo on the real bus; returns it for the caller.
func emit_hit(dummy: Node3D, tier: int, weak: bool, killed: bool) -> HitInfo:
	var info: HitInfo = HitInfo.new()
	info.attacker = null
	info.target = dummy
	info.position = dummy.global_position + Vector3.UP * 1.1
	info.normal = (_camera.global_position - info.position).normalized()
	info.direction = -info.normal
	info.damage = float(_rng.randi_range(9, 42)) * (3.0 if weak else 1.0)
	info.weapon_id = &"root_slash"
	info.tier = tier
	info.is_weakpoint = weak
	info.is_melee = tier >= HitInfo.TIER_HEAVY
	info.killed = killed
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		bus.emit_signal(&"hit_landed", info)
	return info


func _next_target() -> Node3D:
	if dummy_paths.is_empty():
		return self
	var node: Node3D = get_node(dummy_paths[_next_dummy % dummy_paths.size()]) as Node3D
	_next_dummy += 1
	return node if node != null else self
