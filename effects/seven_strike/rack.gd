extends Node3D
## Presentation subscriber. Every valid field hit has a receiver. Only the
## best visible contact of a sweep is allowed to leave light on the floor.

const FieldStage = preload("res://effects/field_prewarm/stage.gd")
const Surface = preload("res://game/induction/impact_surface.gd")

@export var enabled: bool = true:
	set(value):
		enabled = value
		if not enabled and is_node_ready():
			clear()
@export var mask_only: bool = false
@export var prime_on_entry: bool = true
@export_range(6.0, 32.0) var reach: float = 22.0

var placements: int = 0
var accents: int = 0
## Distinct prepared surfaces. The same surface can be drawn at two distances.
var primed: int = 0
var _pool: Array[Node3D] = []
var _recent: Array[int] = []
var _frame: int = -1
var _winner: int = 0
var _attached: Node3D
var _score: float = -1.0
var _origin: Vector3
var _issue_frame: int = -1
var _prior_scale: float = 1.0
var _age: float
var _light: float
var _ceiling: float
@onready var _game: Node = get_parent()
@onready var _player: Node3D = get_node("../Player")
@onready var _floor: MeshInstance3D = $Graze
@onready var _spill: ShaderMaterial = _floor.material_override
@onready var _sample: MeshInstance3D = $Primer


func _ready() -> void:
	_pool.assign($Receivers.get_children())
	CombatEvents.hit_landed.connect(_strike)
	CombatEvents.enemy_state_changed.connect(_reset)
	CombatEvents.level_started.connect(_start)
	CombatEvents.level_finished.connect(_end)
	CombatEvents.player_died.connect(_down)
	get_node(^"../GameSettings").changed.connect(_changed)
	set_process(false)
	set_physics_process(false)


func _process(delta: float) -> void:
	if not _player.field_mode or not _game.settings.impact_detail or not _player.alive:
		clear()
		return
	# Delta describes the interval that just ended. A hitstop may already
	# have changed the rate for the *next* interval in this physics tick.
	var step: float = delta / maxf(0.001, _prior_scale)
	_prior_scale = Engine.time_scale
	_advance(step)


func _changed(key: StringName) -> void:
	if not is_processing() or not _player.field_mode:
		return
	if key == &"impact_detail" and not _game.settings.impact_detail:
		clear()
	elif key == &"flash_strength":
		_advance(0.0)


func _advance(step: float) -> void:
	var frame: int = Engine.get_process_frames()
	var active: bool = false
	var limit: float = _game.settings.flash_strength
	for slot: Node3D in _pool:
		if slot.event == 0:
			continue
		slot.advance(0.0 if slot.issued == frame else step, limit)
		active = active or slot.event != 0
	if _winner != 0:
		_light = minf(_light, limit * _ceiling)
		if _issue_frame != frame:
			_age += step
		if _age >= 0.115 or _game.settings.flash_strength == 0.0:
			_dark()
		elif _floor.visible:
			_draw_floor()
	if not active and _winner == 0:
		set_process(false)


