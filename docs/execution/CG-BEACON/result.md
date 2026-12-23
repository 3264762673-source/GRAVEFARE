# CG-BEACON • Belfry departure • B04–B08

Base 9ed16847, Godot 4.7.2, gl_compatibility. Implementation and effects methods on the work card. The later B07 instruction permits one local clapper strike on the original casting and one anti-click derivative of the specified first-party WAV. Character-only animation tooling is inapplicable to rigid mesh articulation. No external assets, new lights, changes to rules, checkpoints, pacing, control, or the underlying mission and bell scripts.

## Approach and recovery

- The bridge pilot at B04 saw the winch's used lamp and no railway signal. At B07 the mission entered bell with the relay at 1 and the bell swinging. The old Toll source was null. These are separate controls. Keep the original switch feedback. The new indicator is a two-aspect window in the existing yard lamp on AbutmentSouth_318 at (31.8,1.60,27.2). It faces both banks and the west gallery. Upper red precedes clearance. Lower green remains after clearance. A small rippled reflection runs out across the horizontal raised tread, without any train mesh or extra light. The embedded vertex coating and the project's mipmapped v2_iron_roughness texture are read by local shader materials. Stable emissive glass remains available on low quality. Only transient glints depend on quality and flash settings.
- The only driver is a phase change after the existing mission rings the bell. No external clock decides the release. Only a fresh swing initiates an impulse. Returning visibility and checkpoints recover steady state. The effect does not start the train, change an objective, or move the view.
- Local art and technical scratch belongs to tmp/cg-beacon-v001. Engine checks use cg-beacon-v001 and private profiles. No stage publishes an independent movie. The integrated review stays with the lead. An AST preview on the isolated worktree was refused because the host is bound to the main root. All edits remain inside this worktree.

## Adopted effect

The only scene hookup is [FieldBelfry](../../../game/induction/FieldBelfry.tscn). The [editable component](../../../effects/cg_belfry/Departure.tscn) uses the original Lamp.res and Runoff.res. Its [driver](../../../effects/cg_belfry/departure.gd) observes Mission.phase_changed. The old D54BelfryMission._update_hold requires full progress, all waves reached and no remaining hold actors before _ring_bell. Its toll() still starts the original Swing. Its initial empty Toll stream prevents premature audio. The existing mission sets bell_rung and enters bell. Only the rising edge with an active swing starts the relative stroke. A regular bridge load, a relay restore and a later visibility change all take the steady state. The existing Toll player is bound at the first physical impact and released on finish, hiding, interruption or exit. It uses the existing SFX bus and the scene's pausable mode. There is no additional emitter. The inherited casting, which already runs in always-process mode, can move while paused. The new local stroke, audio and trail pause with play.

The 0.546 m foot of the lantern rests on the original 0.564 m cap. A single fixed cage carries two light positions. [Glass](../../../effects/cg_belfry/lantern.gdshader) reads the original UV finish and metal vertex colors. The existing 3D wear texture remains compressed with mipmaps, compress/mode 2, uastc_level 0 and detect_3d/compress_to 0. It already served the yard. The same 174,828 byte imported S3TC resource is shared. There are two single-surface draws at most, one cut-off range per mesh, no new physics, no audio bus in the shipping game, no screen copy, GI or shadow submission. A dedicated AABB bounds all displaced vertices. The [wash](../../../effects/cg_belfry/wash.gdshader) is a small translucent mesh 6 mm above the flat deck. It is enabled only after the raised bridge settles. Its character comes from the existing rippled substrate and the viewer's eye vector. A fading warm crossing rolls out to the west. The original FieldQuality shell keeps emissive navigation on all tiers and limits scenic lights. The driver reads EffectsDirector and GameSettings on the active passage, reducing its glint at medium, dropping it at low or zero flash, and never restarting a previously dimmed pulse. The steady aspect remains legible under these reductions.

## Review

