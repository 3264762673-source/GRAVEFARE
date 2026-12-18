class_name FlowSystem
extends Node
# D-29 build-archetype chain. Consecutive kills with weapons of the same archetype inside the
# window build "flow" (up to MAX_STACKS); a kill with another archetype restarts the chain at one.
# Gameplay-owned: WeaponSystem calls register_kill() after a resolved kill and reads the scale
# helpers when it computes damage, fire rate, blast radius and refunds. Presentation only reads
# archetype / stacks / time_left and listens to flow_changed.
#   blood      - close hits deal more damage, kills heal
#   marksman   - weak-point multiplier grows, 3+ stacks refund a round on a weak-point kill
#   barrage    - fire rate grows, 5 stacks calm the recoil
#   demolition - blast radius grows, 3+ stacks refund a round of the explosive's calibre

signal flow_changed(archetype: StringName, stacks: int)

const MAX_STACKS: int = 5
const ARCHETYPES: Array[StringName] = [&"blood", &"marksman", &"barrage", &"demolition"]

@export var window: float = 7.0
@export var blood_damage_per_stack: float = 0.05
@export var blood_close_range: float = 6.0
@export var blood_heal_per_stack: float = 3.0
@export var marksman_weak_per_stack: float = 0.12
@export var marksman_refund_stacks: int = 3
@export var barrage_rate_per_stack: float = 0.04
@export var barrage_calm_stacks: int = 5
@export var barrage_calm_recoil: float = 0.8
@export var demolition_radius_per_stack: float = 0.06
@export var demolition_refund_stacks: int = 3

var player: FpsPlayer
var archetype: StringName = &""
var stacks: int = 0
var time_left: float = 0.0


func _ready() -> void:
	player = get_parent() as FpsPlayer


func reset() -> void:
	archetype = &""
	stacks = 0
	time_left = 0.0
	flow_changed.emit(archetype, stacks)


## Called by WeaponSystem for every kill the player dealt with `data`.
func register_kill(data: WeaponData) -> void:
	if data == null or data.archetype == &"":
		return
	if data.archetype == archetype and time_left > 0.0:
		stacks = mini(MAX_STACKS, stacks + 1)
	else:
		archetype = data.archetype
		stacks = 1
	time_left = window
	if archetype == &"blood" and player != null and player.alive:
		player.heal(blood_heal_per_stack * stacks, &"flow")
	flow_changed.emit(archetype, stacks)


## Stacks that apply to `data` right now (0 when another archetype owns the chain).
func stacks_for(data: WeaponData) -> int:
	if data == null or data.archetype == &"" or data.archetype != archetype or time_left <= 0.0:
		return 0
	return stacks


func damage_scale(data: WeaponData, distance: float) -> float:
	if stacks_for(data) > 0 and archetype == &"blood" and distance <= blood_close_range:
		return 1.0 + blood_damage_per_stack * stacks
	return 1.0


func weak_bonus(data: WeaponData) -> float:
	return marksman_weak_per_stack * stacks_for(data) if archetype == &"marksman" else 0.0


func rate_scale(data: WeaponData) -> float:
	return 1.0 + barrage_rate_per_stack * stacks_for(data) if archetype == &"barrage" else 1.0


func recoil_scale(data: WeaponData) -> float:
	if archetype == &"barrage" and stacks_for(data) >= barrage_calm_stacks:
		return barrage_calm_recoil
	return 1.0


func blast_scale(data: WeaponData) -> float:
	return 1.0 + demolition_radius_per_stack * stacks_for(data) if archetype == &"demolition" else 1.0


func marksman_refund(data: WeaponData) -> bool:
	return archetype == &"marksman" and stacks_for(data) >= marksman_refund_stacks


func demolition_refund(data: WeaponData) -> bool:
	return archetype == &"demolition" and stacks_for(data) >= demolition_refund_stacks


func _physics_process(delta: float) -> void:
	if time_left <= 0.0:
		return
	time_left -= delta / maxf(Engine.time_scale, 0.001)
	if time_left <= 0.0:
		time_left = 0.0
		stacks = 0
		archetype = &""
		flow_changed.emit(archetype, stacks)
