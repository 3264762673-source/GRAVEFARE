extends XenoEnemy
## Training-room xeno (D-38, docs/design_v2.md §13.3). Same model, hitboxes and reactions as the V2
## swarm xeno, with the training safety rules:
## - `stationary` drill targets (step 2) never notice, chase or bite; shots still stagger and kill;
## - `held` pen xenos (steps 4-5) stay put behind the pen gate until the controller calls release();
## - bites deal `damage_scale` of the drill data damage and never take the marine below
##   `min_health` (no training death);
## - the V2 tuning table is ignored: training speed and bite come from `data` (xeno_drill.tres).
## D40-TRAIN2 defence drills (docs/execution/D40-TRAIN2.md):
## - `set_charger(true)` (blue): every bite is the parryable charged pounce (XenoEnemy behaviour);
## - `red_pounce` (red): every bite is an unblockable pounce with a red telegraph of `red_windup`;
##   only a dodge avoids it (blocking takes the full, training-capped bite);
## - dismiss() ends a drill: the xeno stops attacking and stands still (it can still be killed).

@export var stationary: bool = false
@export var held: bool = false
@export_range(0.0, 2.0, 0.05) var damage_scale: float = 1.0
@export var min_health: float = 1.0
@export var red_pounce: bool = false
@export var red_windup: float = 0.75
## D40-HUDHIT: minimum hit flash of a `stationary` drill target (the shared hit feedback flashes
## every enemy for 0.06-0.10 s; targets hold it longer so a hit reads at a glance).
@export var target_flash: float = 0.14

## Seconds of the last hit flash (checks).
var last_flash: float = 0.0
## D40-AIMREAD: the drill target's health bar under its label (built by build_v2_training.gd; absent
## on pen and drill xenos). Shown only while the target is wounded and alive.
var _health_bar: GeometryInstance3D


func _apply_tuning() -> void:
	pass


func _ready() -> void:
	super._ready()
	_health_bar = get_node_or_null(^"TargetHealthBar") as GeometryInstance3D
	if _health_bar != null and _health_bar.material_override != null:
		# Own copy: each target's fill is independent even if the scene shares the material.
		_health_bar.material_override = _health_bar.material_override.duplicate() as Material
	_refresh_health_bar()


func receive_hit(info: HitInfo) -> void:
	super.receive_hit(info)
	if stationary:
		flash(target_flash)
	_refresh_health_bar()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_refresh_health_bar()


## Health fraction 0..1 (checks).
func health_fraction() -> float:
	return clampf(health / maxf(data.max_health, 1.0), 0.0, 1.0) if data != null else 1.0


## True while the health bar shows (checks).
func health_bar_visible() -> bool:
	return _health_bar != null and _health_bar.visible


func _refresh_health_bar() -> void:
	if _health_bar == null:
		return
	var fraction := health_fraction()
	var show := is_alive() and fraction < 0.999
	_health_bar.visible = show
	if show:
		var mat := _health_bar.material_override as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter(&"fill", fraction)


func flash(seconds: float) -> void:
	last_flash = seconds
	super.flash(seconds)


## D40-HUDHIT: true while the hit flash overlay is on (checks).
func flashing() -> bool:
	return _flash_left > 0.0


## Let a held pen xeno go: it notices the marine at once and walks out of the open pen.
func release(player: FpsPlayer) -> void:
	held = false
	if player != null and is_alive():
		_notice(player)


## Stop this drill xeno: no more attacks, it idles where it stands.
func dismiss() -> void:
	held = true
	_release_token()
	if is_alive():
		_set_state(&"idle")
	target = null


func _set_state(next: StringName) -> void:
	var was := state
	super._set_state(next)
	if red_pounce and next == &"windup" and was != &"windup":
		windup_time = red_windup
		telegraph(&"unblockable", red_windup)


func _notice(player: FpsPlayer) -> void:
	if stationary or held:
		return
	super._notice(player)


func _look_for_player() -> void:
	if stationary or held:
		return
	super._look_for_player()


func hear_noise(at: Vector3, player: FpsPlayer) -> void:
	if stationary or held:
		return
	super.hear_noise(at, player)


func _try_hit(damage: float, reach: float) -> void:
	if target == null or not target.alive:
		return
	# Safety: armour first, then health down to min_health and no further.
	var room := maxf(0.0, target.health + target.armor - min_health)
	super._try_hit(minf(damage * damage_scale, room), reach)
