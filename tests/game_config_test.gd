extends SceneTree

var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(label)

func _run() -> void:
	await process_frame
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json"))
	var definition := GameConfigDefinition.from_wire(manifest.game_config)
	# The published game's manifest uses a five-second checkpoint cadence.
	check(definition != null and definition.defaults().checkpoint_interval_seconds == 5,
		"Keep the game's existing five-second checkpoint interval")
	check(manifest.storage.client_access == {"greyline.itinerary": "write"},
		"Only the personal itinerary has client write access")
	check(manifest.game.default_language == "en" and manifest.game.supported_languages.has("en"),
		"The default release includes English")
	var platform := root.get_node("Platform")
	var entry: Node = platform.create_session_entry({})
	root.add_child(entry)
	check(entry.get_child_count() == 0,
		"Default managed session entry leaves configuration UI to the platform host")
	check(not platform.game_config.state().can_edit,
		"An unauthenticated session has no configuration edit authority")
	entry.queue_free()
	var scope := Node.new()
	root.add_child(scope)
	var parameters := GameParameters.watch(scope)
	var observed: Array[GameConfigSnapshot] = []
	parameters.changed.connect(func(snapshot: GameConfigSnapshot) -> void: observed.append(snapshot))
	var published := GameConfigSnapshot.from_wire({"contract_version": definition.contract_version, "revision": "7", "values": definition.defaults()}, definition)
	platform.game_config.values_changed.emit(published)
	check(observed.size() == 1 and observed[0] != published, "Game-facing parameter events detach the SDK-owned snapshot")
	observed[0].values.session_title = "Game mutation"
	check(published.values.session_title == definition.defaults().session_title, "Mutating a game view cannot change SDK parameters")
	var fallback := {"speed": 2}
	var detached: Dictionary = parameters.get_value("missing", fallback)
	detached.speed = 10
	check(fallback.speed == 2, "Mutable getter values and defaults are detached")
	scope.queue_free()
	await process_frame
	platform.game_config.values_changed.emit(published)
	parameters.close()
	check(observed.size() == 1 and parameters._source == null, "Host retirement releases the subscription and ignores later updates")
	detached = parameters.get_value("missing", fallback)
	detached.speed = 11
	check(fallback.speed == 2, "A retired or absent parameter view also detaches mutable defaults")
	var host := SessionServer.new()
	for issue: Array in [["GAME_CONFIG_DISABLED",404,true],["GAME_CONFIG_DISABLED",500,false],["HTTP_NOT_FOUND",404,false],["GAME_CONFIG_FORBIDDEN",403,false]]:
		var reader := GameConfigReader.new()
		root.add_child(reader)
		var calls: Array[String] = []
		reader.configure(func(kind: String, _payload: Dictionary) -> SdkDataResult:
			calls.append(kind)
			return SdkDataResult.failure(str(issue[0]), "Fixture response", int(issue[1])))
		var result: SdkResult = await host._start_parameters(reader)
		check(result.ok == bool(issue[2]), "Only explicit absence permits normal session startup")
		await process_frame
		check(calls == ["get"] and reader.snapshot() == null, "Absence/failure starts no Watch or receipt")
		reader.queue_free()
	host.free()
	await process_frame
	print("SESSION_GAME_CONFIG_RESULT failures=%d checks=%d" % [failures, checks])
	quit(1 if failures else 0)
