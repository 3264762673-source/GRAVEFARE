extends SceneTree
## D40-HUDHIT (docs/execution/D40-HUDHIT.md; PT-D40 fix), rendered, from the real entry scene:
## V2 crosshair hit marker — real bolter shots in the training room: a body hit shows the white
## marker, a head hit yellow, a kill red and 1.4x with the ring; a shot into the wall shows nothing;
## the classic marker is muted while the V2 HUD shows (one marker on screen) and the V2 marker only
## lives in V2 mode; in a classic chapter the classic marker still shows on a hit. Training targets:
## the localized training label and the floor ring exist on the three drill targets and on no pen xeno; a hit
## flashes the target.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_hudhit_check.gd --label D40-HUDHIT
## Prints V2_HUDHIT_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var marker: Control
var classic: Control
var level: Node
var hits: Array = []
var surfaces: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(
			&"hit_landed",
			func(
					info: Object
			) -> void: hits.append(
					[info.get("target"), bool(info.get("is_weakpoint")), bool(info.get("killed"))]
			)
	)
	bus.connect(
			&"surface_hit",
			func(_p: Vector3, _n: Vector3, _w: StringName, _c: Object) -> void: surfaces += 1
	)
	game.set("v2_intro_enabled", false)
	game.call(&"start_v2_training")
	await _frames(10)
	level = game.get("level")
	var mission: Node = level.get_node("Mission")
	mission.call(&"_end_staging")
	mission.call(&"_enter", 2)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	intent = player.get("intent")
	var v2_hud: Node = game.get("v2_hud")
	marker = v2_hud.call(&"hit_marker")
	classic = game.get_node("HudLayer/Hud").get("hit_marker")
	u.check(marker != null and marker.is_visible_in_tree(), "V2 HUD carries the hit marker")
	await _frames(4)
	u.check(
			is_equal_approx(classic.self_modulate.a, 0.0),
			"the classic marker is muted while the V2 HUD shows"
	)
	_targets_check()
	# Miss: aim at the wall well above the targets.
	var t0: Node3D = level.get_node("Enemies/Targets/Target_0")
	_aim(t0.global_position + Vector3(0, 7.0, -8.0))
	await _frames(4)
	var s_before := surfaces
	var h_before := hits.size()
	var miss_seen := await _fire_and_watch()
	u.check(
			surfaces > s_before and hits.size() == h_before,
			"a wall shot hits a surface, not an enemy"
	)
	u.check(not miss_seen, "a miss shows no hit marker")
	await _frames(30)
	# Body hit (target 0 torso): white, alive after one 34 dmg shot.
	_aim(t0.global_position + Vector3(0, 1.05, 0))
	await _frames(4)
	var seen := await _fire_and_watch(true)
	u.check(
			seen and hits.size() > h_before and not bool(hits[-1][2]) and not bool(hits[-1][1]),
			"body hit lands, target alive (%s)" % str(hits.slice(h_before))
	)
	u.check(
			seen
			and _last_color.is_equal_approx(marker.get("hit_color"))
			and is_equal_approx(_last_scale, 1.0),
			"body hit: white marker at 1x (%s, %.2f)" % [str(_last_color), _last_scale]
	)
	u.check(
			bool(t0.call(&"flashing")) or float(t0.get("last_flash")) >= 0.14,
			"the hit target flashes white (%.2f s)" % float(t0.get("last_flash"))
	)
	u.data["shot_body"] = _last_shot
	await _frames(30)
	# Kill: a second body shot finishes target 0 (50 health).
	seen = await _fire_and_watch(true)
	u.check(seen and bool(hits[-1][2]), "second body shot kills the target")
	u.check(
			seen
			and _last_kill
			and _last_color.is_equal_approx(marker.get("kill_color"))
			and _last_scale >= 1.39,
			"kill: red marker at 1.4x (%s, %.2f)" % [str(_last_color), _last_scale]
	)
	u.data["shot_kill"] = _last_shot
	await _frames(30)
	# Head hit on target 1: yellow (and a head shot kills: 51 > 50, so the kill colour wins).
	var t1: Node3D = level.get_node("Enemies/Targets/Target_1")
	t1.set(&"health", 200.0)
	# Head shots (weak point): a few tries absorb the bolter's spread.
	var head_hit := false
	for attempt in 6:
		var head: Node3D = t1.get_node("HeadHitbox")
		_aim(head.global_position)
		await _frames(20)
		var before := hits.size()
		seen = await _fire_and_watch(true)
		if hits.size() > before and bool(hits[-1][1]):
			head_hit = true
			break
	u.data["head_attempts"] = hits.size()
	u.check(
			head_hit and not bool(hits[-1][2]),
			"head shot lands as a weak point (target kept alive for the colour check)"
	)
	u.check(
			seen and _last_color.is_equal_approx(marker.get("weak_color")),
			"head hit: yellow marker (%s)" % str(_last_color)
	)
	u.data["shot_head"] = _last_shot
	await _frames(30)
	u.check(
			not bool(marker.call(&"hit_visible")),
			"the marker fades out (%.2f s)" % float(marker.get("hit_time"))
	)
	var ht := float(marker.get("hit_time"))
	u.check(ht >= 0.15 and ht <= 0.25, "marker lasts 0.15-0.25 s (%.2f)" % ht)
	await _classic_check()
	u.finish("V2_HUDHIT_RESULT")


