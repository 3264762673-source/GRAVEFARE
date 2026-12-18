class_name TutorialHints
extends Node
## One-time teaching hints from the design's teaching ledger (design.md 首次游玩体验), each shown at
## its moment and only once per session: execution (first executable enemy), reload (first
## reload: "+1" / empty is slower), keyboard warrior bolts can be dodged, colossus charge (side
## step), locked door (needs the matching token), secret wall (glitch shimmer), power cabinet
## (shoot it or kick enemies into it). Close-kill healing and overclock hints are raised where
## those rules resolve (player / HUD). Reads events and positions; never changes gameplay state.

## Distance at which a nearby thing (door, cabinet, enemy type) triggers its hint.
@export var notice_distance: float = 9.0
## Seconds between proximity scans (hints do not need per-frame checks).
@export var scan_interval: float = 0.25

var player: Node3D
var level: Node3D
var _scan: float = 0.0
## The chapter-1 tutorial card teaches reload in its own step; avoid a duplicate notice then.
var reload_hint_suppressed: bool = false

const HINTS := {
	&"execute": "Wounded: get close and press F to execute · heals",
	&"reload": "Reload: +1 with a round chambered · slower when empty",
	&"keyboard": "Slow garbled bolts · strafe to dodge",
	&"colossus": "Charge · sidestep · stunned by walls",
	&"locked": "Locked door: needs the matching-colour token",
	&"secret": "The wall is flickering · try E",
	&"powerbox": "Power cabinet: shoot it or kick it",
	&"slot_cycle": "Several guns in one slot: press the number again to cycle",
	&"spinup": "Chaingun: hold fire, it only shoots once the barrels spin up",
	&"blast_self": "Explosions hurt you too: keep your distance before firing",
	&"flow": "Same-style kill streaks: stacking chain bonus",
}


func _ready() -> void:
	CombatEvents.enemy_state_changed.connect(_on_enemy_state)
	CombatEvents.reload_started.connect(_on_reload_started)
	CombatEvents.weapon_switched.connect(_on_weapon_switched)
	CombatEvents.player_damaged.connect(_on_player_damaged)


func setup(new_level: Node3D, new_player: Node3D) -> void:
	level = new_level
	player = new_player
	for door in level.call(&"members", &"door"):
		# D40-TEXT: V2 seal doors explain themselves ("封印：需要{color}圣印"); the classic
		# "access token" teaching hint stays with classic doors.
		if door.get(&"text_style") == &"v2":
			continue
		if door.has_signal(&"access_denied") and not door.is_connected(&"access_denied", _on_denied):
			door.connect(&"access_denied", _on_denied)


func _on_reload_started(weapon_id: StringName, _empty: bool) -> void:
	if reload_hint_suppressed or player == null or not is_instance_valid(player):
		return
	var weapons: WeaponSystem = player.get("weapons") as WeaponSystem
	if weapons == null:
		return
	if weapons.current != null and weapons.current.id == weapon_id:
		if weapons.current.kind == WeaponData.Kind.FIREARM:
			show_once(&"reload")
		return
	for data in weapons.loadout:
		if data != null and data.id == weapon_id:
			if data.kind == WeaponData.Kind.FIREARM:
				show_once(&"reload")
			return
	for data in weapons.catalog:
		if data != null and data.id == weapon_id:
			if data.kind == WeaponData.Kind.FIREARM:
				show_once(&"reload")
			return


## D-29: arsenal teaching hints, each once per session and never during the chapter-1 tutorial card.
func _on_weapon_switched(weapon_id: StringName) -> void:
	if reload_hint_suppressed or player == null or not is_instance_valid(player):
		return
	var weapons: WeaponSystem = player.get("weapons") as WeaponSystem
	if weapons == null or weapons.current == null:
		return
	if weapon_id == &"chaingun":
		show_once(&"spinup")
	if weapons.weapons_in_slot(weapons.current.slot).size() > 1:
		show_once(&"slot_cycle")


func _on_player_damaged(_amount: float, _from: Vector3, source_id: StringName) -> void:
	if source_id == &"self_blast":
		show_once(&"blast_self")


## Show a hint the first time only. Returns true when it was shown now.
func show_once(id: StringName) -> bool:
	if GameState.has_seen_hint(id) or not HINTS.has(id):
		return false
	GameState.mark_hint(id)
	GameState.notify(StringName("hint.%s" % id), String(HINTS[id]), {})
	return true


func _on_denied(_key: StringName) -> void:
	show_once(&"locked")


func _on_enemy_state(_enemy: Node3D, state: StringName) -> void:
	if state == &"executable" or state == &"wounded":
		show_once(&"execute")


func _process(delta: float) -> void:
	if level == null or player == null or not is_instance_valid(level):
		return
	_scan -= delta
	if _scan > 0.0:
		return
	_scan = scan_interval
	var at := player.global_position
	if not GameState.has_seen_hint(&"powerbox"):
		for box in level.call(&"members", &"power_box"):
			if not bool(box.get(&"is_exploded")) and (box as Node3D).global_position.distance_to(at) <= notice_distance and _visible(box as Node3D):
				show_once(&"powerbox")
				break
	if not GameState.has_seen_hint(&"secret"):
		for secret in level.call(&"members", &"secret"):
			if not bool(secret.get(&"found")) and (secret as Node3D).global_position.distance_to(at) <= 4.5:
				show_once(&"secret")
				break
	if not GameState.has_seen_hint(&"locked"):
		for door in level.call(&"members", &"door"):
			if String(door.get(&"required_key")) != "" and not GameState.has_key(door.get(&"required_key")) and (door as Node3D).global_position.distance_to(at) <= 5.0 and _visible(door as Node3D):
				show_once(&"locked")
				break
	for enemy in level.call(&"members", &"enemy"):
		var e := enemy as Node3D
		if not bool(e.call(&"is_alive")) or e.global_position.distance_to(at) > 18.0:
			continue
		var kind := String((e.get(&"data") as Resource).get(&"id")) if e.get(&"data") != null else ""
		if kind.begins_with("keyboard") and _visible(e):
			show_once(&"keyboard")
		elif kind.begins_with("colossus") and _visible(e):
			show_once(&"colossus")


## In the camera view and not behind a wall.
func _visible(node: Node3D) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var point := node.global_position + Vector3(0, 1.2, 0)
	if not cam.is_position_in_frustum(point):
		return false
	var query := PhysicsRayQueryParameters3D.create(cam.global_position, point, 1)
	var hit := node.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	var n := hit.collider as Node
	return n == node or node.is_ancestor_of(n)
