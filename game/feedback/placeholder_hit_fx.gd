extends Node
## M0 placeholder hit feedback: a white flash on the hit enemy and a small blood contact at the
## impact. The blood steps aside automatically once the real gore module (FX-01) registers
## hit_landed handlers with the EffectsDirector. Presentation only.
## D54-VFX: the fallback blood is the textured contact scene (effects/d54/BloodContact.tscn), no
## longer red cubes; from chapter `body_flash_max_chapter + 1` (V2 missions, chapter 4) ordinary
## hits no longer flash the whole body: full-body highlight is reserved for finisher-ready enemies
## (effects/d54/finisher_outline.gd), hits read through the contact effect and the hit reaction.

const CONTACT_SCENE := preload("res://effects/d54/BloodContact.tscn")

## Upper bound of simultaneously alive placeholder puffs.
@export var max_puffs: int = 24
## Highest chapter whose ordinary hits still flash the whole enemy white (classic chapters 1-3).
@export_range(0, 9) var body_flash_max_chapter: int = 3

var _puffs: Array[Node] = []
var _director: Node
var _serial: int = 0


func _ready() -> void:
	CombatEvents.hit_landed.connect(_on_hit)
	_director = get_tree().get_first_node_in_group(&"effects_director")


func _real_gore_present() -> bool:
	if _director == null or not is_instance_valid(_director):
		_director = get_tree().get_first_node_in_group(&"effects_director")
	return _director != null and _director.has_method(&"handler_count") and int(_director.call(&"handler_count", &"hit_landed")) > 0


func _on_hit(info: HitInfo) -> void:
	if info.target != null and info.target.has_method(&"flash") and _body_flash_allowed():
		info.target.call(&"flash", 0.06 + 0.02 * info.tier)
	if _real_gore_present():
		return
	_spawn_puff(info)


func _body_flash_allowed() -> bool:
	# Route numbers overlap the classic campaign. Follow the same look as
	# the active contact pool, or it will overwrite the bone's local glint.
	if is_instance_valid(_director) and _director is EffectsDirector:
		return _director.chapter <= body_flash_max_chapter
	var state_node: Node = get_node_or_null(^"/root/GameState")
	var chapter: int = int(state_node.get(&"chapter")) if state_node != null else 1
	return chapter <= body_flash_max_chapter


func _spawn_puff(info: HitInfo) -> void:
	var level := get_tree().get_first_node_in_group(&"game_world") as Node3D
	if level == null:
		return
	var puff: D54BloodContact = CONTACT_SCENE.instantiate() as D54BloodContact
	level.add_child(puff)
	var into: Vector3 = info.direction.normalized() if info.direction.length_squared() > 0.0001 else Vector3.FORWARD
	var normal: Vector3 = info.normal.normalized() if info.normal.length_squared() > 0.0001 else -into
	_serial += 1
	puff.play(info.position, (normal + Vector3.UP * 0.25).normalized(), (into + Vector3.UP * 0.35).normalized(),
		0.4 + 0.2 * float(info.tier), 1.0, _serial)
	_puffs.append(puff)
	while _puffs.size() > max_puffs:
		var old: Node = _puffs.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	get_tree().create_timer(0.8, false).timeout.connect(func() -> void:
		if is_instance_valid(puff):
			_puffs.erase(puff)
			puff.queue_free())
