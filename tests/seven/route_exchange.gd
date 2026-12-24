extends SceneTree
## Independent local profiles, a public SDK-shaped store and real viewport input.
## This fixture never sends a cloud request or attempts a payment.
const Util = preload("res://tests/doom/check_util.gd")
const Book = preload("res://game/greyline/through/route_log.gd")
const Syncer = preload("res://game/greyline/through/route_sync.gd")
var u: RefCounted


class JournalStore:
	extends RefCounted
	var record: SdkStorageRecord = SdkStorageRecord.new()
	var uncertain: bool
	var writes: int
	var resolutions: int

	func update(transform: Callable) -> SdkStorageResult:
		var value: Variant = transform.call(record)
		var reply: SdkStorageResult = SdkStorageResult.new()
		if value == null:
			reply.cancelled = true
			return reply
		record.value = value
		record.found = true
		writes += 1
		if uncertain:
			return SdkStorageResult.new({}, 503, SdkError.new("OUTCOME_UNKNOWN"))
		reply.record = record
		return reply

	func resolve_write() -> SdkStorageResult:
		resolutions += 1
		if uncertain:
			return SdkStorageResult.new({}, 503, SdkError.new("OUTCOME_UNKNOWN"))
		var reply: SdkStorageResult = SdkStorageResult.new()
		reply.record = record
		return reply


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if not u.out_dir.is_absolute_path():
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_codes()
	await u.enter_main(false)
	var game: Node = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	for tick in 1200:
		if not game.boot_loading():
			break
		await process_frame
	var profile: Node = game.settings
	profile.path = u.out_dir.path_join("phone.cfg")
	profile.load_settings()
	game.touch.force_visible = true
	var menu: Node = game.menus.v2_main_menu()
	var board: Control = menu.get_node("RouteLog")
	root.size = Vector2i(640, 360)
	await u.frames(25)
	u.check(menu.is_visible_in_tree() and board.profile == profile, "bound route book")
	await u.screenshot("station")
	await _tap(menu.get_node("LogButton"))
	u.check(board.is_visible_in_tree() and board.is_top(), "journal visible on top")
	if not board.visible:
		u.finish("ROUTE_EXCHANGE_RESULT")
		return
	var incoming: String = Book.encode(1, &"low")
	for ch: String in incoming:
		await _tap(board.get_node("%Digit" + ch))
	u.check(board._digits == incoming, "one digit per tap")
	await _tap(board.get_node("%Undo"))
	u.check(board._digits.length() == 6 and board.get_node("%Merge").disabled, "incomplete disabled")
	await _tap(board.get_node("%Digit" + incoming.right(1)))
	await _tap(board.get_node("%Merge"))
	u.check(profile.route_stamps == 1 and profile.furnace_first == &"low", "mobile received itinerary")
	u.check(menu.foundry_button.text.contains("Resume") and not menu.recommend_tag.visible, "menu updated immediately")
	u.check(not game.ticket.visible and game.field_chapter() == 0, "merge cannot enter or grant a chapter")
	profile.furnace_first = &""
	profile.route_stamps = 0
	profile.load_settings()
	u.check(profile.furnace_first == &"low" and profile.route_stamps == 1, "durable phone record")
	u.check(profile.merge_route("0010000") == ERR_INVALID_DATA and profile.route_stamps == 1, "bad input rejected")
	u.check(profile.merge_route(Book.encode(0, &"high")) == OK and profile.furnace_first == &"low", "no overwrite")
	await _cloud(profile)
	root.size = Vector2i(1280, 720)
	await u.frames(8)
	await _tap(board.get_node("%Back"))
	u.check(not board.visible and menu.is_top(), "close restores previous focus")
	await _tap(menu.get_node("LogButton"))
	await u.screenshot("record")
	for size: Vector2i in [Vector2i(640, 360), Vector2i(844, 390), Vector2i(1024, 768), Vector2i(1920, 1080)]:
		root.size = size
		await u.frames(6)
		var area: Rect2 = board.get_viewport_rect()
		var paper: Rect2 = board.get_node("Case").get_global_rect()
		u.check(absf(area.size.aspect() - 16.0 / 9.0) < 0.004, "16:9 landscape " + str(size))
		u.check(area.encloses(paper), "journal stays inside view " + str(size))
		for key: Button in board.get_node("%Pad").get_children():
			u.check(paper.encloses(key.get_global_rect()), "number pad visible")
	root.size = Vector2i(360, 640)
	await u.frames(10)
	u.check(game.touch.is_portrait(), "portrait still detectable")
	root.size = Vector2i(844, 390)
	await u.frames(10)
	var screen: Transform2D = root.get_screen_transform()
	print("WIDE_RETURN ", screen, " view=", root.get_visible_rect())
	u.check(absf(screen.x.length() - screen.y.length()) < 0.002, "equal X and Y scale after rotation")
	u.check(absf(screen.origin.x - 75.333) < 2.0, "wide rotation restores both side bars")
	root.size = Vector2i(640, 360)
	await u.frames(10)
	u.check(not game.touch.is_portrait(), "landscape restored")
	await _tap(board.get_node("%Back"))
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("ROUTE_EXCHANGE_RESULT")