var _last_color: Color = Color()
var _last_scale: float = 0.0
var _last_kill: bool = false
var _last_shot: String = ""


## Fire one bolter round; return whether the V2 marker became visible within 12 frames, record its
## colour / scale and optionally screenshot the frame.
func _fire_and_watch(shoot: bool = false) -> bool:
	intent.set(&"fire_pressed", true)
	for i in 12:
		await process_frame
		if bool(marker.call(&"hit_visible")):
			_last_color = marker.call(&"marker_color")
			_last_scale = float(marker.call(&"marker_scale"))
			_last_kill = bool(marker.call(&"marker_is_kill"))
			if shoot:
				_last_shot = await u.screenshot("d40_hudhit_%d" % hits.size())
			return true
	return false


func _targets_check() -> void:
	var targets: Node = level.get_node("Enemies/Targets")
	var expected: String = i18n.text("v2.train.target_label", "Training target", {})
	var labelled: int = 0
	for t in targets.get_children():
		var label := t.get_node_or_null("TargetLabel") as Label3D
		var ring := t.get_node_or_null("TargetRing") as MeshInstance3D
		if (
				label != null
				and ring != null
				and label.is_visible_in_tree()
				and ring.is_visible_in_tree()
				and label.text == expected
		):
			labelled += 1
	u.check(
			labelled == 3,
			"all 3 drill targets carry the localized label and the floor ring (%d)" % labelled
	)
	var pen_marked := 0
	for x in level.get_node("Enemies/Pen").get_children():
		if x.get_node_or_null("TargetLabel") != null or x.get_node_or_null("TargetRing") != null:
			pen_marked += 1
	u.check(pen_marked == 0, "no pen xeno carries a target label or ring")
	var label0 := targets.get_child(0).get_node("TargetLabel") as Label3D
	u.check(
			label0.billboard == BaseMaterial3D.BILLBOARD_ENABLED and label0.fixed_size,
			"label is a fixed-size billboard"
	)
	var cam := player.get("camera") as Camera3D
	u.check(
			cam.is_position_in_frustum(label0.global_position),
			"the first target's label is in view at step 2"
	)


## Classic chapter: no V2 HUD, the classic marker is unmuted and still shows on a hit.
func _classic_check() -> void:
	game.call(&"start_level", load(String(game.get("default_level_path"))), false)
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	await _frames(10)
	u.check(
			not bool(game.get("v2_mode")) and not marker.is_visible_in_tree(),
			"classic chapter: the V2 marker is not shown"
	)
	u.check(
			is_equal_approx(classic.self_modulate.a, 1.0),
			"classic chapter: the classic marker is restored"
	)
	var lvl: Node = game.get("level")
	var enemy: Node3D = null
	for e in lvl.find_children("*", "CharacterBody3D", true, false):
		if e.is_in_group(&"enemy") and bool(e.call(&"is_alive")):
			enemy = e
			break
	u.check(enemy != null, "classic chapter has an enemy to hit")
	if enemy == null:
		return
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set(&"attacker", player)
	info.set(&"target", enemy)
	info.set(&"damage", 1.0)
	info.set(&"weapon_id", &"pistol")
	info.set(&"direction", Vector3.FORWARD)
	info.set(&"position", enemy.global_position + Vector3(0, 1.0, 0))
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)
	await process_frame
	u.check(
			bool(classic.call(&"hit_visible")) and classic.is_visible_in_tree(),
			"classic chapter: the classic hit marker still shows on a hit"
	)


func _aim(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var d := point - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
