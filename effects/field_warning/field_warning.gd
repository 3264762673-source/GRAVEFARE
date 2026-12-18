extends Node3D
## Each chapter supplies its encounter root. Only actors that sent a cue can
## claim a pair. Keep their original clocks even when the camera turns away.

const FieldStage = preload("res://effects/field_prewarm/stage.gd")
const WarningPair = preload("res://effects/field_warning/warning_pair.gd")
const FLARE_SCENE: String = "res://effects/v2_defence/TelegraphFlare.tscn"
const THUMB_ACTIONS: Array[StringName] = [&"fire", &"melee", &"dodge", &"swap", &"reload", &"aim", &"interact"]

@export_node_path("Node3D") var enemy_root: NodePath = ^"../Enemies"
@export_range(0.2, 1.0) var spark_scale: float = 0.48

@onready var _enemies: Node3D = get_node(enemy_root) as Node3D
@onready var _mission: Node = $"../Mission"
@onready var _pairs: Array[WarningPair] = [$First, $Second, $Third]
var _live: Array[WarningPair.Cue] = []
var _chosen: Array[WarningPair.Cue] = [null, null, null]
var _cost: Array[float] = [INF, INF, INF]
var _seals: Array[MeshInstance3D] = []
var _discs: Array[Vector3] = []
var _title_band: Rect2
var _extra_row: float
var _touch: Control
var _stage: Node3D
var _spark_variant: StandardMaterial3D


func _ready() -> void:
	set_process(false)
	CombatEvents.enemy_cue.connect(_on_cue)
	CombatEvents.enemy_attack.connect(_on_attack)
	CombatEvents.enemy_state_changed.connect(_on_state)
	var director: EffectsDirector = EffectsDirector.find(self)
	if director != null and director.world_root != null:
		director.world_root.child_entered_tree.connect(_on_effect)
	_stage = FieldStage.find(get_parent())
	if _stage != null:
		_stage.child_entered_tree.connect(_on_effect)


func _owns(enemy: Node3D) -> bool:
	return (
		is_inside_tree() and enemy is Enemy and is_instance_valid(_enemies)
		and enemy.get_parent() == _enemies
	)


func _on_effect(node: Node) -> void:
	if node.scene_file_path == FLARE_SCENE:
		# The shared burst binds its follow target and creates private materials
		# in play(), immediately after entering the tree.
		_trim.call_deferred(weakref(node))


func _trim(ref: WeakRef) -> void:
	var flare: Node3D = ref.get_ref() as Node3D
	if not is_instance_valid(flare) or not flare.is_inside_tree():
		return
	var sample: bool = flare.get_parent() == _stage
	if not sample and (not is_instance_valid(flare._follow) or not _owns(flare._follow)):
		return
	# The shared telegraph reopens at launch to keep the body ring lit.
	# A second flash would suggest the player still has a full windup.
	if not sample and flare._follow.state == &"charge":
		flare.hide()
		return
	# Without keep_scale the three narrow sections all become metre-wide discs.
	# Preserve the silhouette and avoid lighting through the pillar behind it.
	for child: Node in flare.get_children():
		var core: MeshInstance3D = child as MeshInstance3D
		if core == null:
			continue
		var tint: StandardMaterial3D = core.get_surface_override_material(0) as StandardMaterial3D
		if tint != null:
			tint.billboard_keep_scale = true
			tint.no_depth_test = false
			# The private materials die with the flare. Keep the chapter's exact
			# depth-tested variant alive between widely spaced warning pulses.
			if _spark_variant == null:
				_spark_variant = tint
	flare.scale = Vector3.ONE * spark_scale
	flare.core_time = 0.22


func _on_attack(enemy: Node3D, _attack: StringName) -> void:
	for i in range(_live.size() - 1, -1, -1):
		if _live[i].actor == enemy:
			_live.remove_at(i)
	for pair: WarningPair in _pairs:
		if pair.actor == enemy:
			pair.clear()


func _on_state(enemy: Node3D, state: StringName) -> void:
	# Acid has a mouth light but no melee telegraph or player defence state.
	if state == &"windup" and _owns(enemy) and enemy.get_meta(&"kind", &"") == &"spitter":
		_track(enemy as Enemy, true)


func _on_cue(enemy: Node3D, cue: StringName) -> void:
	if not _owns(enemy):
		return
	if cue == &"finisher_ready":
		var marker: MeshInstance3D = enemy.get_node_or_null(^"TelegraphGlow/Marker") as MeshInstance3D
		if marker != null and not _seals.has(marker):
			_seals.append(marker)
			set_process(true)
		return
	if cue == &"telegraph_end":
		_on_attack(enemy, cue)
		return
	if cue != &"telegraph_parry" and cue != &"telegraph_unblockable":
		return
	var actor: Enemy = enemy as Enemy
	# The brute re-lights its glow during the charge. Anticipation has ended.
	if actor.state != &"charge":
		_track(actor, false)


