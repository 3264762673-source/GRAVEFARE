extends Node3D
## First-person presentation only. A pose contributes a pair of points to
## the edge. An accepted discharge replaces the one local light envelope.
## StrikeRack owns the receiving end, including all marks and sparks.

const FieldStage = preload("res://effects/field_prewarm/stage.gd")
const BLADE: StringName = &"chainsword"
const HEAVY: StringName = &"heavy_minigun"

@export var enabled: bool = true:
	set(value):
		enabled = value
		if not enabled and is_node_ready():
			clear()
@export var bounce_enabled: bool = true
@export var room_bounce: bool = true
@export_range(1.15, 2.1, 0.01) var room_reach: float = 1.72
@export var prime_on_entry: bool = true
@export var player_path: NodePath = ^"../Player"
@export_range(0.01, 0.08, 0.001) var core_seconds: float = 0.029
@export_range(0.02, 0.08, 0.001) var heavy_core_seconds: float = 0.039
@export_range(0.025, 0.10, 0.001) var return_seconds: float = 0.049
@export_range(0.04, 0.15, 0.001) var heavy_return_seconds: float = 0.071
@export_range(0.0, 1.0, 0.01) var warmth: float = 0.31
@export_range(0.0, 1.5, 0.01) var heavy_warmth: float = 0.62
@export_range(0.04, 0.12, 0.001) var release_seconds: float = 0.081
@export_range(0.0, 0.5, 0.01) var release_warmth: float = 0.28
@export var release_tint: Color = Color(1.0, 0.622, 0.283)
@export var burst_vapour: ShaderMaterial
@export_group("Offstage surface samples")
@export var surface_add: ShaderMaterial
@export var surface_dust: ShaderMaterial
@export var surface_rim: ShaderMaterial

var primed: int = 0
var surface_draws: int = 0
var _rig: Skeleton3D
var _weapon: StringName
var _base: Node3D
var _tip: Node3D
var _contact: bool
var _source: Node3D
var _issue_frame: int = -1
var _advanced_frame: int = -1
var _prior_scale: float = 1.0
var _age: float = 0.0
var _serial: int = 0
var _peak: float = 1.0
var _strength_limit: float = 0.0
var _glint: Node3D
var _finisher: int = 0
var _returning: bool = false
@onready var _player: Node3D = get_node(player_path)
@onready var _settings: Node = get_node("../GameSettings")
@onready var _director: Node = get_node_or_null(^"../EffectsDirector")
@onready var _ink: MeshInstance3D = $Ribbon
@onready var _core: MeshInstance3D = $Flare
@onready var _hot: ShaderMaterial = _core.material_override
@onready var _lamp: OmniLight3D = $Return
@onready var _tint: Color = _lamp.light_color
@onready var _sleeve_mask: int = _lamp.light_cull_mask
@onready var _sleeve_reach: float = _lamp.omni_range
@onready var _primer: MeshInstance3D = $Primer
@onready var _sample: MultiMeshInstance3D = $Sample
@onready var _dust: CPUParticles3D = $DustSample


func _ready() -> void:
	CombatEvents.melee_swung.connect(_swing)
	CombatEvents.hit_landed.connect(_strike)
	CombatEvents.weapon_switched.connect(clear.unbind(1))
	CombatEvents.execution_started.connect(_lock)
	CombatEvents.execution_finished.connect(_unlock)
	CombatEvents.player_died.connect(clear.unbind(1))
	CombatEvents.level_started.connect(_start)
	CombatEvents.level_finished.connect(clear.unbind(1))
	if _director != null:
		_director.cleared.connect(clear)
	_settings.changed.connect(_changed)
	set_process(false)


func _process(delta: float) -> void:
	var held: Resource = _player.weapons.current
	if not _live() or held == null or held.id != _weapon:
		clear()
		return
	if _weapon == &"rail" and not _returning:
		if not is_instance_valid(_glint) or not _glint.visible:
			clear()
		return
	_advance(delta)
	if _returning:
		_illuminate_release()
	elif _weapon == BLADE:
		if not _settings.impact_detail or not is_instance_valid(_tip):
			clear()
		elif not _player.weapons.swinging and _ink.count == 0:
			clear()
	elif is_instance_valid(_source):
		_place()
		_illuminate()
	else:
		clear()


func _live() -> bool:
	return (
			enabled
			and _player.field_mode
			and _player.alive
			and not _player.locked
			and _player.camera.is_current()
			and _player.view_model.is_visible_in_tree()
			and _settings.flash_strength > 0.0
			and not get_tree().paused
	)


## Recheck after the burst gap. The player may have switched or muted.
func wake_strength() -> float:
	var held: Resource = _player.weapons.current
	if not _live() or not _settings.impact_detail or held == null or held.id != &"bolter":
		return 0.0
	return _settings.flash_strength


