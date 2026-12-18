extends SceneTree

## Exercise the complete template, including notice growth and narrow windows.
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(value: bool, label: String) -> void:
	checks += 1
	if value: return
	failures += 1
	push_error(label)

func settle() -> void:
	for frame in 12: await process_frame

func check_layout(scene: Node, label: String) -> void:
	await settle()
	var hud: Control = scene._hud
	var chat: Control = scene._chat_panel
	var buttons: Control = hud._join.get_parent()
	var view := root.get_visible_rect()
	check(view.encloses(buttons.get_global_rect()), label + ": actions remain inside the window")
	check(not buttons.get_global_rect().intersects(chat.get_global_rect()), label + ": chat does not cover actions")
	check(not hud._board.get_global_rect().intersects(chat.get_global_rect()), label + ": chat does not cover notices")
	var scroll := chat.get_parent().get_parent() as ScrollContainer
	scroll.ensure_control_visible(chat)
	await settle()
	var visible_chat := chat.get_global_rect().intersection(scroll.get_global_rect())
	check(visible_chat.has_area(), label + ": chat remains reachable by scrolling")
	check(not visible_chat.intersects(buttons.get_global_rect()), label + ": scrolling preserves the action row")
	check(chat.get_global_rect().position.x >= view.position.x and chat.get_global_rect().end.x <= view.end.x,
		label + ": chat fits the window width")
	scroll.scroll_vertical = 0
	await settle()
	chat._choice.grab_focus()
	await settle()
	check(scroll.get_global_rect().encloses(chat._choice.get_global_rect()),
		label + ": keyboard focus scrolls chat into view; scroll=" + str(scroll.get_global_rect()) + " choice=" + str(chat._choice.get_global_rect()))
	chat._choice.release_focus()
	scroll.scroll_vertical = 0

func _run() -> void:
	var scene := (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for viewport: Vector2i in [Vector2i(960, 540), Vector2i(640, 360), Vector2i(1280, 720)]:
		root.size = viewport
		root.content_scale_size = viewport
		scene._hud.clear_notices()
		scene._hud.show_status("offline", false)
		await check_layout(scene, str(viewport) + " initial")
		for index in 5:
			var member := SessionMember.new()
			member.display_name = "Player " + str(index) + " with a long display name"
			scene._hud.member_joined(member)
		await check_layout(scene, str(viewport) + " five notices")
		scene._hud.show_status("CONNECTION_FAILED: " + "A long failure explanation. ".repeat(12), false)
		await check_layout(scene, str(viewport) + " long error")
	scene.queue_free()
	await process_frame
	print("HUD_LAYOUT_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