func _tap(button: Button) -> void:
	for down: bool in [true, false]:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.index = 2
		event.pressed = down
		event.position = button.get_global_rect().get_center()
		root.push_input(event, true)
	await u.frames(3)


func _codes() -> void:
	var count: int = 0
	var good: bool = true
	for mask in 1024:
		if not Book.valid(mask):
			continue
		for i in 3:
			var code: String = Book.encode(mask, Book.WHEELS[i])
			good = good and code.length() == 7 and Book.decode(code) == mask * 3 + i
			for pos in 7:
				for digit in 10:
					if digit != code.substr(pos, 1).to_int():
						var typo: String = code.left(pos) + str(digit) + code.substr(pos + 1)
						good = good and Book.decode(typo) == -1
			count += 1
	u.check(count == 1296 and good, "all routes and single-digit errors")
	u.data["valid_codes"] = count
	u.data["typos"] = count * 63
	var marks: int = Book.finish(0, 1, {"damage_taken": 60}, false)
	marks = Book.finish(marks, 2, {"valve_order": "low,high"}, false)
	marks = Book.finish(marks, 2, {"valve_order": "high,low"}, false)
	marks = Book.finish(marks, 3, {"cart_disables": 0}, false)
	marks = Book.finish(marks, 4, {}, true)
	marks = Book.finish(marks, 4, {}, false)
	marks = Book.finish(marks, 5, {"core_route": "wing"}, false)
	u.check(marks == 1023, "five gold stamps")
	u.check(Book.finish(marks, 1, {"damage_taken": 200}, false) == marks, "weaker replay cannot erase gold")


func _cloud(profile: Node) -> void:
	var store: JournalStore = JournalStore.new()
	var sync: Syncer = Syncer.new()
	u.check(await sync.sync(profile, store) == OK, "first sync")
	var phone_path: String = profile.path
	profile.path = u.out_dir.path_join("computer.cfg")
	profile.load_settings()
	u.check(profile.route_stamps == 0 and profile.furnace_first == &"", "fresh second profile")
	profile.record_stop(4, {}, true)
	u.check(await sync.sync(profile, store) == OK, "merge independent desktop")
	u.check(profile.route_stamps == 65 and profile.furnace_first == &"low", "combined progress")
	profile.record_stop(2, {"valve_order": "low,high"}, false)
	profile.mark_furnace(&"")
	store.uncertain = true
	u.check(await sync.sync(profile, store) == ERR_BUSY, "unknown write never reported saved")
	var before: int = store.writes
	u.check(await sync.sync(profile, store) == ERR_BUSY and store.writes == before, "resolve before writing again")
	store.uncertain = false
	u.check(await sync.sync(profile, store) == OK and store.resolutions == 3, "same handle confirmed")
	profile.path = phone_path
	profile.load_settings()
	u.check(await sync.sync(profile, store) == OK and profile.route_stamps == 73, "desktop back to phone")
	var saved: int = profile.route_stamps
	store.record.value = {"version": 999, "code": "1000071"}
	u.check(await sync.sync(profile, store) == ERR_INVALID_DATA, "future record preserved")
	u.check(store.record.value.version == 999 and profile.route_stamps == saved, "no data loss")
