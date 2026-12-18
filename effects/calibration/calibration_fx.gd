class_name FxCalibrationFX
extends Node3D
## ROLE-05-ART: in-world melee R energy calibration (tactical axe and massive laser axe).
##
## Presentation only. RELOAD-01 owns the calibration state machine; this module only listens to
## the frozen CombatEvents chain and never changes timing, damage, ammo, cooldown or HUD.
##   reload_started(axe|laser_axe) -> scanning ring opens in front of the weapon
##   reload_step(..., "calibrate") -> one 0.08 s pulse (ring thickens, white core, 6 motes)
##   reload_finished(...)          -> 0.22 s white core collapse (laser axe adds a 0.12 s blade flow)
##   weapon_switched / player_died / overclock_* / level clear -> 0.10 s fade, no completion flash
## A 1.0 s watchdog fades any calibration that stops without a finish or cancel event.
## Chapter tint comes from GameState.chapter_theme (fallback: art direction palette §3).

const AXE := &"axe"
const LASER_AXE := &"laser_axe"
const WHITE_CORE := Color(0.94, 0.99, 1.0)
## art_direction.md §3 fallbacks, used only when GameState.chapter_theme is unavailable.
const CHAPTER_COLORS := {
	1: Color(0.271, 0.902, 0.980),
	2: Color(0.984, 0.863, 0.341),
	3: Color(0.941, 0.761, 0.310),
	4: Color(0.949, 0.788, 0.298),
}

@export_group("Placement")
## Camera-space offset of the ring centre (weapon front, right and below the crosshair).
@export var camera_offset: Vector3 = Vector3(0.26, -0.19, -0.52)
## Ring outer radius in metres at full scale.
@export_range(0.02, 0.2, 0.001) var ring_radius: float = 0.068
## Laser axe ring is 1.15x the tactical axe ring (art_direction.md §6).
@export_range(1.0, 1.4, 0.01) var laser_scale: float = 1.15

@export_group("Timing")
@export_range(0.02, 0.3, 0.01) var rise_time: float = 0.08
@export_range(0.02, 0.3, 0.01) var step_time: float = 0.08
@export_range(0.05, 0.6, 0.01) var finish_time: float = 0.22
@export_range(0.02, 0.4, 0.01) var cancel_time: float = 0.10
@export_range(0.05, 0.4, 0.01) var flow_time: float = 0.12
@export_range(0.4, 2.0, 0.05) var watchdog_time: float = 1.0
## Authoritative calibration lengths from RELOAD-01; used only to shape the reveal curve.
@export_range(0.2, 1.2, 0.005) var axe_length: float = 0.65
@export_range(0.2, 1.4, 0.005) var laser_length: float = 0.90

@export_group("Budget")
@export_range(1, 12) var mote_count: int = 6
@export_range(0.0, 0.05, 0.001) var step_kick: float = 0.006

## True between the start event and the finish/cancel event of a melee calibration.
var active: bool = false
## &"idle", &"run", &"finish" or &"cancel".
var phase: StringName = &"idle"
## Weapon that owns the current/last calibration.
var kind: StringName = &""
var step_count: int = 0
var finish_count: int = 0
var cancel_count: int = 0
var cancel_reason: StringName = &""
var ring_scale: float = 0.0
var ring_alpha: float = 0.0
var core_alpha: float = 0.0
var flow_alpha: float = 0.0
var mote_alpha: float = 0.0
var chapter_color: Color = Color(0.271, 0.902, 0.980)

@onready var _anchor: Node3D = $Anchor
@onready var _ring: MeshInstance3D = $Anchor/Ring
@onready var _core: MeshInstance3D = $Anchor/Core
@onready var _flow: MeshInstance3D = $Anchor/Flow
@onready var _motes: MultiMeshInstance3D = $Anchor/Motes

var _director: Node = null
var _feedback: Node = null
var _ring_mat: ShaderMaterial = null
var _core_mat: ShaderMaterial = null
var _t: float = 0.0
var _step_t: float = -1.0
var _finish_t: float = -1.0
var _cancel_t: float = -1.0
var _cancel_from: float = 0.0
var _kick: float = 0.0
var _laser: bool = false
var _mote_dirs: PackedVector2Array = PackedVector2Array()


func _ready() -> void:
	_ring_mat = _ring.material_override as ShaderMaterial
	_core_mat = _core.material_override as ShaderMaterial
	_mote_dirs.resize(mote_count)
	for i in mote_count:
		var angle: float = TAU * float(i) / float(maxi(mote_count, 1))
		_mote_dirs[i] = Vector2(cos(angle), sin(angle))
	var mm: MultiMesh = _motes.multimesh
	if mm != null:
		mm.instance_count = mote_count
	visible = false
	_refresh_color()
	_apply_alpha()
	add_to_group(&"effects_module")
	var director: Node = get_tree().get_first_node_in_group(&"effects_director")
	if director != null:
		effects_director_ready(director)


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	director.call(&"register_handler", &"reload_started", _on_reload_started)
	director.call(&"register_handler", &"reload_step", _on_reload_step)
	director.call(&"register_handler", &"reload_finished", _on_reload_finished)
	director.call(&"register_handler", &"weapon_switched", _on_weapon_switched)
	director.call(&"register_handler", &"player_died", _on_player_died)
	director.call(&"register_handler", &"overclock_started", _on_overclock_started)
	director.call(&"register_handler", &"overclock_ended", _on_overclock_ended)
	director.connect(&"chapter_changed", _on_chapter_changed)
	director.connect(&"cleared", _on_cleared)
	_refresh_color()