[Check receipts and measurements](receipts.json) cover native Godot 4.7.2, OpenGL 4.1 Compatibility on Apple M2. The original [free route](../../../tests/seven/cg_free_route.gd) remains unchanged. [Signal checks](../../../tests/seven/cg_signal.gd) observe the same pilot. [Contact checks](../../../tests/seven/cg_bell_contact.gd) measure the sphere against all 4,788 actual triangles of Casting.res in common Swing space. This removes the shared 0.88 vertical scale from the contact equation. The shell hash matches the supplied B07 geometry.

| Independent run | Check result | Conditions |
| --- | --- | --- |
| [Normal](normal/result.json) | CG_FREE_ROUTE_RESULT checks=145 failures=0 | High, default flash, full menu entry, intro skipped, real attacks and transit into Foundry |
| [Reduced](low/result.json) | CG_FREE_ROUTE_RESULT checks=122 failures=0 | Low, flash 0, no extra viewports, same route |
| [Restore and restart](restore/result.json) | CG_FREE_ROUTE_RESULT checks=44 failures=0 | No rendering. Actual checkpoints reached first, then GameRoot.continue_from_checkpoint() and restart_level() in a fresh check profile |
| [Close listening probe](near/result.json) | CG_NEAR_RESULT, ok true | Independent two-source comparison under the bell, no player control or staged gameplay |
| Final scripts | 1,844 scripts, failed 0 | All three added scripts formatted and linted. Static code API coverage remains incomplete because webrtc_native has no API documentation |

Both rendered routes produced CG_SIGNAL_RESULT contacts=1 samples=2551 failures=0 and one measured audio onset. Each used 640 × 360, fixed 30 fps, English dialogue and the actual player camera. Both had zero engine errors, exit diagnostics, stale imports, failed imports or project changes. Measured check times were 55.73 s and 51.50 s. These scripted times include test overhead. The normal capture also rendered three short auxiliary views in its private check only. Aggregate draw counts in result.json therefore cannot be compared directly as a performance benchmark. No second camera or diagnostic bus is present in the shipping scene.

- [B04](normal/winch_red.png), draw 758. The switched winch's own green indicator and the train's upper red lamp are both visible. The latter remains red during the bridge lift, [the return](normal/approach_red.png) and [signal loss](normal/B06_field.signal_lost.png). No bell playback or warm crossing occurred before clearance.
- [Last stop frame](normal/before.png) and [first release](normal/green.png) are adjacent views with the original reticle and objective. The stock mission begins bell on draw 1871. The camera remains under player control. [Contact](normal/contact.png) follows on 1879. The same player keeps covering the south side during [the retreat of the light](normal/cross.png), [the return to the bridge](normal/tail.png) and [B08](normal/gone.png). The warm pass ends at 3.28 seconds and is already off on draw 1969. At B08 the tower sound can still decay. No on-screen train was added.
- See [low B04](low/winch_red.png), [reverse approach](low/approach_red.png), [low before](low/before.png), [low green](low/green.png) and [low contact](low/contact.png). The two transient gains were 1 and 0. B04 contained 46 and 41 red pixels with no green in the train lamp window. At the held frame the window had 80 and 82 red pixels. After release it had 67 and 66 green pixels and no red. The active centroid moved down 10.32 and 9.93 pixels. The normal release lamp peaked at 187.1 and the muted one at 183.3 on a 0–255 weighted RGB scale. The deck marker peaked at 210.9 and 213.3. The objective reached 247.0 on both at contact. The glass sits to the left of the reticle without obstructing it.
- Pixel method used the decoded PNGs. Inclusive windows are x=173..185, y=127..141 at the winch and x=274..286, y=125..145 on the held sightline. Count red when R > 125 and R exceeds both other channels by more than 52. Count green when G > 125 and G exceeds both other channels by more than 42. Use the mean row of the matching pixels. Brightness is 0.2126R + 0.7152G + 0.0722B. Deck and objective windows are 307..333 × 223..233 and 313..335 × 98..122. These are shot-specific observations.
- Separate fixed close-ups share the game's real geometry. [Upper red](normal/held_red_lens.png) and [lower green](normal/green_lens.png) show the bronze separator. The [red reflection](normal/held_red_deck.png), [green return](normal/contact_deck.png), [passing glint](normal/cross_deck.png) and [fading return](normal/tail_deck.png) stay on the wet plate. In the last auxiliary view the player's weapon enters the top of frame. This is expected in shared space. The corresponding first-person shot is [here](normal/tail.png). The main camera looks away from the bell. These close-ups are checks, never replacements for player footage.
- The original hinge is the top of the 3.267 m rod at local y = −0.5865 m. The ball rests at y = −3.83 m, radius 0.343 m. The measured resting gap is 1.41164 m. The first tangent is at ±26.579266 degrees. The [approach](normal/lead_swing.png) at draw 1878 has a 0.20693 m gap. At [draw 1879](normal/contact_swing.png) the clapper reaches −26.579261° relative to the casting at +12.460912°. The remaining shell gap was positive 0.000000497 m with pin drift below 0.00000025 m. At [1884](normal/recoil_swing.png) the gap is already 0.72802 m. The damping envelope never returns to contact. The original supports remain visible in front of part of the arc.
- The isolated restore run checked bridge red, pressed winch retained, relay green, no repeated warm pass or strike, holding through pause, release from pause, hiding and restoring while sounding, restart red and fresh material identity. The through runs separately verified level removal, no surviving emitter and no signal in the next chapter. No death screen was forged or required for the direct restore-method checks. No owner save, entitlement or shader defaults outside the chapter changed.

