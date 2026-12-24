extends SceneTree
## Deterministic framing checks against the same clock as the live prologue.
const Util = preload("res://tests/doom/check_util.gd")

func _initialize() -> void:
	_play.call_deferred()


func _play() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	if DisplayServer.get_name() == "headless":
		# Staged boot waits for frame_post_draw, unavailable in the dummy renderer.
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	game.touch.force_visible = false
	await game.start_induction(1)
	var film: Node = game.level.get_node("Orders")
	for frame in 600:
		if not film.preparing:
			break
		await process_frame
	u.check(not film.preparing, "opening lens restored")
	film.set_process(false)
	var lens: Camera3D = film.get_node("Camera")
	print("FRONT ", film._duration, " spawn ", game.player.camera.global_transform, " battle ", film._battle.global_transform)
	if "preview" in OS.get_cmdline_user_args():
		await _preview(film, u)
	for arg: String in OS.get_cmdline_user_args():
		if not arg.is_valid_float():
			continue
		film._sample_timeline(arg.to_float(), false)
		await u.frames(2)
		await u.screenshot("t" + arg)
		print("FRAME ", arg, " ", lens.global_position)
	film._sample_timeline(0.8, false)
	u.check(film._battle._casts.size() == 82 and film._battle._guards.size() == 14, "full squad and swarm")
	u.check(film._battle.get_node("Ward").visible and lens.global_position.y > film._battle.global_position.y+4.0, "wide shot shows Seven")
	u.check(lens.environment == film._battle.night, "night lighting isolated on film camera")
	var run_start: Vector3 = film._battle.get_node("Ward").position
	film._sample_timeline(4.28, false)
	var moving: Vector3 = film._battle.get_node("Ward").position
	u.check(run_start.z - moving.z > 6., "Seven closes distance while firing")
	u.check(film._battle.route(7.54).x - film._battle.route(10.02).x > 3., "helmet crosses firing lanes")
	u.check(film._battle.route(film._battle.HIT).is_zero_approx(), "strike mark preserved")
	var director: Node = game.get_node("AudioDirector")
	for key: StringName in director.field_takes:
		var takes: Array = director.field_takes[key]
		u.check(not takes.is_empty(), "field samples " + key)
		for stream: AudioStream in takes:
			u.check(stream.resource_path.begins_with("res://audio/field_takes/"), "catalog sample " + key)
	for key: StringName in [&"kill_confirm", &"kill_glitch", &"streak_10", &"blast_big"]:
		u.check(not director.field_takes.has(key) and director.play_cue(key) == null, "silent " + key)
	u.check(film._battle.get_node("Ward").visible and lens.fov == 61.0, "over shoulder")
	film._sample_timeline(5.54, false)
	u.check(not film._battle.get_node("Ward").visible and lens.fov == 72.0, "helmet cut")
	film._sample_timeline(0.8, false)
	var beach: Node3D = film._battle
	u.check(beach.to_local(lens.global_position).z < -10., "establish defenders from sea")
	u.check(beach.get_node("Port/Station").global_position.z < beach.global_position.z, "station inland")
	film._sample_timeline(6.6, false)
	u.check(lens.global_basis.z.dot(beach.global_basis.z) > 0.7, "fire out to sea")
	film._sample_timeline(59.1, false)
	u.check(lens.global_basis.z.dot(beach.global_basis.z) < -0.85, "turn inland")
	film._sample_timeline(0.8, false)
	var rank: Node3D = film._battle._casts[42]
	var mark := rank.transform
	_check_squad(film, u)
	film._sample_timeline(18.3, false)
	u.check(not rank.visible and not film._battle._plume.visible, "quiet after strike")
	for ally: String in ["Finn", "Bell", "Hayes", "Mason", "Price", "Reed"]:
		u.check(film._battle.get_node(ally).basis.y.z > 0.92, "down " + ally)
	u.check(film._battle.visible and not film._battle.get_node("Brute").visible, "wake at the beach")
	film._sample_timeline(0.8, false)
	u.check(rank.visible and rank.transform.is_equal_approx(mark), "restore advancing wing")
	film._sample_timeline(1.3, false)
	u.check(film._battle.get_node("Bell").basis.y.y > 0.99, "reverse seek")
	film._sample_timeline(film._duration - 0.001, false)
	u.check(lens.global_transform.is_equal_approx(game.player.camera.global_transform), "camera handoff")
	u.check(lens.environment == film._film_environment, "restore environment")
	u.check(beach._shells.size() == 4, "species material bank")
	var comms: AudioStreamPlayer = beach.get_node("Comms")
	var cockpit: Control = film.get_node("HudLayer/Film/Visor/FlightInstruments")
	u.check(not cockpit.visible and comms.bus == &"SFX", "cinematic glass releases and radio key uses the effects mix")
	film._sample_timeline(11.91,false)
	u.check(cockpit.visible and cockpit.cinematic, "helmet instruments on impact")
	for ally in ["Finn","Hayes"]:
		u.check(beach.get_node(ally).basis.y.y > .93, "standing on impact " + ally)
	film._sample_timeline(13.2,false)
	u.check(not cockpit.visible, "instruments black out")
	film._sample_timeline(15.15,false)
	u.check(cockpit.visible and cockpit.get_node("Hull")._alarm, "visor restarts in critical state")
	u.check(beach.FAILURES.size() == 6 and beach.FAILURES[5] < 29.4, "all six calls before report")
	u.check(not director.has_node("MusicSlot"), "no global score")
	var song_player: AudioStreamPlayer = game.level.get_node("FieldScore/CombatSong")
	u.check(not song_player.playing, "solo opening")
	var song := song_player.stream as AudioStreamOggVorbis
	u.check(song.resource_path == "res://audio/greyline_music/belfry.ogg", "chapter one exploration stem")
	u.check(song != null and song.loop and song.get_length() > 40.0, "full loop length")
	var opening: AudioStreamPlayer = game.level.get_node("FieldScore")
	var runtime: float = opening.call("_score_time", film._duration)
	u.check(absf(opening.stream.get_length()-runtime)<.015, "one continuous score through the camera handoff")
	for wall: float in [1.4, 4.94, 14.6, 17.0, 19.95, runtime]:
		var scene_time: float = beach.advance(0.0, wall)
		u.check(absf(float(opening.call("_score_time", scene_time))-wall)<.001, "music clock at %.2f" % wall)
	var sequence: Array = film._story.sequences[0]
	var finn_end: float = beach.WAKE + film._story.FINN_DELAY + sequence[3].stream.get_length()
	u.check(beach.FAILURES[5] - finn_end >= 5., "leave time for Finn to answer")
	u.check(beach.FAILURES.max()==beach.FAILURES[5] and beach.FAILURES[2]<beach.FAILURES[0], "asynchronous loss with Finn last")
	var visor: Control = cockpit.get_parent()
	u.check(beach.FAILURES.slice(0,5).max()+4.0 < beach.FAILURES[5], "Finn searches alone for four seconds")
	u.check(visor.SQUAD_OFF > visor.IDENTIFY and visor.INCOMING > beach.FAILURES[5]+3., "squad remains through incoming call")
	var report: float = beach.WAKE + sequence[3].duration
	u.check(report-beach.FAILURES[5] >= 4., "hold after the last disconnect")
	u.check(visor.INCOMING-(report+sequence[4].duration+.11+sequence[5].stream.get_length()) >= 3.5, "wait in vain for the depot")
	var start := report
	for i in 2:
		var row: Array = beach.PTT[i]
		var line_end: float = start+.11+sequence[4+i].stream.get_length()
		u.check(start+.11-row[0] >= .70 and row[1]-line_end >= .45, "hold key around speech %d" % i)
		u.check(row[2]-row[1] >= .75 and sequence[4+i].cue == &"", "listen before timeout %d" % i)
		start += sequence[4+i].duration
	film._sample_timeline(18.1, false)
	u.check(film._caption.modulate.a > 0.95, "caption follows the first audible Finn")
	for wait_time: float in [16.4,17.1,23.5,25.7,28.9,41.5,43.5]:
		film._sample_timeline(wait_time,false)
		u.check(is_zero_approx(film._caption.modulate.a), "clear subtitles in silence at %.1f" % wait_time)
	var sea: AudioStreamPlayer = beach.get_node("ShoreAir")
	var calls: AudioStreamPlayer = beach.get_node("PackCalls")
	u.check(sea.bus == &"Ambience" and calls.bus == &"Enemies", "independent shore routes")
	u.check(sea.stream.get_length() > 59.7 and calls.stream.get_length() < 12.2, "bed and contact window")
	beach.stop()
	film._sample_timeline(0.2, false)
	u.check(not sea.playing and not calls.playing, "silent frame")
	film._sample_timeline(0.2, true)
	u.check(sea.playing and calls.playing, "shore layers start together")
	film._pause_cues(true)
	u.check(sea.stream_paused and calls.stream_paused and comms.stream_paused, "pause all layers")
	film._pause_cues(false)
	u.check(not sea.stream_paused and not calls.stream_paused, "resume both layers")
	film._sample_timeline(13.83, true)
	u.check(not calls.playing and sea.playing, "pack silent after impact")
	u.check(comms.playing, "receiver active at wake")
	var credit: Label = film.get_node("HudLayer/Film/Caption/Index")
	var line: Label = film.get_node("HudLayer/Film/Caption/Line")
	film._sample_timeline(44.42,true)
	var incoming := credit.text
	var greeting := line.text
	var rows: int = film._radio._history.size()
	u.check(not film._radio._history.has(film._beat) and comms.playing, "caller withheld from log")
	film._sample_timeline(46.18,true)
	u.check(incoming != credit.text and greeting != line.text and not greeting.contains(line.text), "driver identified on second sentence")
	u.check(not comms.playing and film._radio._history.size()==rows+1, "history opens after pickup")
	film._sample_timeline(44.42,false)
	u.check(credit.text==incoming and line.text==greeting, "seek restores unknown caller")
	film._finish()
	u.check(not sea.playing and not calls.playing and not comms.playing, "stop on exit")
	u.check(song_player.playing and not opening.playing, "handoff to combat alone")
	var playback := song_player.get_stream_playback()
	film.checkpoint_restored.emit()
	await u.frames(3)
	u.check(song_player.get_stream_playback() == playback, "no repeat start")
	u.check(is_equal_approx(song_player.volume_db,-10.0), "steady gain")
	_check_belfry_radio(film, u)
	opening.stop_score()
	u.check(not song_player.playing, "score stops")
	film.checkpoint_restored.emit()
	u.check(song_player.playing, "checkpoint resumes score")
	game.open_main_menu()
	await u.frames(3)
	u.finish("SOUTH_BANK_RESULT")


