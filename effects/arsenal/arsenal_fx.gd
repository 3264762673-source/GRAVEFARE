class_name FxArsenalFX
extends Node3D
## D-29 presentation for the new weapons: rail / revolver / chaingun beams and tracers, rocket and
## grenade shockwaves with a fireball flash, chainsaw bite sparks and flow-chain pulses.
## Reads WeaponSystem presentation signals (shot_traced, arsenal_event) and CombatEvents through
## the EffectsDirector. Never writes gameplay state.

const BEAM_SCENE := preload("res://effects/arsenal/BeamTrace.tscn")
const RING_SCENE := preload("res://effects/arsenal/BlastRing.tscn")
const SPARK_SCENE := preload("res://effects/arsenal/SparkBurst.tscn")

## Beam look per weapon id: width (m), edge colour, core colour, seconds.
@export var beam_styles: Dictionary = {
	&"rail": {"width": 0.22, "edge": Color(0.2, 0.9, 1.0), "core": Color(1, 1, 1), "time": 0.32},
	&"revolver": {"width": 0.035, "edge": Color(1.0, 0.85, 0.5), "core": Color(1, 1, 0.9), "time": 0.07},
	&"chaingun": {"width": 0.03, "edge": Color(1.0, 0.7, 0.25), "core": Color(1, 0.95, 0.8), "time": 0.06},
	&"ak74n": {"width": 0.022, "edge": Color(1.0, 0.75, 0.3), "core": Color(1, 0.95, 0.8), "time": 0.05},
	&"glock17": {"width": 0.018, "edge": Color(1.0, 0.8, 0.4), "core": Color(1, 1, 0.9), "time": 0.045},
}
@export_range(2, 24) var beam_pool: int = 10
@export_range(1, 8) var ring_pool: int = 4
@export_range(2, 16) var spark_pool: int = 8
@export var rocket_color: Color = Color(1.0, 0.55, 0.15)
@export var grenade_color: Color = Color(0.55, 1.0, 0.4)
@export var plasma_color: Color = Color(1.0, 0.3, 0.85)
## Per-chapter tint for beams, blasts and sparks (index = chapter - 1): chapter 1 neon cyan,
## 2 corporate amber, 3 storybook gold / pink, 4 wasteland ember.
@export var chapter_tints: Array[Color] = [
	Color(0.25, 0.95, 1.0), Color(1.0, 0.72, 0.25), Color(1.0, 0.82, 0.45), Color(1.0, 0.42, 0.18),
]
@export_range(0.0, 1.0, 0.05) var chapter_tint_mix: float = 0.35

var _director: Node = null
var _beams: Array[Node3D] = []
var _beam_next: int = 0
var _rings: Array[Node3D] = []
var _ring_next: int = 0
var _sparks: Array[CPUParticles3D] = []
var _spark_next: int = 0
var _weapons: WeaponSystem = null
var _budget_scale: float = 1.0
var _chapter: int = 1
var _stats := {"beams": 0, "rings": 0, "sparks": 0}


func _ready() -> void:
	for i in beam_pool:
		var b := BEAM_SCENE.instantiate() as Node3D
		add_child(b)
		_beams.append(b)
	for i in ring_pool:
		var r := RING_SCENE.instantiate() as Node3D
		add_child(r)
		_rings.append(r)
	for i in spark_pool:
		var s := SPARK_SCENE.instantiate() as CPUParticles3D
		add_child(s)
		_sparks.append(s)
	add_to_group(&"effects_module")
	var director: Node = get_tree().get_first_node_in_group(&"effects_director")
	if director != null:
		effects_director_ready(director)
	_bind_weapons.call_deferred()


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	director.call(&"register_handler", &"explosion", _on_explosion)
	director.call(&"register_handler", &"level_started", _on_level_started)
	director.call(&"register_handler", &"hit_landed", _on_hit_landed)
	director.connect(&"cleared", clear)
	director.connect(&"quality_changed", _on_quality_changed)
	_budget_scale = float(director.get(&"budget_scale"))
	director.connect(&"chapter_changed", func(value: int) -> void: _chapter = value)
	_chapter = int(director.get(&"chapter"))


## Chapter tint blended into an effect colour (hue shift only; brightness is the effect's own).
func _tint(color: Color) -> Color:
	var tint: Color = chapter_tints[clampi(_chapter - 1, 0, chapter_tints.size() - 1)]
	return color.lerp(tint, chapter_tint_mix)