func _start(_level: StringName, _chapter: int) -> void:
	clear()
	_finisher = 0
	primed = 0
	surface_draws = 0
	if not enabled or not prime_on_entry or not _player.field_mode:
		return
	if DisplayServer.get_name() == "headless" or not get_parent().has_method(&"is_field_level"):
		return
	if not is_instance_valid(get_parent().level):
		return
	var warm: Node = FieldStage.find(get_parent().level)
	if warm != null and not warm.child_entered_tree.is_connected(_prime):
		warm.child_entered_tree.connect(_prime)


func _prime(item: Node) -> void:
	# Reuse existing offstage draws. The gameplay strip, light and event
	# counters stay dormant. No extra viewport or loading frame is needed.
	var lens: Camera3D = item.get_node_or_null(^"../View/Camera")
	if lens == null or not lens.is_current():
		return
	var source: MeshInstance3D
	var brass: ShaderMaterial
	match item.scene_file_path.get_file():
		"XenoSpitterCorpse.tscn":
			# The first turn in the lower tunnel brings distant brass back
			# into view. The close pass does not cover this light variant.
			brass = item.get_parent().get(&"distant_brass")
			if brass == null:
				return
			source = _core
		"XenoBruteCorpse.tscn":
			# The free particle carrier shares the stamp's existing warm frame.
			_prime_surface(lens, burst_vapour)
			source = _core
		"ParryBurst.tscn":
			source = _ink
		"TelegraphFlare.tscn":
			_prime_surface(lens, surface_add)
			return
		"AcidSplash.tscn":
			_prime_surface(lens, surface_dust)
			return
		"BloaterCoreGlow.tscn":
			_prime_surface(lens, surface_rim)
			return
		_:
			return
	_primer.mesh = source.mesh
	_primer.material_override = brass if brass != null else source.material_override
	_primer.global_position = lens.to_global(Vector3(0.0, 0.0, -18.0 if brass != null else -1.3))
	_primer.show()
	await RenderingServer.frame_post_draw
	_primer.hide()
	_primer.material_override = null
	_primer.mesh = null
	primed += 1


func _prime_surface(lens: Camera3D, material: ShaderMaterial) -> void:
	# The foundry's first wall contact otherwise compiles three instanced
	# material variants at once. Draw a single offstage quad using its
	# real instancing format. Never request a live hit or pooled slot.
	if material == null:
		return
	var sample: GeometryInstance3D = _sample if material == surface_rim else _dust
	# GL Compatibility specializes even these transparent passes for the
	# lights in range. The distant foundry wall has no positional light.
	# Place the sample outside the monster key, still in its own viewport.
	sample.global_position = lens.to_global(Vector3(7.0, 4.0, -18.0))
	sample.material_override = material
	sample.show()
	if sample == _sample:
		_sample.multimesh.instance_count = 1
		_sample.multimesh.set_instance_transform(0, Transform3D.IDENTITY)
		_sample.multimesh.set_instance_custom_data(0, Color(0.2, 0.0, 1.0, 0.0))
	else:
		# The particle must survive the long title tick up to post-draw.
		# Its authored lifetime matches live dust. It is hidden after one draw.
		_dust.restart()
		_dust.emitting = true
	await RenderingServer.frame_post_draw
	sample.hide()
	_dust.emitting = false
	sample.material_override = null
	surface_draws += 1


func _attach(weapon: StringName) -> void:
	_weapon = weapon
	_issue_frame = Engine.get_process_frames()
	_prior_scale = Engine.time_scale
	_rig = _player.view_model.hands.get_node_or_null("Model/Skeleton3D")
	if _rig != null and not _rig.skeleton_updated.is_connected(_pose):
		_rig.skeleton_updated.connect(_pose)
	set_process(true)


func _swing(id: StringName) -> void:
	clear()
	if id != BLADE or not _live() or not _settings.impact_detail:
		return
	var model: Node3D = _player.view_model.weapon_model
	if not is_instance_valid(model):
		return
	_base = model.get_node_or_null(^"BladeEdge")
	_tip = model.get_node_or_null(^"Muzzle")
	if _base != null and _tip != null:
		_attach(id)


func _strike(info: HitInfo) -> void:
	if (
			_finisher != 0 and info.attacker == _player and info.is_melee and info.killed
			and is_instance_valid(info.target) and info.target.get_instance_id() == _finisher
	):
		_finisher = 0
		_return_light(info.position)
		return
	if (
			_weapon == BLADE
			and not _contact
			and info.weapon_id == BLADE
			and info.attacker == _player
			and info.is_melee
			and info.damage > 0.0
	):
		_contact = true


