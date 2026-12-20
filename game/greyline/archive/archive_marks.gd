extends Node3D
## One channel per passenger. The dial, lift route and interlock move in
## mission time. The actual cylinder follows Seven through FieldReliquary.

const CHANNELS = 47

var _last_count: int = -1
var _last_pause: bool
var _idle_turn: float = 0.0
var _last_clock: float = 0.0
var _latched: float = -1.0

@onready var _mission: Node = $"../Mission"
@onready var _selector: Node3D = $Selector
@onready var _contacts: MultiMesh = $Selector/Contacts.multimesh
@onready var _ring: ShaderMaterial = $HoldRing.mesh.material
@onready var _reader: Node3D = $"../Landmark/Statue/ArchiveReader/Drum"
@onready var _wick: ShaderMaterial = $"../ArchiveVault/Flames".multimesh.mesh.material
@onready var _settings: Node = get_node_or_null("../../../GameSettings")


func _ready() -> void:
	_set_progress(0, false)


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
	_wick.set_shader_parameter(&"drive", clock)
	_wick.set_shader_parameter(&"movement", minf(strength, motion) if detailed else 0.0)
	_selector.rotation.y = (_idle_turn + copied * 0.81) * motion
	if running and detailed:
		_reader.rotation.y = clock * 0.64 * motion
	$DownMarks.visible = not running
	$LiftMarks.visible = running and _mission.stage in [&"powering", &"lift_down", &"lift_ready"]
	$UpMarks.visible = _mission.stage == &"open"


func _set_progress(count: int, held: bool) -> void:
	_last_count = count
	_last_pause = held
	_contacts.visible_instance_count = count
	_ring.set_shader_parameter(&"copied", float(count) / CHANNELS)
	_ring.set_shader_parameter(&"paused", 1.0 if held else 0.0)