func _on_quality_changed(_level: StringName, budget_scale: float) -> void:
	_budget_scale = budget_scale


func _on_level_started(_id: StringName, _chapter: int) -> void:
	_bind_weapons.call_deferred()


func _bind_weapons() -> void:
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player == null:
		return
	var weapons := player.get_node_or_null("Weapons") as WeaponSystem
	if weapons == null or weapons == _weapons:
		return
	_weapons = weapons
	weapons.shot_traced.connect(_on_shot_traced)
	weapons.arsenal_event.connect(_on_arsenal_event)


func clear() -> void:
	for b in _beams:
		b.call(&"stop")
	for r in _rings:
		r.call(&"stop")


func stats() -> Dictionary:
	return _stats.duplicate()


## One beam or tracer. Automatic weapons draw fewer tracers when the budget is low.
func play_beam(weapon_id: StringName, from: Vector3, to: Vector3, field_amount: float = -1.0) -> void:
	var style: Dictionary = beam_styles.get(weapon_id, {})
	if style.is_empty():
		return
	var automatic: bool = weapon_id == &"ak74n" or weapon_id == &"chaingun"
	if automatic and _budget_scale < 0.6 and (Engine.get_frames_drawn() % 2) == 1:
		return
	var b: Node3D = _beams[_beam_next]
	_beam_next = (_beam_next + 1) % _beams.size()
	b.call(&"play", from, to, float(style["width"]), _tint(style["edge"]), style["core"], float(style["time"]), field_amount)
	_stats["beams"] = int(_stats["beams"]) + 1


func play_ring(pos: Vector3, radius: float, color: Color, duration: float, light_peak: float) -> void:
	var r: Node3D = _rings[_ring_next]
	_ring_next = (_ring_next + 1) % _rings.size()
	r.call(&"play", pos, radius, _tint(color), duration, light_peak)
	_stats["rings"] = int(_stats["rings"]) + 1


func play_sparks(pos: Vector3, normal: Vector3, color: Color, strength: float) -> void:
	var s: CPUParticles3D = _sparks[_spark_next]
	_spark_next = (_spark_next + 1) % _sparks.size()
	s.call(&"play", pos, normal, _tint(color), strength * _budget_scale)
	_stats["sparks"] = int(_stats["sparks"]) + 1


func _on_shot_traced(weapon_id: StringName, from: Vector3, to: Vector3) -> void:
	var amount: float = -1.0
	if weapon_id == &"rail" and _weapons != null and _weapons.player != null:
		var owner_view: FpsPlayer = _weapons.player
		if owner_view.field_mode and owner_view.camera.is_current():
			var settings: GameSettings = owner_view.get_node_or_null(^"../GameSettings") as GameSettings
			amount = settings.flash_strength if settings != null else 1.0
	play_beam(weapon_id, from, to, amount)


func _on_arsenal_event(kind: StringName, weapon_id: StringName, at: Vector3) -> void:
	match kind:
		&"bounce":
			play_sparks(at, Vector3.UP, grenade_color, 0.8)
		&"impact":
			var color: Color = plasma_color if weapon_id == &"plasma" else Color(1, 0.8, 0.4)
			play_sparks(at, Vector3.UP, color, 1.1)
			play_ring(at, 0.9, color, 0.22, 2.5)
		&"saw_bite":
			play_sparks(at, Vector3.UP, Color(1.0, 0.35, 0.1), 1.0)


func _on_explosion(pos: Vector3, radius: float) -> void:
	if _director != null and _director.has_provider(&"greyline_blast_pool"):
		return
	# The ExplosionFX module draws the fireball; this adds the demolition shockwave and the
	# rocket / grenade tint. Power cabinets (radius ~3) also get a ring.
	var color: Color = rocket_color if radius >= 4.0 else grenade_color
	play_ring(pos, radius, color, 0.5, 7.0)
	play_sparks(pos + Vector3.UP * 0.2, Vector3.UP, color, 2.0)


func _on_hit_landed(info: Object) -> void:
	if info == null:
		return
	if StringName(info.get(&"weapon_id")) == &"chainsaw" and bool(info.get(&"killed")):
		play_sparks(info.get(&"position"), -Vector3(info.get(&"direction")), Color(1, 0.15, 0.1), 1.8)