func _check_squad(film: Node, u: RefCounted) -> void:
	var beach: Node3D = film._battle
	var finn: Node3D = beach.get_node("Finn")
	var rig: Skeleton3D = finn.get_node("Model/Armature/Skeleton3D")
	var head := rig.find_bone(&"Head")
	var armour := finn.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var original := armour.mesh.surface_get_material(0) as StandardMaterial3D
	var marked := armour.get_active_material(0) as StandardMaterial3D
	u.check(marked != original and marked.detail_mask != null and marked.detail_enabled, "paint is masked")
	u.check(marked.albedo_color == original.albedo_color and marked.albedo_texture == original.albedo_texture
			and marked.emission_enabled == original.emission_enabled, "original armour preserved")
	film._sample_timeline(6.48, false)
	var first := finn.position
	film._sample_timeline(7.86, false)
	var standing := rig.get_bone_global_pose(head)
	u.check(finn.position.distance_to(first) > 1.0, "Finn crosses the breach")
	film._sample_timeline(8.44, false)
	u.check(rig.get_bone_global_pose(head).origin.y < standing.origin.y-20.0, "Finn ducks before the last pivot")
	for side in 2:
		var wrist := rig.find_bone(&"RightHand" if side == 0 else &"LeftHand")
		var grip: Node3D = beach.get_node("Rifle/Grip" if side == 0 else "Rifle/Support")
		var gap := grip.global_position.distance_to(rig.to_global(rig.get_bone_global_pose(wrist).origin))
		u.check(gap < 0.005, "wrist stays on rifle " + str(side))
	film._sample_timeline(7.86, false)
	u.check(standing.is_equal_approx(rig.get_bone_global_pose(head)), "head pose after reverse seek")