func _track(actor: Enemy, acid: bool) -> void:
	for cue: WarningPair.Cue in _live:
		if cue.actor == actor:
			return
	_live.append(WarningPair.Cue.new(actor, acid))
	set_process(true)


func _process(_delta: float) -> void:
	var player: FpsPlayer = _mission.player
	visible = not get_tree().paused and is_instance_valid(player) and player.alive and player.camera.is_current()
	var view: Vector2 = get_viewport().get_visible_rect().size
	if not _seals.is_empty():
		_place_seals(player, view)
	_chosen.fill(null)
	_cost.fill(INF)
	for i in range(_live.size() - 1, -1, -1):
		var cue: WarningPair.Cue = _live[i]
		if not cue.active(_enemies):
			_live.remove_at(i)
			continue
		if visible:
			_rank(cue, player.camera, view)
	if not visible or _live.is_empty():
		for pair: WarningPair in _pairs:
			pair.clear()
		set_process(not _live.is_empty() or not _seals.is_empty())
		return
	var projection: Projection = player.camera.get_camera_projection()
	var controls: Rect2 = _control_area(player, view.y)
	for i in _pairs.size():
		if _chosen[i] == null:
			_pairs[i].clear()
		else:
			_pairs[i].sample(_chosen[i], player.camera, 2.0 / absf(projection.y.y), controls)


# A seal belongs to the world, even when the right thumb covers it. Keep
# the inherited marker transform and move only its ink, at the same depth.
func _place_seals(player: FpsPlayer, view: Vector2) -> void:
	_discs.clear()
	_title_band = Rect2()
	_extra_row = 0.0
	if visible:
		if _has_pad(player):
			for action: StringName in _touch.SLOTS:
				_reserve(_touch.button(action))
			_reserve(_touch.pause_button())
		if _touch != null:
			for path: NodePath in [^"../V2Hud/ObjectiveZone", ^"../V2Hud/KeeperBar"]:
				var title: Control = _touch.get_node_or_null(path) as Control
				if title != null and title.is_visible_in_tree():
					var area: Rect2 = title.get_global_rect().grow(5.0)
					if path == ^"../V2Hud/KeeperBar":
						_extra_row = title.size.y
					_title_band = _title_band.merge(area) if _title_band.has_area() else area
	for i in range(_seals.size() - 1, -1, -1):
		var marker: MeshInstance3D = _seals[i]
		if not is_instance_valid(marker) or not marker.visible:
			_seals.remove_at(i)
			if is_instance_valid(marker):
				marker.set_instance_shader_parameter(&"seal_shift", Vector2.ZERO)
			continue
		var shift: Vector2 = Vector2.ZERO
		if (_title_band.has_area() or not _discs.is_empty()) and marker.is_visible_in_tree():
			shift = _seal_shift(player.camera, marker.global_position, view)
		if marker.get_instance_shader_parameter(&"seal_shift") != shift:
			marker.set_instance_shader_parameter(&"seal_shift", shift)


func _reserve(button: Button) -> void:
	if button != null and button.visible:
		var at: Vector2 = button.get_global_rect().get_center()
		_discs.append(Vector3(at.x, at.y, button.circle_radius() + 2.0))


func _blocker(at: Vector2, extent: Vector2) -> Vector3:
	for disc: Vector3 in _discs:
		var gap: Vector2 = (at - Vector2(disc.x, disc.y)).abs() - extent
		if gap.max(Vector2.ZERO).length_squared() < disc.z * disc.z:
			return disc
	return Vector3.ZERO


