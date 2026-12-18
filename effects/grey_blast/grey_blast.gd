extends Node3D
## A chapter-owned alternate pool. The permanent director still owns events,
## round-robin selection, cooldown, floor marks, stop and hold.

const FieldStage = preload("res://effects/field_prewarm/stage.gd")
const SLOT: StringName = &"greyline_blast_pool"

## Only a tagged relay release uses the longer profile. Turning it off
## restores the existing pressure release without touching gameplay.
@export var pulse_enabled: bool = true:
	set(value):
		pulse_enabled = value
		if not value:
			_clear_pair()
			_request_frame = -1
			_scan_frame = -1
			_targets = []
			if is_node_ready():
				for jet: Node3D in slots:
					if jet.has_pulse():
						jet.stop()

## Low gameplay always uses the thin sheet. Disable this on ports without
## usable scene depth to exclude it from the hidden view as well.
@export var soft_intersections: bool = true:
	set(value):
		if soft_intersections == value:
			return
		soft_intersections = value
		if is_node_ready():
			_quality(_current_tier, 1.0)

## Prepare a later upgrade from low in the existing offscreen title pass.
@export var prepare_quality_raise: bool = true

## Fraction of decorative light retained when the wearer's shell breaks.
@export_range(0.0, 1.0, 0.05) var break_halo: float = 0.25

var _current_tier: StringName = &"low"
var _director: EffectsDirector
var _primed: bool
var _thin_ready: bool
var _deep_ready: bool
var _glint_ready: bool
var _trace_ready: bool
var _request_frame: int = -1
var _request_at: Vector3
var _request_weight: float
var _relay: Node
var _scan_frame: int = -1
var _scan_at: Vector3
var _targets: Array[Node3D] = []
var _wearer: Node
var _events: Node
var _settings: Node
var _pair_frame: int = -1
var _pair_draw: int = -1
var _pair_eye: Camera3D
var _pair_jet: Node3D

@onready var slots: Array[Node3D] = [$First, $Second, $Third]
@onready var residue: Material = $ProofSalt.material_override


func _ready() -> void:
	for jet: Node3D in slots:
		jet.take_pulse = _take_pulse
		jet.take_scan = _take_scan
		jet.read_flash = _read_flash
	_relay = get_node_or_null(^"../../../RelayCast")
	if _relay != null:
		_relay.scanned.connect(_scan)
		_wearer = get_node_or_null(^"../../../Player")
		_events = get_node_or_null(^"/root/CombatEvents")
		_settings = get_node_or_null(^"../../../GameSettings")
		if _settings != null:
			_settings.changed.connect(_setting)
		if _wearer != null and _events != null:
			_events.player_damaged.connect(_loss)
			for jet: Node3D in slots:
				jet.pulse_started = _pair
	_director = EffectsDirector.find(self)
	if _director == null:
		return
	_director.register_provider(SLOT, _pool)
	_director.quality_changed.connect(_quality)
	_director.cleared.connect(_clear_pair)
	_quality(_director.quality_level, _director.budget_scale)
	var proof: Node3D = FieldStage.find(get_parent())
	if proof != null:
		proof.child_entered_tree.connect(_draw_sample)


func _clear_pair() -> void:
	_pair_frame = -1
	_pair_draw = -1
	_pair_eye = null
	_pair_jet = null


func _notification(what: int) -> void:
	# A focus change may pause and resume before the process frame advances.
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED,
	]:
		_clear_pair()


func _loss(_amount: float, _from: Vector3, _source: StringName) -> void:
	# These loss fields belong to the synchronous damage receipt only.
	if is_instance_valid(_wearer) and _wearer.shell_broken and _wearer.armor_loss > 0.0:
		_pair()


func _setting(key: StringName) -> void:
	if key == &"flash_strength":
		for jet: Node3D in slots:
			jet.limit_flash(_settings.flash_strength)


func _read_flash() -> float:
	return _settings.flash_strength if is_instance_valid(_settings) else 1.0


## Match one real break and one tagged pulse in either order. All physics
## steps feeding one process frame share the window. A new process frame
## closes it even when no physics step ran or the renderer is headless.
func _pair(jet: Node3D = null) -> void:
	var eye: Camera3D = get_viewport().get_camera_3d()
	if (
			not pulse_enabled
			or get_tree().paused
			or not is_instance_valid(_wearer)
			or not _wearer.field_mode
			or eye == null
			or eye != _wearer.camera
	):
		_clear_pair()
		return
	var frame: int = Engine.get_process_frames()
	var draw: int = Engine.get_frames_drawn()
	if (
			frame == _pair_frame
			and draw == _pair_draw
			and eye == _pair_eye
			and (jet == null) != (_pair_jet == null)
	):
		var source: Node3D = jet if jet != null else _pair_jet
		_clear_pair()
		if is_instance_valid(source) and source.has_pulse():
			source.shade_halo(eye, break_halo)
			return
	_pair_frame = frame
	_pair_draw = draw
	_pair_eye = eye
	_pair_jet = jet


## Call immediately before the normal explosion event. No extra event or
## effect is emitted here. The director chooses the slot synchronously.
func prime_pulse(at: Vector3, flash_weight: float = 1.0) -> void:
	if pulse_enabled:
		_request_frame = Engine.get_process_frames()
		_request_at = at
		_request_weight = clampf(flash_weight, 0.0, 1.0)