func _preview(film: Node, u: RefCounted) -> void:
	# Stream raw frames directly to the encoder. No on-disk frame sequence.
	var dest: String = u.out_dir.path_join("take.mp4")
	var skip: Button = film.get_node("HudLayer/Film/Skip")
	skip.hide()
	var dim := root.get_texture().get_image().get_size()
	var cmd := PackedStringArray(["-hide_banner","-loglevel","error","-y","-f","rawvideo",
		"-pix_fmt","rgb24","-s","%dx%d" % [dim.x,dim.y],"-r","24","-i","pipe:0",
		"-an","-vcodec","libx264","-threads","4","-preset","veryfast","-crf","17","-pix_fmt","yuv420p",dest])
	var pipe := OS.execute_with_pipe("ffmpeg.exe",cmd)
	u.check(pipe.has("stdio"),"preview encoder")
	if pipe.has("stdio"):
		var wire: FileAccess = pipe.stdio
		for step in ceili(film._duration * 24):
			film._sample_timeline(step / 24.0, false)
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			frame.convert(Image.FORMAT_RGB8)
			if not wire.store_buffer(frame.get_data()):
				u.check(false, "write frame " + str(step))
				break
		wire.close()
		while OS.is_process_running(pipe.pid):
			await process_frame
		u.check(FileAccess.file_exists(dest),"preview output")
	skip.show()

func _check_belfry_radio(film: Node, u: RefCounted) -> void:
	var channel: Node = film.transmission
	var voice: AudioStreamPlayer = film.get_node("Dialogue")
	for key: String in ["field.winch", "field.signal_lost"]:
		channel.message(key, 2.8)
		for frame in 4:
			channel.tick(0.05, true, 0.0)
		u.check(not voice.playing, key + " switch before voice")
		for frame in 4:
			channel.tick(0.05, true, 0.0)
		u.check(voice.playing and voice.stream.resource_path.ends_with("/" + key + ".wav"), key + " prompt")
		u.check(channel._duration > voice.stream.get_length() + .48, key + " full tail")
		channel.tick(.05, false, 0.0)
		u.check(voice.stream_paused, key + " pause")
		channel.clear_call()
		u.check(not voice.playing and not voice.stream_paused, key + " cancel")