## Sound evidence

The archived 44.1 kHz mono PCM16 [input](../../../game/d54/m1_belfry/audio/bell_toll.wav) has SHA-256 8e6b00e12be6bfc22bc2554199f68d602483e1cbaf36d0723ea4e941ebe49689. The primary team matched all 211,680 samples to the [existing project generator](../../../game/d54/m1_belfry/source/gen_bell_toll.py). The archived take starts at 22,936 and failed the nonzero-edge test. Only the first 132 samples were tapered as round(source[i] × sin(πi / 264)), i = 0..131. All samples starting at 132 are byte-identical. The approved [derived WAV](../../../effects/cg_belfry/first_strike.wav) has SHA-256 28ce0ec766ec3f66c0ca330b6d34af5c752e6573c2a6f0b5f6702b1c84fafdd2, 4.8 seconds, zero at both edges, first absolute level over 0.1 at sample 41 and maximum 22,778 within the first 1/30 second. Godot import keeps the original nonlooping mode 2 compression, yielding 86,059 bytes locally. The old WAV remains unchanged.

The official one-shot check passed 1/1 with a musical tail advisory at −25 dBFS. Analysis reported −3.16 dBFS peak, −15.99 dBFS RMS, DC −0.00007, zero clipped samples. These checks cover technical properties. This project-owned take was supplied directly, without a provider or acquisition batch. The installed asset handoff command expects audio batch evidence. No matching audio handoff or single-item record exists for this legacy WAV. No provider receipt, catalogue request or formal batch approval was fabricated. The analyzer's standalone listening and runtime fields remain not_run. The actual listening and route observations here belong to these exact files and builds.

At the message event, the existing Toll player intentionally reads empty. At the measured contact on draw 1879 the stream is present, playing on SFX once at −7.5 dB and unit size 7.2 m. The original rear stream starts at draw 1880. [The Master capture](normal/live.wav) was auditioned. It includes the low resonant toll under the first sentence, a pause and the clear second sentence. No repeat on rebound. The captured peak was −4.136 dBFS. The Voice bus reached −8.46 dB for rear. In the [two-source close mix](near/near.wav) the 3.88 m listener heard the sustained bronze tone, both intelligible lines and the decay. SFX peak was −12.484 dB, Voice −6.283 dB and Master −2.164 dBFS. It used the actual SFX trim, Voice bus settings, original rear WAV and the same derived impact. Captured buffers were auditioned via a 24 kHz mono monitoring feed. Archived WAVs retain the stereo 44.1 kHz capture. The Dummy driver runs on its own mixer clock. The fixed-step gameplay capture is useful for overlap and audibility, not delivery synchronization. The contact event and voice start figures above are real frame observations. The two-source real-time offset was 34.603 ms.