func _lock(actor: Node3D) -> void:
	clear()
	_finisher = actor.get_instance_id() if is_instance_valid(actor) else 0


func _unlock(_actor: Node3D) -> void:
	_finisher = 0


## The confirmed strike has no emitter on the hand. Borrow the same lamp
## for a short, fixed reflection on the exposed fragments and the glove.
## Never attach to a corpse, predict the result or follow the returning eye.
func _return_light(at: Vector3) -> void:
	if not _live() or not bounce_enabled or not _settings.impact_detail or not at.is_finite():
		return
	var lens: Camera3D = _player.camera
	var reach: float = lens.global_position.distance_to(at)
	var held: Resource = _player.weapons.current
	if held == null or reach < 0.46 or reach > 3.1 or lens.is_position_behind(at):
		return
	clear()
	_returning = true
	_weapon = held.id
	_issue_frame = Engine.get_process_frames()
	_prior_scale = Engine.time_scale
	_age = 0.0
	_strength_limit = _settings.flash_strength
	_peak = smoothstep(0.36, 1.35, reach)
	_lamp.light_color = release_tint
	_lamp.global_position = at.lerp(lens.global_position, 0.27) + Vector3.UP * 0.145
	# Simple tier lights only the glove. Admit the world on the other
	# tiers only after the same clear-geometry test as a discharge.
	if _director != null and _director.quality_level != &"low":
		_light_room()
	set_process(true)
	_illuminate_release()
	# A staged close-up can resolve inside _process. Its event's rate is
	# transient until all combat subscribers have stepped for this draw.
	if not RenderingServer.frame_pre_draw.is_connected(_settle_release):
		RenderingServer.frame_pre_draw.connect(_settle_release, CONNECT_ONE_SHOT)


func _settle_release() -> void:
	if _returning:
		_prior_scale = Engine.time_scale


func _illuminate_release() -> void:
	_strength_limit = minf(_strength_limit, _settings.flash_strength)
	if (
			_age >= release_seconds or _strength_limit <= 0.0 or not bounce_enabled
			or not _settings.impact_detail
	):
		clear()
		return
	var fall: float = 1.0 - _age / release_seconds
	_lamp.light_energy = release_warmth * _peak * _strength_limit * fall * fall
	_lamp.visible = _lamp.light_energy > 0.0


func _pose() -> void:
	if _weapon != BLADE:
		_place()
		return
	var system: Node = _player.weapons
	if not system.swinging or not is_instance_valid(_tip) or not is_instance_valid(_base):
		return
	var held: Resource = system.current
	if held == null or held.id != BLADE:
		return
	var elapsed: float = held.swing_time - system.swing_left
	var step: float = get_process_delta_time()
	var opening: float = 0.43 * held.hit_time
	var closing: float = lerpf(held.hit_time, held.swing_time, 0.38)
	# A long draw can straddle the entire lift. Keep one real, unlit
	# starting pose and the nearest tick at the end of the cut. Never
	# extrapolate a tip or extend the lifetime through recovery.
	if step > opening:
		var tick: float = 1.0 / float(Engine.physics_ticks_per_second)
		if _issue_frame == Engine.get_process_frames():
			opening -= tick
		closing += tick * 0.5
	if elapsed < opening or elapsed > closing:
		return
	_advance(step)
	var lens: Camera3D = _player.camera
	_ink.global_transform = lens.global_transform
	var local: Transform3D = lens.global_transform.affine_inverse()
	_ink.sample(
			local * _base.global_position,
			local * _tip.global_position,
			_contact,
			_settings.flash_strength
	)


## Called by the existing local emitter in place of a pooled flash.
## No trigger polling, spin-up animation or projectile endpoint is used.
func discharge(id: StringName, source: Node3D) -> void:
	if not _live() or id not in [&"bolter", HEAVY] or not is_instance_valid(source):
		clear()
		return
	var frame: int = Engine.get_process_frames()
	if _weapon != id or _source != source:
		clear()
	elif frame == _issue_frame:
		return
	var consecutive: bool = _issue_frame >= 0 and frame == _issue_frame + 1
	_source = source
	_age = 0.0
	_strength_limit = _settings.flash_strength
	_serial += 1
	# At a low draw rate two real events can land on adjacent frames.
	# Keep a trough without postponing or repeating either event.
	_peak = 0.59 if consecutive and _serial % 2 == 0 else 1.0
	_hot.set_shader_parameter(&"phase", fmod(_serial * 2.399963, TAU))
	_hot.set_shader_parameter(&"heavy", 1.0 if id == HEAVY else 0.0)
	_hot.set_shader_parameter(&"peak", _peak)
	_hot.set_shader_parameter(&"detail", _settings.impact_detail)
	_attach(id)
	_place()
	_light_room()
	_illuminate()