func _physics_process(_delta: float) -> void:
	# Query the actual deck once, outside hit resolution. A slope or void
	# gets no light, and the cast stops on the first solid surface.
	set_physics_process(false)
	if _winner == 0 or _age >= 0.115:
		return
	if _attached != null and _attached.is_queued_for_deletion():
		_dark()
		return
	var ray := PhysicsRayQueryParameters3D.create(_origin, _origin + Vector3.DOWN * 2.4, 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < 0.94:
		_dark()
		return
	var up: Vector3 = hit.normal
	var point: Vector3 = hit.position
	var plane := Transform3D(Basis.looking_at(-up, Vector3.FORWARD), point + up * 0.012)
	if up.is_equal_approx(Vector3.UP) and is_instance_valid(_game.level):
		var hall: Node = _game.level.get_node_or_null(^"GlassHall")
		if hall != null:
			plane.origin.y = hall.deck_light_height(plane * _floor.get_aabb())
	_floor.global_transform = plane
	_floor.show()
	_draw_floor()
	accents += 1


func _draw_floor() -> void:
	var fade: float = 1.0 - smoothstep(0.01, 0.115, _age)
	_spill.set_shader_parameter(&"gain", fade * _light)


func _start(_level: StringName, _chapter: int) -> void:
	clear()
	primed = 0
	if not prime_on_entry or not enabled or not _player.field_mode:
		return
	if DisplayServer.get_name() == "headless" or not is_instance_valid(_game.level):
		return
	var warm: Node = FieldStage.find(_game.level)
	if warm != null and not warm.child_entered_tree.is_connected(_prime):
		warm.child_entered_tree.connect(_prime)


func _prime(item: Node) -> void:
	# Reuse separate draws in the existing below-deck view. No world
	# actor, gameplay event, camera movement or visible cue is created here.
	var lens: Camera3D = item.get_node_or_null(^"../View/Camera")
	if lens == null or not lens.is_current():
		return
	var slot: Node3D = _pool[0]
	var offset: Vector3 = Vector3(0.0, 0.0, -1.1)
	var repeat_chips: bool = false
	match item.scene_file_path.get_file():
		"FieldSpitter.tscn":
			_prime_skin.call_deferred(item)
			return
		"FieldBloater.tscn", "FieldRaider.tscn":
			# The mail yard warms a raider instead of a bloater.
			_sample.material_override = slot.chips
		"XenoAcid.tscn":
			_sample.material_override = _spill
		"XenoBruteCorpse.tscn":
			# The gallery contact is outside the key. Keep the close pass
			# for the first scout and reuse the quad for this light variant.
			var far_point: Variant = item.get_parent().get(&"distant_strike_sample")
			if not far_point is Vector3 or far_point == Vector3.ZERO:
				return
			offset = far_point
			repeat_chips = true
			_sample.material_override = slot.chips
		_:
			return
	var previous: Vector3 = _sample.position
	var prior_mesh: Mesh = _sample.mesh
	if _sample.material_override == slot.chips:
		_sample.mesh = slot.mesh
	_sample.global_position = lens.to_global(offset)
	_sample.show()
	await RenderingServer.frame_post_draw
	_sample.hide()
	_sample.material_override = null
	_sample.mesh = prior_mesh
	_sample.position = previous
	if not repeat_chips:
		primed += 1


func _prime_skin(item: Node) -> void:
	if not is_instance_valid(item) or not item.is_inside_tree():
		return
	var skin: MeshInstance3D = item.get_node_or_null(^"Model/Model/Armature/Skeleton3D/char1")
	if skin == null:
		return
	var previous: Material = skin.material_overlay
	skin.material_overlay = _pool[0].temper
	await RenderingServer.frame_post_draw
	if is_instance_valid(skin):
		skin.material_overlay = previous
	primed += 1


func _end(_stats: Dictionary) -> void:
	clear()


func _down(_id: StringName) -> void:
	clear()


func _notification(what: int) -> void:
	if (
			is_node_ready()
			and what
			in [
				NOTIFICATION_APPLICATION_FOCUS_OUT,
				NOTIFICATION_WM_WINDOW_FOCUS_OUT,
				NOTIFICATION_PAUSED,
				NOTIFICATION_APPLICATION_PAUSED,
			]
	):
		clear()


func _exit_tree() -> void:
	clear()


func clear() -> void:
	for slot: Node3D in _pool:
		slot.clear()
	_recent.clear()
	_dark()
	set_process(false)


func _dark() -> void:
	if is_instance_valid(_attached):
		_attached.visibility_changed.disconnect(_dark)
		_attached.tree_exiting.disconnect(_dark)
	_attached = null
	_winner = 0
	_score = -1.0
	_frame = -1
	_floor.hide()
	_spill.set_shader_parameter(&"gain", 0.0)
	set_physics_process(false)


func _reset(enemy: Node3D, state: StringName) -> void:
	if not is_processing() or state != &"idle":
		return
	var id: int = enemy.get_instance_id()
	for slot: Node3D in _pool:
		if slot.actor_id == id:
			slot.clear()
	if _winner == id:
		_dark()


func _strike(info: HitInfo) -> void:
	if not enabled or info == null or info.attacker != _player or not _player.field_mode:
		return
	if not _game.settings.impact_detail or not _player.alive or get_tree().paused:
		return
	var actor: Node3D = info.target
	if not is_instance_valid(actor) or not actor.is_inside_tree() or info.damage <= 0.0:
		return
	if not actor.has_node(^"Model/Model/Armature/Skeleton3D/FieldMotion"):
		return
	var id: int = info.get_instance_id()
	if _recent.has(id) or not info.position.is_finite() or not info.normal.is_finite():
		return
	var camera: Camera3D = _player.camera
	var offset: Vector3 = info.position - camera.global_position
	if offset.length_squared() > reach * reach or camera.is_position_behind(info.position):
		return
	_recent.append(id)
	if _recent.size() > 32:
		_recent.pop_front()
	var hard: bool = Surface.for_hit(info) == &"metal"
	var value: float = _game.settings.flash_strength
	var host: int = actor.get_instance_id()
	var slot: Node3D = _choose(host)
	# Every contact from the same sweep has age zero. Keep a stable order
	# so overflow cannot select the same just-issued slot twice.
	_pool.erase(slot)
	_pool.append(slot)
	var roll: float = -0.26 if placements % 2 == 0 else 0.47
	slot.seat(info, hard, value, mask_only, roll)
	placements += 1
	set_process(true)
	if (
			info.is_melee
			and value > 0.0
			and not mask_only
			and (info.killed or (actor.is_visible_in_tree() and not actor.is_queued_for_deletion()))
	):
		var aim: float = -camera.global_basis.z.dot(offset.normalized())
		var score: float = aim + (0.17 if hard else 0.0)
		var frame: int = Engine.get_physics_frames()
		if aim > 0.65 and (_frame != frame or score > _score):
			# Never relight the previous anchor while the next cast is pending.
			if _winner != 0:
				_dark()
			# A pooled rig can hide and return between ticks. Only a final
			# contact stays in world space when its actor disappears.
			if not info.killed:
				_attached = actor
				actor.visibility_changed.connect(_dark)
				actor.tree_exiting.connect(_dark)
			_score = score
			_winner = host
			_frame = frame
			_issue_frame = Engine.get_process_frames()
			_age = 0.0
			_origin = info.position
			_ceiling = 0.31 if hard else 0.18
			_light = value * _ceiling
			set_physics_process(true)


func _choose(id: int) -> Node3D:
	var best: Node3D = _pool[0]
	for slot: Node3D in _pool:
		if slot.actor_id == id:
			return slot
		if slot.event == 0 and best.event != 0:
			best = slot
	return best