## Colour override for checks and chapter previews (normally read from GameState).
func set_chapter_color(color: Color) -> void:
	chapter_color = color
	if _ring_mat != null:
		_ring_mat.set_shader_parameter("ring_color", color)
	if _core_mat != null:
		_core_mat.set_shader_parameter("core_color", WHITE_CORE.lerp(color, 0.25))


## Total live mesh instances and material count (budget evidence for checks).
func budget() -> Dictionary:
	var meshes: int = 0
	for node: Node in [_ring, _core, _flow, _motes]:
		if node != null:
			meshes += 1
	var mm: MultiMesh = _motes.multimesh if _motes != null else null
	return {
		"mesh_instances": meshes,
		"materials": 2,
		"mote_instances": mm.instance_count if mm != null else 0,
	}


# ---------------------------------------------------------------- events

func _on_reload_started(weapon_id: StringName, _empty: bool) -> void:
	if not _is_melee(weapon_id):
		return
	if active:
		_cancel(&"restart")
	_begin(weapon_id)


func _on_reload_step(weapon_id: StringName, step: StringName) -> void:
	if not active or weapon_id != kind:
		return
	if step != &"calibrate":
		return
	step_count += 1
	_step_t = 0.0
	_kick = step_kick * _camera_strength()


func _on_reload_finished(weapon_id: StringName) -> void:
	if not active or weapon_id != kind:
		return
	active = false
	phase = &"finish"
	_finish_t = 0.0
	finish_count += 1


func _on_weapon_switched(weapon_id: StringName) -> void:
	if active and weapon_id != kind:
		_cancel(&"switch")


func _on_player_died(_killer_id: StringName) -> void:
	if active:
		_cancel(&"death")


func _on_overclock_started() -> void:
	if active:
		_cancel(&"overclock")


func _on_overclock_ended() -> void:
	if active:
		_cancel(&"overclock")


func _on_chapter_changed(chapter: int) -> void:
	chapter_color = _color_for_chapter(chapter)
	set_chapter_color(chapter_color)


func _on_cleared() -> void:
	_hard_reset()


# ---------------------------------------------------------------- lifecycle

func _begin(weapon_id: StringName) -> void:
	active = true
	kind = weapon_id
	_laser = weapon_id == LASER_AXE
	phase = &"run"
	_t = 0.0
	_step_t = -1.0
	_finish_t = -1.0
	_cancel_t = -1.0
	_kick = 0.0
	ring_scale = 0.0
	ring_alpha = 0.0
	core_alpha = 0.0
	flow_alpha = 0.0
	mote_alpha = 0.0
	visible = true
	_refresh_color()
	_place()
	_apply_alpha()


func _cancel(reason: StringName) -> void:
	if phase == &"idle":
		return
	active = false
	phase = &"cancel"
	cancel_reason = reason
	cancel_count += 1
	_cancel_t = 0.0
	_cancel_from = maxf(ring_alpha, 0.18)


func _hard_reset() -> void:
	active = false
	phase = &"idle"
	kind = &""
	_t = 0.0
	_step_t = -1.0
	_finish_t = -1.0
	_cancel_t = -1.0
	_kick = 0.0
	ring_scale = 0.0
	ring_alpha = 0.0
	core_alpha = 0.0
	flow_alpha = 0.0
	mote_alpha = 0.0
	visible = false
	_apply_alpha()


func _process(delta: float) -> void:
	if phase == &"idle":
		return
	_t += delta
	if _step_t >= 0.0:
		_step_t += delta
		if _step_t > 0.25:
			_step_t = -1.0
	if _kick > 0.0:
		_kick = move_toward(_kick, 0.0, delta * 0.05)
	match phase:
		&"run":
			_update_run()
		&"finish":
			_update_finish(delta)
		&"cancel":
			_update_cancel(delta)
	_place()
	_apply_alpha()


func _update_run() -> void:
	var length: float = _length()
	var open: float = clampf(_t / rise_time, 0.0, 1.0)
	var grow: float = clampf((_t - rise_time) / maxf(length * 0.55 - rise_time, 0.01), 0.0, 1.0)
	var base: float = lerpf(0.35, 0.92, grow) * open
	var pulse: float = _step_env()
	ring_scale = base * _kind_scale() * (1.0 + 0.35 * pulse)
	ring_alpha = open * 0.95
	core_alpha = pulse * 0.55
	flow_alpha = 0.0
	mote_alpha = pulse
	if active and _t > watchdog_time:
		_cancel(&"watchdog")