func _take_pulse(at: Vector3) -> float:
	var weight: float = -1.0
	if _request_frame == Engine.get_process_frames() and _request_at.is_equal_approx(at):
		_request_frame = -1
		weight = _request_weight
	if weight > 0.0 or (weight < 0.0 and _read_flash() > 0.0):
		# An ordinary bright release can also cross the previous relay's
		# plume. Only the old, nearby relay yields. Keep independent clocks.
		for jet: Node3D in slots:
			if jet.has_pulse() and jet.global_position.distance_squared_to(at) < 4.0:
				jet.retire_light()
	return weight


## The existing relay signal is delivered immediately before its single
## release. Never light an unconfirmed actor or reuse an expired scan.
func _scan(at: Vector3, targets: Array[Node3D]) -> void:
	if pulse_enabled:
		_scan_at = at
		_targets = targets
		_scan_frame = Engine.get_process_frames()
		# The user can disable detailed impacts independently of the relay.
		# In that case the scan still exists, but no slot will consume it.
		_expire_scan.call_deferred(_scan_frame)


func _expire_scan(frame: int) -> void:
	if frame == _scan_frame:
		_targets = []
		_scan_frame = -1


func _take_scan(at: Vector3) -> Array[Node3D]:
	if _scan_frame != Engine.get_process_frames() or not _scan_at.is_equal_approx(at):
		return []
	var current: Array[Node3D] = _targets
	_targets = []
	_scan_frame = -1
	return current


func _pool() -> Node3D:
	return self


func _quality(tier: StringName, _budget: float) -> void:
	_current_tier = tier
	for jet: Node3D in slots:
		jet.quality(tier, soft_intersections)
	_restore_sample()


func _restore_sample() -> void:
	$ProofCinder.material_override = slots[0].cloud
	$ProofCinder.mesh = slots[0].get_node("Sheet").mesh


func _idle_sample() -> Node3D:
	# The shared root rotates a private under-floor draw through the pool
	# at every chapter start. Its slot is still in use during the title.
	for jet: Node3D in slots:
		if not jet.is_active():
			return jet
	return null


func _open_sample(slot: Node3D, material: ShaderMaterial, mesh: Mesh) -> MeshInstance3D:
	# A zero-filled polar profile collapses the flame before the atlas is sampled.
	var profile: PackedVector4Array = PackedVector4Array()
	profile.resize(6)
	profile.fill(Vector4.ONE * 12.0)
	material.set_shader_parameter(&"cuts", profile)
	_thin_ready = _thin_ready or material == slot.thin
	_deep_ready = _deep_ready or material == slot.deep
	$ProofCinder.material_override = material
	$ProofCinder.mesh = mesh
	return $ProofCinder


func _draw_sample(node: Node) -> void:
	# Use separate existing title draws. Each surface stays below the
	# playable map and no action, event, light or audio cue is started.
	var lens: Camera3D = node.get_node_or_null(^"../View/Camera") as Camera3D
	if lens == null or not lens.is_current():
		return
	var surfaces: Array[Node3D]
	var sample: Node3D = _idle_sample()
	match node.scene_file_path.get_file():
		"XenoAcidPuddle.tscn":
			if _primed:
				return
			surfaces.assign([$Proof, $ProofSalt])
			if sample != null:
				surfaces.append(_open_sample(sample, sample.cloud, sample.get_node("Sheet").mesh))
			_primed = true
		"XenoCorpse.tscn":
			if _glint_ready:
				return
			surfaces.assign([$ProofGlint])
			_glint_ready = true
		"XenoSpitterCorpse.tscn":
			if _trace_ready:
				return
			surfaces.assign([$ProofTrace])
			# A late drop to low selects a separate shader without depth reads.
			# Reuse the hidden sample on a later title draw, never in combat.
			if _primed and not _thin_ready and sample != null:
				surfaces.append(_open_sample(sample, sample.thin, sample.low_mesh))
			_trace_ready = true
		"BloaterCoreGlow.tscn":
			# This late title draw has room for the other shader. Changing
			# the proof never changes the live tier, active sheet or lamp.
			if (
					not _primed or _deep_ready or not prepare_quality_raise
					or not soft_intersections or not pulse_enabled or sample == null
			):
				return
			surfaces.assign([_open_sample(sample, sample.deep, sample.medium_mesh)])
		_:
			return
	for surface: Node3D in surfaces:
		surface.global_position = lens.to_global(Vector3(0.0, 0.0, -1.4))
		surface.show()
	await RenderingServer.frame_post_draw
	for surface: Node3D in surfaces:
		if is_instance_valid(surface):
			surface.hide()
	if is_inside_tree() and $ProofCinder in surfaces:
		_restore_sample()


func _exit_tree() -> void:
	_clear_pair()
	if is_instance_valid(_settings) and _settings.changed.is_connected(_setting):
		_settings.changed.disconnect(_setting)
	if is_instance_valid(_events) and _events.player_damaged.is_connected(_loss):
		_events.player_damaged.disconnect(_loss)
	if is_instance_valid(_relay) and _relay.scanned.is_connected(_scan):
		_relay.scanned.disconnect(_scan)
	if is_instance_valid(_director):
		if _director.cleared.is_connected(_clear_pair):
			_director.cleared.disconnect(_clear_pair)
		_director.unregister_provider(SLOT, _pool)
		if _director.quality_changed.is_connected(_quality):
			_director.quality_changed.disconnect(_quality)
