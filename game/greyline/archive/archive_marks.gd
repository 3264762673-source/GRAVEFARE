extends Node3D
## One channel for each passenger. The floor, selector and hero insert sample the
## mission or dialogue timeline, never a free-running shader or secondary tween.

const CHANNELS = 47
const BONES = "Stage/Marine/Model/Armature/Skeleton3D/"

var _last_count: int = -1
var _last_pause: bool
var _idle_turn: float = 0.0
var _last_clock: float = 0.0
var _latched: float = -1.0

@onready var _mission: Node = $"../Mission"
@onready var _orders: Node3D = $"../Orders"
@onready var _selector: Node3D = $Selector
@onready var _contacts: MultiMesh = $Selector/Contacts.multimesh
@onready var _ring: ShaderMaterial = $HoldRing.mesh.material
@onready var _reader: Node3D = $"../Landmark/Statue/ArchiveReader/Drum"
@onready var _prop: Node3D = $Playback
@onready var _wick: ShaderMaterial = $"../ArchiveVault/Flames".multimesh.mesh.material
@onready var _stage: Node3D = _orders.get_node("Stage")
@onready var _chest: Node3D = _orders.get_node(BONES + "Plate")
@onready var _grip: Node3D = _orders.get_node(BONES + "BolterAttach/Grip")
@onready var _settings: Node = get_node_or_null("../../../GameSettings")


func _ready() -> void:
	_set_progress(0, false)
	_orders.finished.connect(_prop.hide)


func _process(_delta: float) -> void:
	if not is_instance_valid(_mission.player):
		return
	var running: bool = _mission.core_taken
	var copied: float = 1.0 if running else maxf(0.0, _mission.extract_progress)
	var held: bool = _mission.extract_paused and _mission.extract_progress >= 0.0
	var count: int = floori(copied * CHANNELS)
	if count != _last_count or held != _last_pause:
		_set_progress(count, held)
	var clock: float = _mission._clock
	var detailed: bool = _settings == null or _settings.impact_detail
	if detailed and not held and not running:
		_idle_turn += (clock - _last_clock) * 0.044
	_last_clock = clock
	if _mission.brake.used:
		if _latched < 0.0:
			_latched = clock
			$Interlock.show()
		var offset: float = 0.67 + 1.59 * (1.0 - smoothstep(0.0, 0.67, clock - _latched))
		$Interlock/Left.position.z = -offset
		$Interlock/Right.position.z = offset
	elif _latched >= 0.0:
		_latched = -1.0
		$Interlock.hide()
	var motion: float = _settings.camera_strength if _settings != null else 1.0
	var strength: float = _settings.flash_strength if _settings != null else 1.0
	_wick.set_shader_parameter(&"drive", clock + (_orders.elapsed if _orders.active else 0.0))
	_wick.set_shader_parameter(&"movement", minf(strength, motion) if detailed else 0.0)
	_selector.rotation.y = (_idle_turn + copied * 0.81) * motion
	if running and detailed:
		_reader.rotation.y = clock * 0.64 * motion
	$DownMarks.visible = not running
	$LiftMarks.visible = running and _mission.stage in [&"powering", &"lift_down", &"lift_ready"]
	$UpMarks.visible = _mission.stage == &"open"
	_prop.visible = _orders.active and _mission.step in [42, 43]
	if _prop.visible:
		if _mission.step == 43:
			_pack()
		else:
			_playback(_orders.elapsed, motion)


func _set_progress(count: int, held: bool) -> void:
	_last_count = count
	_last_pause = held
	_contacts.visible_instance_count = count
	_ring.set_shader_parameter(&"copied", float(count) / CHANNELS)
	_ring.set_shader_parameter(&"paused", 1.0 if held else 0.0)


func _playback(at: float, motion: float) -> void:
	# Take the cylinder off its physical pin, then follow the acting hand.
	var take: float = smoothstep(0.38, 2.13, at)
	var rise: float = smoothstep(0.23, 0.91, at)
	var socket: Vector3 = _grip.global_position + _stage.global_basis * Vector3(0.016, 0.055, -0.133)
	var pos: Vector3 = $PlaybackRest.global_position.lerp(socket, take)
	pos.y += 0.36 * (rise - take) * motion
	var angle: Vector3 = Vector3(-0.34 * take, 0.91 * motion * take, -0.67 * take)
	var basis_prop: Basis = _stage.global_basis.orthonormalized() * Basis.from_euler(angle)
	_prop.global_transform = Transform3D(basis_prop.scaled(Vector3.ONE * (1.0 - 0.24 * take)), pos)


func _pack() -> void:
	# The platform shot is a reverse. Bind the cylinder to the Spine01
	# attachment so even a moving performance keeps it under the left strap.
	var heading: Basis = _stage.global_basis.orthonormalized()
	var socket: Vector3 = _chest.global_position + heading * Vector3(-0.36, 0.08, 0.43)
	var pack_basis: Basis = heading * Basis.from_euler(Vector3(-0.21, 0.0, -0.18))
	_prop.global_transform = Transform3D(pack_basis.scaled(Vector3.ONE * 0.66), socket)