func _update_finish(delta: float) -> void:
	_finish_t += delta
	var f: float = clampf(_finish_t / finish_time, 0.0, 1.0)
	ring_scale = lerpf(0.92, 0.42, f) * _kind_scale()
	ring_alpha = (1.0 - f) * 0.95
	var rise: float = clampf(_finish_t / 0.06, 0.0, 1.0)
	core_alpha = rise * (1.0 - smoothstep(0.18, 1.0, f)) * 0.95
	flow_alpha = 0.0
	if _laser:
		var g: float = clampf(_finish_t / flow_time, 0.0, 1.0)
		flow_alpha = (1.0 - g) * 0.9
	mote_alpha = maxf(0.0, 1.0 - f * 2.0)
	if f >= 1.0:
		_hard_reset()


func _update_cancel(delta: float) -> void:
	_cancel_t += delta
	var c: float = clampf(_cancel_t / cancel_time, 0.0, 1.0)
	var keep: float = 1.0 - c
	ring_alpha = _cancel_from * keep
	core_alpha = 0.0
	flow_alpha = 0.0
	mote_alpha = _cancel_from * keep
	if c >= 1.0:
		_hard_reset()


# ---------------------------------------------------------------- visuals

func _place() -> void:
	var cam: Camera3D = _camera()
	if cam == null:
		return
	var xform: Transform3D = cam.global_transform
	var offset: Vector3 = camera_offset + Vector3(0.0, _kick, 0.0)
	_anchor.global_transform = Transform3D(xform.basis, xform.origin + xform.basis * offset)


func _apply_alpha() -> void:
	var pulse: float = _step_env()
	if _ring_mat != null:
		_ring_mat.set_shader_parameter("fade", clampf(ring_alpha, 0.0, 1.0))
		_ring_mat.set_shader_parameter("arc", clampf(_t / maxf(_length() * 0.55, 0.01), 0.0, 1.0))
		_ring_mat.set_shader_parameter("thickness", 1.0 + 0.35 * pulse)
	if _core_mat != null:
		# Core and laser flow share the second material; both peak in the same finish window.
		_core_mat.set_shader_parameter("energy", clampf(maxf(core_alpha, flow_alpha), 0.0, 1.5))
	_ring.visible = ring_alpha > 0.002
	_motes.visible = mote_alpha > 0.002
	_core.visible = core_alpha > 0.002
	_flow.visible = _laser and flow_alpha > 0.002 and phase == &"finish"
	_ring.scale = Vector3.ONE * maxf(ring_scale, 0.0001)
	var flow_grow: float = 1.0
	if _laser:
		flow_grow = clampf(_finish_t / flow_time, 0.0, 1.0) if _finish_t >= 0.0 else 0.0
	_flow.scale = Vector3(1.0, maxf(0.15, flow_grow), 1.0)
	_update_motes()


func _update_motes() -> void:
	var mm: MultiMesh = _motes.multimesh
	if mm == null or mm.instance_count == 0:
		return
	var burst: float = _step_env()
	var radius: float = ring_radius * maxf(ring_scale, 0.0) + 0.012 * burst
	var count: int = mini(mote_count, mm.instance_count)
	for i in count:
		var p: Vector2 = _mote_dirs[i] * radius
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(p.x, p.y, 0.001)))


func _step_env() -> float:
	if _step_t < 0.0 or _step_t >= step_time:
		return 0.0
	return sin(PI * clampf(_step_t / step_time, 0.0, 1.0))


func _refresh_color() -> void:
	var chapter: int = 1
	if _director != null:
		var value: Variant = _director.get(&"chapter")
		if value != null:
			chapter = int(value)
	var color: Color = _color_for_chapter(chapter)
	var game_state: Node = get_node_or_null(^"/root/GameState")
	if game_state != null:
		var theme_res: Resource = game_state.get(&"chapter_theme") as Resource
		if theme_res != null:
			var accent: Variant = theme_res.get(&"hud_accent_color")
			if accent is Color:
				color = accent
	set_chapter_color(color)


func _color_for_chapter(chapter: int) -> Color:
	var value: Variant = CHAPTER_COLORS.get(clampi(chapter, 1, 4))
	return value if value is Color else Color(0.271, 0.902, 0.980)


func _kind_scale() -> float:
	return laser_scale if _laser else 1.0


func _length() -> float:
	return laser_length if _laser else axe_length


func _is_melee(weapon_id: StringName) -> bool:
	return weapon_id == AXE or weapon_id == LASER_AXE


func _camera() -> Camera3D:
	if _director != null and _director.has_method(&"get_camera"):
		var cam: Camera3D = _director.call(&"get_camera") as Camera3D
		if cam != null:
			return cam
	var viewport: Viewport = get_viewport()
	return viewport.get_camera_3d() if viewport != null else null


func _camera_strength() -> float:
	if _feedback == null or not is_instance_valid(_feedback):
		var scene: Node = get_tree().current_scene
		_feedback = scene.find_child("FeedbackDirector", true, false) if scene != null else null
	if _feedback == null:
		return 1.0
	var value: Variant = _feedback.get(&"camera_strength")
	return float(value) if value != null else 1.0
