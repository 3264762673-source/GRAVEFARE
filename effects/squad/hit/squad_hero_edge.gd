class_name SquadHeroEdge
extends CanvasLayer
## Hero hit feedback on the old screen layer (SQ-FX-A): a red edge flash for every hit, plus a
## blue shield-crack overlay while the hero still has shield. Driven by SquadEvents.hero_damaged.
## Layer 0 = above the 3D view, below the HUD.

@export var full_hit_amount: float = 25.0
@export var min_hit: float = 0.25
@export var decay_per_second: float = 1.5

var hit: float = 0.0
var shield: float = 0.0

@onready var _damage: ColorRect = $Root/Damage
@onready var _crack: ColorRect = $Root/Shield

var _damage_mat: ShaderMaterial
var _crack_mat: ShaderMaterial


func _ready() -> void:
	_damage_mat = _damage.material as ShaderMaterial
	_crack_mat = _crack.material as ShaderMaterial
	_damage.visible = false
	_crack.visible = false


func flash(amount: float, has_shield: bool) -> void:
	hit = clampf(maxf(hit, min_hit + (1.0 - min_hit) * amount / maxf(full_hit_amount, 1.0)), 0.0, 1.0)
	_damage.visible = true
	if has_shield:
		shield = clampf(maxf(shield, 0.55 + 0.45 * amount / maxf(full_hit_amount, 1.0)), 0.0, 1.0)
		_crack.visible = true


func reset() -> void:
	hit = 0.0
	shield = 0.0
	_damage.visible = false
	_crack.visible = false


func _process(delta: float) -> void:
	if hit > 0.0:
		hit = maxf(0.0, hit - decay_per_second * delta)
		_damage_mat.set_shader_parameter(&"hit", hit)
		if hit <= 0.0:
			_damage.visible = false
	if shield > 0.0:
		shield = maxf(0.0, shield - decay_per_second * delta)
		_crack_mat.set_shader_parameter(&"strength", shield)
		if shield <= 0.0:
			_crack.visible = false