# Keep an occluded crown behind its wall, even by a narrow door frame.
func _occluded(camera: Camera3D, origin: Vector3, crown: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(origin, crown, 1)
	return not camera.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _seal_shift(camera: Camera3D, crown: Vector3, view: Vector2) -> Vector2:
	var eye: Transform3D = camera.get_camera_transform()
	var depth: float = (eye.origin - crown).dot(eye.basis.z)
	if depth <= camera.near:
		return Vector2.ZERO
	var raw: Vector2 = camera.unproject_position(crown)
	if not Rect2(Vector2.ZERO, view).has_point(raw):
		return Vector2.ZERO
	# Match the perspective clamp and objective clearance in wing_seal.
	var reach: float = depth / absf(camera.get_camera_projection().y.y)
	var center: Vector2 = raw
	var top: float = smoothstep(0.58, 0.78, 1.0 - 2.0 * raw.y / view.y)
	center.y += minf(0.13 / reach, 0.095) * view.y * 0.5 * top
	var extent := Vector2(1.32, 0.85) * clampf(0.125 / reach, 0.054, 0.078) * view.y * 0.5
	var limit: float = 0.10 * view.y
	# The objective can wrap, gain a progress row or move below a notch.
	# Ease down on approach to its side so the seal cannot pop on a pan.
	if _title_band.has_area() and center.y - extent.y < _title_band.end.y:
		var gap: float = maxf(_title_band.position.x - center.x, center.x - _title_band.end.x)
		var weight: float = 1.0 - smoothstep(extent.x, extent.x * 1.8, gap)
		# Allow one extra row for the keeper. The pad search below still
		# uses the ordinary travel limit so a seal cannot jump targets.
		var floor_y: float = minf(_title_band.end.y + extent.y, raw.y + limit + _extra_row)
		var drop := Vector2(0.0, (floor_y - center.y) * weight)
		if drop.y > 0.0 and _blocker(center + drop, extent).z <= 0.0:
			return Vector2.ZERO if _occluded(camera, eye.origin, crown) else drop / view.y
	var disc: Vector3 = _blocker(center, extent)
	if disc.z <= 0.0:
		return Vector2.ZERO
	var pivot := Vector2(disc.x, disc.y)
	var radius: float = disc.z + 0.25
	var offset: Vector2 = center - pivot
	var closest: Vector2 = offset.clamp(-extent, extent)
	var normal: Vector2 = offset - closest
	if normal.is_zero_approx() or radius - normal.length() > limit + center.distance_to(raw):
		return Vector2.ZERO
	if _occluded(camera, eye.origin, crown):
		return Vector2.ZERO
	# Nearest tangent first. For a crowded grip also sample the straight
	# edges and round corners of the disc expanded by the ink bounds.
	var bounds := Rect2(extent, view - 2.0 * extent)
	var best: Vector2 = Vector2.ZERO
	for i in range(-1, 48):
		if i >= 0:
			var spoke: Vector2 = Vector2.from_angle(TAU * i / 48.0) * 2.0
			var edge: Vector2 = spoke.clamp(-Vector2.ONE, Vector2.ONE)
			closest = edge * extent
			normal = spoke - edge
		var at: Vector2 = pivot + closest + normal.normalized() * radius
		var distance: float = raw.distance_to(at)
		if distance > limit or not bounds.has_point(at):
			continue
		if not _title_band.intersects(Rect2(at - extent, 2.0 * extent)) and _blocker(at, extent).z <= 0.0:
			best = (at - center) / view.y
			if i < 0:
				break
			limit = distance
	return best


func _has_pad(player: FpsPlayer) -> bool:
	if not is_instance_valid(_touch):
		_touch = player.get_parent().get_node_or_null(^"HudLayer/TouchControls") as Control
	return _touch != null and _touch.is_visible_in_tree()


func _control_area(player: FpsPlayer, height: float) -> Rect2:
	# Use actual positions after safe-area, weapon and layout changes. Read
	# only the visible action buttons, never fingers, input or HUD settings.
	if not _has_pad(player):
		return Rect2()
	var bounds: Rect2
	for action: StringName in THUMB_ACTIONS:
		var button: Button = _touch.button(action)
		if button != null and button.visible:
			var box: Rect2 = button.get_global_rect()
			bounds = bounds.merge(box) if bounds.has_area() else box
	return Rect2(bounds.position / height, bounds.size / height)


func _rank(cue: WarningPair.Cue, camera: Camera3D, view: Vector2) -> void:
	# A rear attacker can turn into an urgent frontal threat before it lands.
	# Keep it eligible but never spend a visible strip while it is behind us.
	var eye: Vector3 = camera.global_position
	var toward: Vector3 = eye - cue.anchor()
	var depth: float = toward.dot(camera.global_basis.z)
	if depth <= 0.32 or not cue.actor.is_visible_in_tree():
		return
	var pixel: Vector2 = camera.unproject_position(cue.anchor())
	var centre: Vector2 = pixel / view
	if centre.x < -0.02 or centre.x > 1.02 or centre.y < -0.04 or centre.y > 1.04:
		return
	cue.screen = pixel / view.y
	var score: float = toward.length() * 0.19 + absf(centre.x - 0.5) * 2.0
	score += cue.remaining() * 2.0
	if cue.kind == &"unblockable":
		score -= 0.44
	for i in _chosen.size():
		if score >= _cost[i]:
			continue
		for j in range(_chosen.size() - 1, i, -1):
			_chosen[j] = _chosen[j - 1]
			_cost[j] = _cost[j - 1]
		_chosen[i] = cue
		_cost[i] = score
		return