func _light_room() -> void:
	# Reuse the sleeve light. The first-person model can cross a nearby
	# wall, so only admit the world layer when the light is on our side.
	_sleeve_only()
	if not room_bounce or not bounce_enabled or not _settings.impact_detail:
		return
	if not Engine.is_in_physics_frame():
		return
	var eye: Vector3 = _player.camera.global_position
	var ray := PhysicsRayQueryParameters3D.create(eye, _lamp.global_position, 1)
	ray.hit_from_inside = true
	if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		_lamp.light_cull_mask = _sleeve_mask | 1
		_lamp.omni_range = room_reach


func _sleeve_only() -> void:
	_lamp.light_cull_mask = _sleeve_mask
	_lamp.omni_range = _sleeve_reach


## The precision view has its own tested filament and flight trace. Only
## retain its active local slot so a switch or pause can darken it at once.
func watch_glint(slot: Node3D) -> void:
	if _glint != slot:
		clear()
	_glint = slot
	_weapon = &"rail"
	set_process(true)


func _place() -> void:
	if not is_instance_valid(_source):
		return
	_core.global_transform = _source.global_transform.orthonormalized()
	# Keep the return a little to the sleeve side of the socket. A light
	# inside the housing clips the long polished surfaces to white.
	var lens: Transform3D = _player.camera.global_transform
	var shift: float = 0.31 if _weapon == HEAVY else 0.15
	var origin: Vector3 = _source.global_position.lerp(lens.origin, shift)
	_lamp.global_position = origin + lens.basis * Vector3(-0.09, 0.038, 0.0)


func _illuminate() -> void:
	var heavy: bool = _weapon == HEAVY
	var tail: float = heavy_return_seconds if heavy else return_seconds
	var core: float = heavy_core_seconds if heavy else core_seconds
	_strength_limit = minf(_strength_limit, _settings.flash_strength)
	var strength: float = _strength_limit
	if _age >= maxf(core, tail) or strength <= 0.0:
		clear()
		return
	_core.visible = _age < core
	_hot.set_shader_parameter(&"age", minf(1.0, _age / core))
	_hot.set_shader_parameter(&"strength", strength)
	var gain: float = (heavy_warmth if heavy else warmth) * _peak * strength
	var fall: float = maxf(0.0, 1.0 - _age / tail)
	_lamp.light_energy = gain * fall * fall if bounce_enabled else 0.0
	_lamp.visible = _lamp.light_energy > 0.0


func _advance(delta: float) -> void:
	# The skeleton can finish before or after this node's process callback.
	# Advance once, before stamping this frame's tip at exactly zero age.
	var frame: int = Engine.get_process_frames()
	if _advanced_frame == frame:
		return
	_advanced_frame = frame
	# A physics callback may already have changed Engine.time_scale for
	# the interval ahead. The incoming delta belongs to the previous one.
	var step: float = delta / maxf(0.001, _prior_scale)
	_prior_scale = Engine.time_scale
	if _issue_frame != frame:
		if _weapon == BLADE and not _returning:
			_ink.advance(step, _settings.flash_strength)
		else:
			_age += step


func _changed(key: StringName) -> void:
	if key == &"flash_strength" and _settings.flash_strength <= 0.0:
		clear()
	elif _returning and key in [&"flash_strength", &"impact_detail"]:
		_illuminate_release()
	elif key == &"flash_strength" and is_instance_valid(_source):
		_illuminate()
	elif key == &"impact_detail" and _weapon == BLADE and not _settings.impact_detail:
		clear()
	elif key == &"impact_detail" and not _settings.impact_detail:
		_sleeve_only()
		_hot.set_shader_parameter(&"detail", false)


func clear() -> void:
	if is_instance_valid(_rig) and _rig.skeleton_updated.is_connected(_pose):
		_rig.skeleton_updated.disconnect(_pose)
	if is_instance_valid(_glint) and _glint._field_amount >= 0.0:
		_glint.stop()
	_ink.clear()
	_core.hide()
	_lamp.hide()
	_lamp.light_energy = 0.0
	if _returning:
		_lamp.light_color = _tint
		_returning = false
	_sleeve_only()
	_glint = null
	_rig = null
	_weapon = &""
	_base = null
	_tip = null
	_source = null
	_contact = false
	_issue_frame = -1
	set_process(false)


func _notification(what: int) -> void:
	if (
			is_node_ready()
			and what
			in [
				NOTIFICATION_PAUSED,
				NOTIFICATION_APPLICATION_PAUSED,
				NOTIFICATION_APPLICATION_FOCUS_OUT,
				NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			]
	):
		clear()