## Reproduction

From this worktree with the supplied WebRTC bundle and Studio CLI, use a fresh isolated engine check per invocation. The audio checker and code commands are read-only on shipped files.

```sh
bash tools/install_webrtc_native.sh
engine-cli check import --project . --timeout 240
engine-cli check scripts --project . --timeout 240
engine-cli code check --project . --file tests/seven/cg_signal.gd --file tests/seven/cg_bell_contact.gd --file effects/cg_belfry/departure.gd --json
python3 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-asset-production/0.22.4/scripts/audio/process.py check effects/cg_belfry --json
python3 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-asset-production/0.22.4/scripts/audio/audio_cli.py analyze effects/cg_belfry/first_strike.wav
engine-cli check run --project . --resolution 640x360 --fps 30 --label cg-beacon-v001 --timeout 260 --script tests/seven/cg_signal.gd -- --language=en --v2-seed=54 station_seed=5401 seed=5402 route=through exit=listen post=bridge shots=on film_audio=on mix=on
engine-cli check run --project . --resolution 640x360 --fps 30 --label cg-beacon-v001 --timeout 260 --script tests/seven/cg_signal.gd -- --language=en --v2-seed=54 station_seed=5401 seed=5402 route=through exit=listen post=bridge shots=on flash=off film_audio=on
engine-cli check run --project . --headless --resolution 640x360 --fps 30 --label cg-beacon-v001 --timeout 260 --script tests/seven/cg_signal.gd -- --language=en --v2-seed=54 station_seed=5401 seed=5402 route=through exit=listen post=bridge restore=on restart=on
```

## Attempts and coverage

Draft 82724d89 had one strike after 0.466667 s. The first Master audition left the low note too close to the voice. The first low-tier run was marked as project changed during parallel scratch work. That run is historical. One authorized local repair brought the stroke to 0.300 s and raised the existing player from −11.5 to −7.5 dB. It also refined the outer tangent from a 0.046 mm overlap to a positive submicrometre gap. Both rendered settings and restoration passed on frozen code. The early one-off shape probe printed a marker but omitted the required machine result. It was replaced. Early restore tests counted a paused contact twice, missed an onset counter, then expected a green report after red restart. These were test defects and were corrected against measured transitions. The first standalone distance probe leaked an unmounted rendering instance. A second failed to resolve prefixed scene paths. The final probe reads the saved properties without mounting the map, checks exact buses, gains and distance, and exited cleanly. Failed checks remain listed in receipts.json.

This is one in-game local effect with no independent purchase flow or movie. In-game PC rendering, fixed-step play and headless mechanical and sound checks are covered locally. Web, mobile, thermal performance, a hosted build, real speaker SPL, final stereo mastering and external sign-off were not tested. The lead owns integrated replay and final delivery.

<details>
<summary>Close-listening probe reproduced with an isolated real-time check</summary>

Place the following temporary script under the card's own ignored scratch path tmp/cg-beacon-v001/near.gd. Run engine-cli check run --project . --headless --realtime --label cg-beacon-v001 --timeout 90 --script tmp/cg-beacon-v001/near.gd.

