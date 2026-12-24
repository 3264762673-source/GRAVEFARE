extends "res://tests/induction/cg_reel.gd"
## Observe the unmodified running prologue. Never seek, drive, or replay Orders.
## Use --realtime. proof=quick exits in P01 and is not P15 evidence.

const REPLY: String = "res://audio/field_takes/reply.wav"
const ELLIE: String = "res://audio/rail_english/prologue/knockback.wav"
const ONSETS: Array[float] = [2.58, 3.59]

var voice: AudioStreamPlayer
var knock: AudioStreamPlayer
var instances: Dictionary = {}
var starts: Array[Dictionary] = []
var taps: Array[Dictionary] = []
var completed: int = 0
var previous: float = 0.0


func _run() -> void:
	u = Util.new(self)
	var proof: String = _arg("proof", "return")
	u.check(proof in ["quick", "skip", "return"], "Expected quick, skip or return")
	u.check(
			DisplayServer.get_name() != "headless" and not u.out_dir.is_empty(),
			"Rendered Studio check"
	)
	if u.failures.is_empty():
		await u.enter_main(false)
		game = u.game_root()
		game.settings.can_save = false
		while game.boot_loading():
			await process_frame
		await game.start_induction(1)
		player = game.player
		film = game.level.get_node("Orders")
		lens = film.get_node("Camera")
		voice = film.get_node("Dialogue")
		knock = film.get_node("Rail/Knock")
		film.finished.connect(_complete)
		u.check(film.active and film.index == 0 and paused, "Free prologue on the real game clock")
		u.check(knock.stream.resource_path == REPLY, "Original two-knock file")
		if u.failures.is_empty():
			await _observe(proof)
		_decode_reply()
		game.open_main_menu()
		await u.frames(4)
	u.finish("CG_TRACK_AUDIO_RESULT")


func _complete() -> void:
	completed += 1


func _observe(proof: String) -> void:
	var quick: bool = proof == "quick"
	var held: bool = false
	var skip_at: float = 0.95 if quick else 52.30
	var pause_at: float = 0.52 if quick else 51.85
	var skipped: bool = false
	while film.active:
		await RenderingServer.frame_post_draw
		if film.preparing or not film.active:
			continue
		var at: float = film.elapsed
		_start(knock, REPLY, 51.100, at)
		_start(voice, ELLIE, 51.210, at)
		if knock.playing and taps.size() < ONSETS.size():
			var position: float = knock.get_playback_position()
			if position >= ONSETS[taps.size()]:
				taps.append(
						{ "source_s": position, "observed_s": at, "onset_s": ONSETS[taps.size()] }
				)
		if at >= pause_at and not held:
			await _hold(quick)
			held = true
		if proof != "return" and not skipped and at >= skip_at:
			skipped = true
			for down: bool in [true, false]:
				var event: InputEventAction = InputEventAction.new()
				event.action = &"tutorial_skip"
				event.pressed = down
				root.push_input(event, true)
		previous = at
	await RenderingServer.frame_post_draw
	u.check(
			completed == 1 and not paused and not player.locked,
			"Single completion and input restored"
	)
	u.check(
			not game.desktop_input.blocked and root.get_camera_3d() == player.camera,
			"Game owns the eye"
	)
	u.check(not voice.playing and not knock.playing, "Dialogue and reply ended")
	u.check(held and skipped == (proof != "return"), "Expected real exit")
	if quick:
		u.check(starts.is_empty() and taps.is_empty(), "No early reply in P01")
	else:
		u.check(
				starts.size() == 2 and instances.size() == 2,
				"One reply playback and one child voice"
		)
		u.check(
				taps.size() == (2 if proof == "return" else 0),
				"Playback reached the expected taps"
		)
		if proof == "return":
			u.check(film.elapsed >= 63.8 - 0.00001, "Normal end without seeking or skipping")
	u.data.merge(
			{
				"proof": proof,
				"starts": starts,
				"crossings": taps,
				"finished": completed,
				"end_s": film.elapsed,
				"reply_sha256": FileAccess.get_sha256(REPLY),
				"voice_sha256": FileAccess.get_sha256(ELLIE),
			}
	)


func _start(audio: AudioStreamPlayer, path: String, anchor: float, at: float) -> void:
	if not audio.playing or audio.stream.resource_path != path:
		return
	var playback: AudioStreamPlayback = audio.get_stream_playback()
	if playback == null or instances.get(path) == playback:
		return
	instances[path] = playback
	starts.append(
			{
				"source": path,
				"before_s": previous,
				"observed_s": at,
				"anchor_s": anchor,
				"position_s": audio.get_playback_position(),
				"process_frame": Engine.get_process_frames(),
			}
	)
	u.check(
			previous <= anchor + 0.000001 and at >= anchor - 0.000001 and at - anchor < 0.07501,
			"Start on first eligible director update " + path
	)


func _hold(quick: bool) -> void:
	var button: Button = film.get_node("HudLayer/Film/Radio/Top/Auto")
	if button.get_parent().modulate.a < 0.5:
		_tap(button)
		await u.frames(4)
	var active: Array[AudioStreamPlayer] = [voice]
	if not quick:
		active.append(knock)
	var handles: Array[AudioStreamPlayback] = []
	for audio: AudioStreamPlayer in active:
		u.check(audio.playing, "Live before pause " + str(audio.name))
		if not audio.playing:
			return
		handles.append(audio.get_stream_playback())
	_tap(button)
	var held: float = film.elapsed
	var pose: Transform3D = lens.global_transform
	await u.frames(10)
	u.check(
			film.dialogue_held()
			and held == film.elapsed
			and pose.is_equal_approx(lens.global_transform),
			"Touch pauses the clock and camera"
	)
	for audio: AudioStreamPlayer in active:
		u.check(audio.stream_paused, "Paused " + str(audio.name))
	_tap(button)
	await u.frames(6)
	u.check(not film.dialogue_held() and film.elapsed > held, "Touch resumes the clock")
	for i: int in active.size():
		u.check(
				active[i].playing and active[i].get_stream_playback() == handles[i],
				"Resume original playback " + str(active[i].name)
		)
	u.data.merge({ "held_s": held, "resumed_s": film.elapsed })


func _decode_reply() -> void:
	# Decode separately after the event. This playback is never placed on a bus.
	var pcm: AudioStreamPlayback = knock.stream.instantiate_playback()
	var rate: float = AudioServer.get_mix_rate()
	pcm.start()
	var frames: PackedVector2Array = pcm.mix_audio(1.0, roundi(rate * knock.stream.get_length()))
	pcm.stop()
	var onsets: Array[float] = []
	var last: float = -1.0
	for i: int in frames.size():
		if absf(frames[i].x) > 0.04:
			var time: float = i / rate
			if time - last > 0.12:
				onsets.append(time)
			last = time
	u.data.merge({ "decoded_onsets_s": onsets, "mix_rate": rate })
	u.check(onsets.size() == 2, "Exactly two distinct audible transients")
	if onsets.size() == 2:
		for i: int in 2:
			u.check(absf(onsets[i] - ONSETS[i]) < 0.012, "Imported knock onset %d" % (i + 1))
