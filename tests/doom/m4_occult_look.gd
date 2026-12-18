extends SceneTree
## Rendered D-27 representative: actual game camera, chapter lighting, HUD and triggered effects.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var pulse_seen: bool = false
var cues: Array[StringName] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	var player: Node3D = game.get("player")
	player.call(&"set_input_owner", &"script")
	var system: Node = player.get_node("Occult")
	for enemy in game.get("level").call(&"members", &"enemy"):
		(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
	for id in [&"garlic_aura", &"holy_water", &"orbital_tome", &"holy_bolt"]:
		system.call(&"collect", id)
	system.attack_triggered.connect(
			func(id: StringName, _at: Transform3D) -> void:
				if id == &"garlic_aura":
					pulse_seen = true,
	)
	var audio := get_first_node_in_group(&"audio_director")
	if audio != null:
		audio.cue_played.connect(
				func(id: StringName, _p: Vector3, _positional: bool) -> void: cues.append(id)
		)
	var enemy := (load("res://game/enemies/Scroller.tscn") as PackedScene).instantiate() as Node3D
	game.get_node("World").add_child(enemy)
	enemy.global_position = player.global_position + (player.call(&"forward_dir") as Vector3) * 2.7
	enemy.set("health", 1000.0)
	enemy.set_physics_process(false)
	var hud: Control = game.get_node("HudLayer/Hud")
	var bar: Control = hud.get_node("OccultBar")
	for i in 70:
		await physics_frame
		if pulse_seen:
			break
	u.check(pulse_seen, "real garlic cooldown triggers the complete audiovisual pulse")
	u.check(cues.has(&"axe_swing"), "occult attack reaches the existing audio cue mixer")
	u.check((bar.get_node("Garlic/Level") as Label).text == "1", "desktop HUD shows owned level")
	u.check(_inside(bar, Vector2(1280, 720)), "desktop occult bar is inside the viewport")
	u.data["desktop_shot"] = await u.screenshot("occult_desktop")
	root.size = Vector2i(844, 390)
	var touch: Control = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	hud.call(&"apply_touch_mode", true, true)
	await u.frames(8)
	u.check(_inside(bar, Vector2(844, 390)), "mobile occult bar stays inside the short viewport")
	var utility: Control = hud.get_node("FloatingHud/Utility")
	u.check(
			not bar.get_global_rect().intersects(utility.get_global_rect()),
			"mobile occult bar does not overlap melee/kick controls"
	)
	u.data["mobile_shot"] = await u.screenshot("occult_phone")
	u.data["cues"] = cues
	u.finish("M4_OCCULT_LOOK_RESULT")


func _inside(control: Control, viewport: Vector2) -> bool:
	var rect := control.get_global_rect()
	return (
			rect.position.x >= 0.0
			and rect.position.y >= 0.0
			and rect.end.x <= viewport.x
			and rect.end.y <= viewport.y
	)
