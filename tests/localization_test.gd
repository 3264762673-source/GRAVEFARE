extends SceneTree

var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _run() -> void:
	var original_locale := TranslationServer.get_locale()
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var hud: Control = scene._hud
	hud.show_status("ready", true)
	hud.show_count(2)
	hud.show_progress("loaded", 3)
	hud.show_sync_health("HEALTHY", null)
	var member := SessionMember.new()
	member.display_name = "Alice [b]{name}"
	hud.member_joined(member)
	var blank := SessionMember.new()
	hud.member_left(blank)
	# Test-only launch-language injection follows the SDK's own lifecycle fixture.
	# Production game code only consumes the public language and change signal.
	for language: String in ["en", "zh", "id", "fr", "es"]:
		i18n._receive_language(language)
		await process_frame
		var expected: Array = {
			"en": ["Join", "Ready", "Online in this session: 2", "Alice [b]{name} joined", "Player left", "Loaded"],
			"zh": ["加入", "就绪", "当前在线人数：2", "Alice [b]{name} 加入了游戏", "玩家 离开了游戏", "已加载"],
			"id": ["Gabung", "Siap", "Pemain online dalam sesi ini: 2", "Alice [b]{name} bergabung", "Pemain keluar", "Selesai dimuat"],
			"fr": ["Rejoindre", "Prêt", "En ligne dans cette session : 2", "Alice [b]{name} a rejoint la session", "Joueur a quitté la session", "Chargée"],
			"es": ["Unirse", "Listo", "En línea en esta sesión: 2", "Alice [b]{name} se ha unido", "Jugador ha salido", "Cargado"],
		}[language]
		check(hud._join.text == expected[0] and hud._status.text == expected[1], language + " buttons and status refresh")
		check(hud._count.text == expected[2], language + " count survives late language changes")
		check(hud._board.text.contains(expected[3]) and hud._board.text.contains(expected[4]), language + " notices rerender without translating/interpolating player names")
		check(hud._progress.text.contains(expected[5]) and hud._progress.text.contains("3"), language + " progress is preserved")
		check(hud._join.disabled and not hud._leave.disabled, language + " switching does not change readiness")
		check(TranslationServer.get_locale() == original_locale, language + " engine locale untouched")
		check(i18n.language() == language and GameText.language() == language, language + " SDK controls game text")
		for count in [0, 1, 2, 50]:
			hud.show_count(count)
			check(hud._count.text.ends_with(str(count)) and not hud._count.text.contains("{count}"), language + " count formatted")
		hud.show_count(2)
	# Cover every progress state and retain it across late language changes.
	var progress_labels := {
		"offline": ["Offline", "Hors ligne", "Sin conexión"],
		"loading": ["Loading", "Chargement", "Cargando"],
		"loaded": ["Loaded", "Chargée", "Cargado"],
		"saved": ["Saved", "Enregistrée", "Guardado"],
		"unknown": ["Save unconfirmed", "Enregistrement non confirmé", "Guardado sin confirmar"],
		"local": ["Local only", "Locale uniquement", "Solo local"],
		"unavailable": ["Unavailable", "Indisponible", "No disponible"],
		"future_status": ["Unavailable", "Indisponible", "No disponible"],
	}
	var progress_formats := ["Progress: %s | Visits: 3", "Progression : %s | Visites : 3", "Progreso: %s | Visitas: 3"]
	var languages := ["en", "fr", "es"]
	for status: String in progress_labels:
		for index in languages.size():
			i18n._receive_language(languages[index])
			# Exercise the same public signal wiring as a checkpoint update.
			scene._storage.progress_changed.emit(status, 3)
			check(hud._progress.text == progress_formats[index] % progress_labels[status][index], languages[index] + " progress signal: " + status)
			var next := (index + 1) % languages.size()
			i18n._receive_language(languages[next])
			check(hud._progress.text == progress_formats[next] % progress_labels[status][next], languages[next] + " retained progress: " + status)
	hud.show_failure("TIMEOUT", true)
	i18n._receive_language("fr")
	check(hud._status.text == "Échec de connexion (TIMEOUT). Réessayez.", "error code survives language change")
	i18n._receive_language("es")
	check(hud._status.text == "Error de conexión (TIMEOUT). Inténtalo de nuevo.", "error summary translated")
	hud._configured_title = "Owner's original title"
	i18n._receive_language("en")
	check(hud._title.text == "Owner's original title", "owner content stays unchanged")
	i18n._receive_language("fil")
	check(hud._join.text == "Join" and hud._status.text.contains("Connection failed"), "untranslated language falls back to English")
	hud.clear_notices()
	check(hud._notices.is_empty() and not hud._board.text.contains("Alice"), "notice clear remains effective")
	scene.queue_free()
	await process_frame
	i18n._receive_language("fr")
	print("TEMPLATE_I18N_RESULT checks=%d failures=%d" % [checks, failures])
	var output := OS.get_environment("CHECK_OUT")
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": failures == 0, "checks": checks, "failures": failures}))
		file.close()
	quit(0 if failures == 0 else 1)
