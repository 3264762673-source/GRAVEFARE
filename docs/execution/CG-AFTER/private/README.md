# Last Seat · internal previsualization, contains the ending

Open [the private picture](LastSeat.mp4) with optional [English](LastSeat.en.srt) or [Chinese](LastSeat.zh.srt) captions. Review it only after the main cut. The picture is a newly rendered, continuous 501-frame performance of the existing, corrected actor. The versioned [10-bit silent master](v002/master/LastSeat_offline_v002_clean.mp4), [camera with timecode](v002/review/LastSeat_offline_v002_timecode.mp4), [warm window light](v002/review/LastSeat_offline_v002_poses.png) and [beat transitions](v002/review/LastSeat_offline_v002_boundaries.png) are derived from this capture. No existing project shot or script was changed.

## Picture

The first open hand is the one attached to the right shoulder. The ticket stays on the other side. At 1.20 s the cushion takes the load. The head reaches its low point one sample before the deepest compression, the pack one after. Seat depth goes from 23 mm to 16 mm by 1.70 s. The raised fingers close in succession. Support on the knee resumes at 3.40 s. Peak measured knuckle clearance while supported is 0.0399 mm, maximum boot drift 0.00063 mm. One nod bottoms at frame 277. Hard morning light passes over the upper arm and brow. The light does not reverse the direction of his glance.

The fixed version is 5705f1a3. Use [bench measurements](../qc/seating.json), [render notes](../qc/capture.json), [native frame hashes](v002/qc/LastSeat_offline_v002/frames.csv) and [shot report](v002/qc/LastSeat_offline_v002/manifest.json). The 497 PNG images from an interrupted first attempt were used solely to compare decoded RGB bytes. All 497 matched the completed 501-frame raw take. The last four have no second take for comparison. All 205 source dependencies were checked against the working project during assembly. A 10-bit encoding preserves headroom through the linear-light exposure pass. Its input was 8-bit RGB.

## Sound and approval hold

Use the [original stems](../../CG-1223/GRAVEFARE/SC06/LastSeat/v001/master/stems/) and [pickup list](../../CG-1223/v001/recording-pickups.csv). Opening lines for Ray and Natalie (lastcall, answerme) have a caption only, 0.000–3.400 and 3.400–6.950 s. The earlier recordings use different words. Never substitute those lines or a synthetic imitation. The latter two lines retain the supplied performances. Keep this cut out of the game and promotional materials.

The [delivered MP4 report](../qc/last-seat.json) records 2560 × 1440, progressive square pixels at 30 fps, 501 frames, −16.07 LUFS, −2.03 dBTP and decoded AAC end deviation +4 ms. The [media analysis](../qc/last-seat-content.json) uses a different default loudness target. Its two warnings are the planned dark opening (shutter alpha 0.997 at the first centre) and −16.1 LUFS versus its generic −14 ±2. Retain both per the approved clock and the internal −16 ±1 limit. The six beat boundaries carry no cuts. No frozen interval, flash or dropout was reported. MP4 uses eng/zho language tags, English default. Per-track text titles are not retained. The two SRTs and [contact sheet](../qc/last-seat-look.png) remain available.

## Reproduction

Use the existing project in an isolated copy with the same game sources. Prepare WebRTC and run engine-cli check scripts. The [bench procedure](../../CG-GREET/result.md) covers the actor. Use the command recorded in [capture](../qc/capture.json) for the full raw take. From the original project run the following with the new isolated check output directory, a fresh destination and the established local CG toolchain. The output assembly reads all frames and rejects discontinuities and source changes.

```sh
.venv/bin/python -B tools/cinematics/continuous.py --capture "$CHECK_OUT" --out "$DESTINATION" --mix docs/execution/CG-1223/GRAVEFARE/SC06/LastSeat/v001/master/stems/mix.wav --srt docs/execution/CG-AFTER/private/LastSeat.en.srt --ffmpeg "$FFMPEG" --version v002
```

Mux the two SRTs as selectable tracks on the review mix and rerun [the project film gate](../../../handoff/cg-1223/qc/README.md) with both SRTs, profile master and 501 frames. The internal timing fixture does not launch the campaign or assess runtime admission, the player's input, a shipping device or a real account. Approval of performance, voice, rights and device playback is still open.