```gdscript
extends SceneTree
## Two-source listening probe. The player camera and state are never loaded.
## Use the authored FieldBelfry fixture and a conservative close listener.

func _initialize() -> void:
	_run.call_deferred()


func apply_properties(resource_path: String, path: String, player: Node, properties: Array) -> void:
	var scene: PackedScene = load(resource_path)
	var state := scene.get_state()
	for index: int in state.get_node_count():
		if str(state.get_node_path(index)).trim_prefix("./") != path:
			continue
		for prop: int in state.get_node_property_count(index):
			var name: StringName = state.get_node_property_name(index, prop)
			if name in properties:
				player.set(name, state.get_node_property_value(index,prop))
		return
	push_error("Missing authored node "+path)


func _run() -> void:
	var base: String = "res://game/d54/m1_belfry/D54Belfry.tscn"
	var field: String = "res://game/induction/FieldBelfry.tscn"
	var source := Node3D.new()
	var toll := AudioStreamPlayer3D.new()
	var actor := AudioStreamPlayer.new()
	apply_properties(field, "Belfry/Bell", source, [&"position"])
	var props := [&"position",&"unit_size",&"max_distance",&"bus",&"volume_db",&"process_mode"]
	apply_properties(base, "Belfry/Bell/Toll", toll, props)
	apply_properties(field, "Belfry/Bell/Toll", toll, props)
	apply_properties("res://game/induction/FieldChannel.tscn","Dialogue",actor,props)
	toll.position+=source.position
	source.free()
	toll.stream=load("res://effects/cg_belfry/first_strike.wav")
	actor.stream=load("res://audio/rail_english/rear.wav")
	var stage := Node3D.new()
	root.add_child(stage)
	var listener := Camera3D.new()
	listener.position = Vector3(30,1.65,8)
	stage.add_child(listener)
	listener.current = true
	stage.add_child(toll)
	stage.add_child(actor)
	await create_timer(0.6).timeout
	await process_frame
	var mixed := AudioEffectCapture.new()
	mixed.buffer_length = 8.0
	AudioServer.add_bus_effect(0,mixed)
	var data := {"distance_m":listener.global_position.distance_to(toll.global_position),"toll":toll.stream.resource_path,"volume":toll.volume_db,"bus":toll.bus,"voice":actor.stream.resource_path,"voice_db":actor.volume_db,"voice_bus":actor.bus,"driver":AudioServer.get_driver_name()}
	var start: int = Time.get_ticks_usec()
	toll.play()
	while Time.get_ticks_usec() - start < 33333:
		await process_frame
	actor.play()
	data["voice_offset_ms"] = (Time.get_ticks_usec()-start)*0.001
	var bell_db: float = -200.0
	var voice_db: float = -200.0
	while mixed.get_frames_available() < 230000 and Time.get_ticks_usec() - start < 8000000:
		await physics_frame
		bell_db = maxf(bell_db,AudioServer.get_bus_peak_volume_left_db(AudioServer.get_bus_index("SFX"),0))
		voice_db = maxf(voice_db,AudioServer.get_bus_peak_volume_left_db(AudioServer.get_bus_index("Voice"),0))
	data["SFX_db"] = bell_db
	data["Voice_db"] = voice_db
	data["finished"] = not toll.playing and not actor.playing
	var n: int = mixed.get_frames_available()
	var pcm := PackedInt32Array()
	pcm.resize(n)
	var i: int = 0
	var peak: float = 0.0
	for p: Vector2 in mixed.get_buffer(n):
		peak=maxf(peak,maxf(absf(p.x),absf(p.y)))
		pcm[i]=(int(clampf(p.x,-1.0,1.0)*32767.0)&65535)|(int(clampf(p.y,-1.0,1.0)*32767.0)<<16)
		i+=1
	var clip := AudioStreamWAV.new()
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate=int(AudioServer.get_mix_rate())
	clip.stereo=true
	clip.data=pcm.to_byte_array()
	var output: String = OS.get_environment("CHECK_OUT")
	var saved: Error = clip.save_to_wav(output.path_join("near.wav"))
	data["peak"] = peak
	data["master_db"] = linear_to_db(peak) if peak>0.0 else -200.0
	data["frames"] = n
	var passed: bool = is_equal_approx(data.distance_m,3.88) and data.toll.ends_with("first_strike.wav") and data.volume == -7.5 and data.bus == &"SFX" and data.voice_db == -1.0 and data.voice_bus == &"Voice" and data.finished and n > 211680 and peak < 1.0 and bell_db > -70.0 and voice_db > -70.0 and saved == OK
	AudioServer.remove_bus_effect(0,AudioServer.get_bus_effect_count(0)-1)
	var f: FileAccess = FileAccess.open(output.path_join("result.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok":passed,"data":data}))
	f.close()
	print("CG_NEAR_RESULT ",data)
	stage.free()
	await process_frame
	await process_frame
	await process_frame
	quit(0 if passed else 1)
```

</details>
