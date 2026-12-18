# Grey Line · The missing fourth note

A child saves a seat by the window. The piano leaves a place in the opening phrase for that passenger. The last chord fills it.

## Cue sheet

The original relay accent in [score_forge.py](../../../tools/field/score_forge.py) contains A, E flat and D. In the opening, a felt piano plays those pitches at 0.33, 1.55 and 2.45 seconds. After the driver counts forty-seven, the phrase ends in silence. The child answers with A, F and D. A fourth note, the octave D, finally sounds at 7.53 seconds in the first ending. The last carriage repeats that answer as the bag moves. After Seven speaks, F rises to F sharp for the only D major arrival.

| Order | Cue | Seconds | Change the player can hear |
| --- | --- | ---: | --- |
| 0 | 红灯 | 15.1 | A three-note call above a D pedal. Wheel pairs enter with the flooded platform. |
| 5 | 绞盘 | 8.2 | The clatter speeds up, then cuts off as Seven identifies the winch. |
| 7 | 窗边的约定 | 10.0 | Ceramic chimes and a breathy flue accompany the child. |
| 8 | 中继 | 2.31 | The original short relay accent remains between two exchanges. |
| 9 | 开车 | 12.3 | The actual bell owns the opening. Double rail strikes accelerate under the train. |
| 12 | 第四十八人 | 13.1 | The fourth note answers the correction in the passenger count. |
| 20 | 熄灯 | 16.7 | A falling chime and a steel pulse in groups of three mark the blackout. |
| 21 | 白雾散去 | 6.9 | High valve first. Five notes descend toward the pump room. |
| 22 | 铁板搭桥 | 7.3 | Low valve first. The same five notes rise toward the gantry. |
| 23 | 回流 | 11.2 | The two lines meet as the core changes colour. |
| 24 | 靠窗的座位 | 21.6 | The piano, flue and last major third resolve after the passenger sits down. |

The ten long cues account for 122.4 seconds of original stereo music including both valve choices. A playthrough hears one of those two choices. The remaining short gestures leave the normal score in place. The optional 128.52-second listening copy includes the short relay accent, both branches, chapter markers and breaks.

## Reproduction

[grey_score.py](../../../tools/field/grey_score.py) reads the [beat sheet](../../../game/induction/last_train_story.gd) and the actual voice takes. All instrumental sounds come from oscillators, filtered noise and local impulse responses. Every cue has an independent seed. The voice envelope moves the score down by up to 2.7 dB and the arrangement leaves room in the diction band. Only the ten 32 kHz stereo Vorbis files ship as new music, totalling 1,227,739 bytes. Re-rendering on the same environment reproduced all ten files byte for byte.

Use Python with NumPy, SciPy, pyloudnorm and an FFmpeg build with libvorbis. The script can use imageio-ffmpeg. Pillow is optional for the spectrum sheet. Run these commands from the project root. The audit operates on the installed audio. To replace the ten tracks after a dialogue change, run with `--install` and then perform the project import.

```sh
python3 tools/field/grey_score.py --audit --suite --dest tmp/score/album

mkdir -p tmp/score/dev/home tmp/score/render/home
CHECK_OUT="$PWD/tmp/score/dev" HOME="$PWD/tmp/score/dev/home" \
  "$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy \
  --disable-vsync --max-fps 60 --script res://tests/induction/field_score.gd -- --language=zh

CHECK_OUT="$PWD/tmp/score/render" HOME="$PWD/tmp/score/render/home" \
  "$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy \
  --write-movie "$PWD/tmp/score/render/score.avi" --fixed-fps 30 \
  --script res://tests/induction/field_score_mix.gd -- --language=zh film_audio=on

python3 tools/field/grey_score_mix.py tmp/score/render --plot
```

The mix fixture runs the ten dialogue sequences on the two actual maps. It plays the real tower bell and enables the game's five audio nodes on the Dummy driver. It visits both valve variations consecutively for coverage and leaves 80 ms at each cut for switching. Four taps record the project's Master, Voice, Music and SFX buses, with the master tap after the chapter's limiter. The test prints and spectrum are diagnostics. A normal playthrough includes additional player actions and fight sounds.

## Ownership and recovery

[FieldScore](../../../audio/field_score/field_score.gd) subscribes to the film, title and rotation state. It requests a temporary −30 dB trim on the three synchronized gameplay voices in [MusicPlayer](../../../audio/music/music_player.gd), leaving user settings and menu and result cues alone. The games retain their bar positions. An outgoing level cannot lift a trim owned by the next chapter. Unscored gestures, skips, a death stinger, menu entry and scene removal release the trim.

The shot remains the clock source. The music cursor recovers after a large discontinuity without changing pitch or advancing a line of dialogue. The recovery reduces the score gain around the seek and allows the audio mixer to process the gain change first. Portrait hold and cleanup restore the local gain immediately.

## Verification · 2026-12-14

Local Apple M2, Godot 4.7.2, compatibility renderer, Dummy mixer. The scored tracks and tests are at `a62ba468`. The chapter-local bell is set to −5 dB in this pass. The two capture modes are separate measurements.

| Measurement | Rendered 30 fps movie, 48 kHz | Real-time 30 fps cap, 44.1 kHz Dummy |
| --- | ---: | ---: |
| Complete dialogue sequences | 10 | 10 |
| Voice takes started | 32 | 32 |
| Smallest voice advantage over the score across a sequence | 12.30 LU | 12.58 LU |
| Highest master true peak | −2.01 dBTP | −2.47 dBTP |
| Largest observed difference between score position and shot time | 56.0 ms | 241.2 ms |
| Largest adjacent sample change on Music before the user fader | 0.03371 | 0.03493 |
| Engine checks | 50 passed | 50 passed |
| Offline mix checks | 10 passed | 10 passed |

During the first second of the departure cue, the tower bell and the gate are prominent. Across seconds 1.0 to 1.5, the final movie capture measured −13.74 LUFS on Voice, −19.12 LUFS on SFX and −48.43 LUFS on Music before faders. The scene still owns the toll. The score leaves it space.

The ordinary Dummy mixer lagged by as much as 1.403 seconds in an earlier concurrent run. A direct seek fixed timing but introduced an isolated 0.0641 sample step. The next attempt showed that adjacent engine frames can share the same mixer block. Waiting for a mixed buffer on either side of the seek reduced the maximum step to 0.03493. In the final movie capture, no position jump above 140 ms occurred. Device output latency, actual phone speakers and browser audio are outside these measurements. The peak step is a regression indicator for this score, not an audibility standard.

[Field handoff checks](../../../tests/induction/field_score.gd) passed 207 assertions each with rendering at 844 × 390 and headlessly. The rendered [touch regression](../../../tests/induction/field_touch.gd) passed 82 assertions. The original [music transport](../../../tests/audio/aud02_music_check.gd) and [dynamic ducking](../../../tests/audio/aud05_music_check.gd) checks passed 133 and 130 assertions respectively.
