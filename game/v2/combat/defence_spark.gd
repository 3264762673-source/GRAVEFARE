extends Node3D
## Basic block / parry / guard-break spark (docs/design_v2.md §16.5): a one-shot particle burst
## and a short light flash, then the node frees itself. D40-FX replaces this with the full look.

@export var parry_color: Color = Color(0.75, 0.9, 1.0)
@export var block_color: Color = Color(1.0, 0.8, 0.45)
@export var break_color: Color = Color(1.0, 0.35, 0.12)
@export var flash_time: float = 0.12

var kind: StringName = &"blocked"
var _left: float = 0.0

@onready var particles: CPUParticles3D = $Particles
@onready var flash_light: OmniLight3D = $Flash


func burst(what: StringName) -> void:
	kind = what
	var color := block_color
	var amount := 18
	var energy := 2.0
	match what:
		&"parried":
			color = parry_color
			amount = 40
			energy = 4.0
		&"guard_break":
			color = break_color
			amount = 28
			energy = 3.0
	particles.amount = amount
	particles.color = color
	particles.emitting = true
	flash_light.light_color = color
	flash_light.light_energy = energy
	flash_light.visible = true
	_left = maxf(particles.lifetime, flash_time) + 0.1


func _process(delta: float) -> void:
	_left -= delta
	var k := clampf(1.0 - _left / maxf(flash_time, 0.01), 0.0, 1.0)
	flash_light.light_energy *= 1.0 - k * 0.5
	if _left <= 0.0:
		queue_free()
