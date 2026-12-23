extends SceneTree
## Verify the actual playback resources, including intentional gaps. No map or save required.

const TAKES := "res://audio/field_takes/"
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _take(stream: AudioStream, event: String) -> void:
	_check(stream is AudioStreamWAV and stream.resource_path.begins_with(TAKES)
			and stream.get_length() > 0.0, event)


func _run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	var actor := Node3D.new()
	root.add_child(actor)
	actor.position = Vector3(2, 0, -4)
	for path: String in ["res://audio/AudioDirector.tscn", "res://audio/squad/SquadAudioDirector.tscn"]:
		var director: Node = load(path).instantiate()
		var squad := path.contains("/squad/")
		director.allow_dummy_driver = true
		if squad:
			director.menu_on_ready = false
		else:
			director.get_node("AmbienceSlot/EnemyVoices").allow_dummy_driver = true
		root.add_child(director)
		var live := 0
		var reserved := 0
		for cue: Resource in director.library.cues:
			for stream: AudioStream in cue.streams:
				_take(stream, cue.id)
			var player: Node = director.play_cue(cue.id, actor.position)
			if cue.streams.is_empty():
				reserved += 1
				_check(player == null, "Unexpected playback " + cue.id)
			else:
				live += 1
				_check(player != null and player.playing, "No player " + cue.id)
				if player != null:
					_take(player.stream, cue.id)
					player.stop()
		print("CATALOG ", path, " live=", live, " reserved=", reserved)
		_check(live == (89 if squad else 70) and reserved == (12 if squad else 17), "Review changed bindings")
		if squad:
			director._minigun_tick(actor, actor.position)
			_check(director.minigun_loops() == 0, "Spin state without a loop player")
			director._stop_minigun(actor.get_instance_id(), true)
			director._start_charge_loop(actor)
			_check(director._make_loop_player(&"daemon_spin_loop") == null, "No motor substitute")
		else:
			for key: StringName in director.field_takes:
				for take: AudioStream in director.field_takes[key]:
					_take(take, key)
					_check(take in director._cues[key].streams, "Diverging field take " + key)
			var enemies: Node = director.get_node("AmbienceSlot/EnemyVoices")
			for kind: StringName in enemies._families:
				for id: StringName in enemies._families[kind]:
					var voice: AudioStreamPlayer3D = enemies.play_for(actor, kind, id, true)
					_check(voice != null and voice.playing, str(kind, "/", id))
					if voice != null:
						_take(voice.stream, id)
					enemies.stop_all()
			enemies.start_bolt_loop(actor)
			_check(enemies._bolts.is_empty(), "No synthesized bolt loop")
		director.stop_all()
		await create_timer(0.15).timeout
		director.queue_free()
		await process_frame
		await process_frame
	actor.queue_free()
	camera.queue_free()
	await process_frame
	await create_timer(0.25).timeout
	print("CATALOG_FOLEY_RESULT checks=", checks, " failures=", failures)
	quit(int(failures > 0))
