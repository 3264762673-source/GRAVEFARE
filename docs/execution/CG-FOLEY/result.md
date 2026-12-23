# CG-FOLEY • Private editorial sound

## Scope and recovery

The original assignment started at ed25e3ab with the author's protected inputs. The two signed-off entries bb71a193 and ef22999c are integrated at a5656b12. The latter entry adds the six insert packages and records the field effects' source ancestry in the private ride. Its mix and subtitle bytes stayed fixed. All 38 WAV files passed independent PCM reconstruction, format and exact-length checks. The integrated shot manifests passed again at 4b5d44ec. This card changes no gameplay, live bindings, SDK, story, assets outside the private audio package, prior prints or evidence. There was no synthesis, purchase, upload, engine launch or standalone publication.

Read paths below relative to [the private production tree](../CG-1223/GRAVEFARE). Each package contains a zero-origin `master/stems/mix.wav`, `source/audio/mix.json` for the edit and placements, `source/audio/inputs.json` for SHA-256 provenance, and `review/audio/{signals,local_print}.json` for measurements, manual QC and delivered files. Sample numbers refer to one channel. Intervals are half open unless a last nonzero sample is named. Each frame spans 1,600 samples. Levels below are FFmpeg 7.1 loudnorm input measurements, in LUFS and dBTP. The coach and dispatch inserts have independent shot budgets. Preserve quiet material when assembling them.

| Package under v001 | Frames | Samples | WAV files | Integrated | True peak | English sidecar in master/subtitles |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| SC06/LastSeat | 501 | 801600 | 12 | −16.05 | −2.12 | LastSeat_offline.en.srt |
| SC02/F08 | 111 | 177600 | 5 | −27.08 | −11.30 | F08.en.srt |
| SC02/F09 | 123 | 196800 | 9 | −15.71 | −2.50 | F09.en.srt |
| SC02/F10 | 120 | 192000 | 4 | −28.32 | −13.34 | F10.en.srt |
| SC02/F11 | 90 | 144000 | 4 | −27.90 | −11.56 | F11.en.srt |
| SC04/D04 | 99 | 158400 | 3 | −32.33 | −10.03 | None |
| SC04/D06 | 126 | 201600 | 1 | Silence | Silence | None |

Play the mix alone. To rebuild, sum all individual stems once, omitting the mix and dry dialogue. To bypass the receiver, substitute dry for wet. LastSeat and F09 provide `review/audio/mix_bypass.wav` and unity backups `source/audio/dialogue_as_supplied_48k.wav`. The two paths share the same bed and gain automation. Bypass measured −16.39 / −2.13 and −15.90 / −2.18 respectively. Stereo, 48 kHz, signed PCM24, nearest integer rounding. Mono speech is duplicated after polyphase resampling at unaltered speed, Kaiser beta 9. The live delay belongs to the clock. It is never inserted inside a source. The light receiver uses the same 95 Hz / 8.1 kHz filtering, 630 Hz resonance and 6.75–16.25 ms reflections as P15. A common zero-delay peak guard uses a 481-sample minimum and 239-sample smoothing. On LastSeat it reduced 4.362 percent of samples by up to 4.8245 dB. Source, print and receiver tail boundaries are distinct.

## Private 53

The complete 16.700 s continuous action uses the actual 53 entries from `game/greyline/through/mail_run.gd`, the 0.110 s delay in `game/induction/orders.gd`, the crew's casting and pickup records and the 39785f07 CG-BENCH load rehearsal. The four line clocks start at 0, 3.400, 7.000 and 11.300 s. The first two null bindings remain subtitle-only. No replacement or candidate is present. The only supplied dialogue files are the approved 24 kHz mono, PCM16 originals under `audio/rail_english`.

| Source | Original samples | Complete file at 48 kHz | Last 10 ms active window ends | Subtitle ends |
| --- | ---: | --- | ---: | ---: |
| fortyeight.wav | 70486 | [341280, 482252) | 9.770 s | 10.200 s |
| spring.wav | 64597 | [547680, 676874) | 13.990 s | 14.330 s |
| here.wav in F09 | 60994 | [4800, 126788) | 2.520 s | 2.880 s |

Activity means RMS above −50 dBFS in 10 ms windows. It does not identify syllables, breath or audible word ends. File tails run through 10.046917, 14.101542 and 2.641417 seconds respectively. The R06 boundary at 14.400 s restarts nothing.

- The first touch at 1.200 s (57600) is silent. The two seat layers enter at 1.272 s (61056) under load, following the existing home cue at 0.212 of six seconds. The current fabric and archived project spring share that placement. The measured chair stem is nonzero from 61057 through 88085. It peaks at 68926, about 36 ms after the 23 mm low at 67200. The seat returns once to 16 mm at 81600. Only the spring tail carries into R02. No hand cue is added between 1.700 and 3.400 s. The REST and ESCAPEMENT slots use the current fabric and latch at 3.642 and 4.488 s.
- The hinged rings continue their own swing. Their computed reversals are recorded in signals.json from the passenger roll and rain clocks. There is no discrete impact or ring take. The first reversal after settling is 95454. Listening lasts from 4.700 through 6.950 s. Leave space into the reply. No added breath, chime or answer fills the pause.
- The original short dry relay enters at 7.000 s and ends before the voice. The pane begins to light at 8.500 s and rises over 0.620 s per DepartureRoad. The existing lamp tone stays there, ducking before the answer. The 9.000–9.760 s window has a 19.03 dB RMS dialogue margin over the full bed. A single nod spans 8.880–9.920 s. The window look follows at 11.580 s and chest at 12.030 s.
- Event 53 in FieldScore selects the original 18.4 s present.ogg. Preserve its start and fade with the frame from 15.300 to 16.700 s. The separate wheel and room stems split a 145 Hz low body and exterior layer from train.wav, beginning at 1.600 s in the project effect, after the horn release at 1.499. A 750 ms cell overlaps by 75 ms. The wheel edit and extra archival cushion are deliberate editorial layers. The current Rail player does not fire its train or fare tags.
- The original FieldScore.tscn lines 94–100 bind glass_code.wav on answerme at local 2.620 s with two null markers at 2.860 and 3.160 s. The suspected 6.020–7.290 s phrase has no authority in this independent performance. The print excludes it. Orders lines 813–823 and 866–875 still advance the beat when the voice is null. FieldScore lines 112–154 inspect the beat and cursor independently of dialogue. The lead received the suspected trigger route and lamp timing for separate runtime inspection. This file-domain review cannot establish device playback.

## Four coach studies and two dispatch studies

- The independent 24 clocks start at 0, 3.700, 7.800 and 11.800 seconds and finish at 14.800. The source in last_train_story.gd is checked for all four durations, speakers, texts and actual null or stream values. Orders routes live calls through FieldChannel. The opening key is heard once at F08 +0.100. Its title film score has no confirmed live trigger for this edit. No score was added.
- The 64-character F08 text splits at the original sentence boundary at 1.300 s. It preserves the exact English text. Excluding line breaks, the two blocks read at 16.92 and 16.67 visible characters per second. F10 and F11 carry only their own English lines. All three remain unvoiced. Exterior steps use the original step0/1/2 floor takes at the measured contacts. F08 alternates every 514 ms, ending at 3598. F10 uses 1673, 2613 and 3193 ms. F11 uses 1645, 2287 and 2826 ms. The motion source at cb3e72b9 and F09 source at 22049149 match the integrated a588bd9f files.
- F09 has only here.wav at local 0.100 s. The hook at 1.130 is silent. The fabric starts at 1.280. The resampled source peak is 68183 (1.420479 s), inside the 1.300–1.500 s speech dip measured at −68.7074 dBFS. Webbing enters with the 1.690 lift and spans the 1.970 tension mark. Cloth settles once at 2.600. The last cloth sample is 137472. Only the rolling background remains for the 3.600–4.100 hold. No later subtitle or speech can enter the shot.
- D04 uses low room sound from the stored c1_tunnel.mp3, starting eight seconds in, low-passed at 495 Hz. A single archived finger creak from seven_foley/curl.wav stands in for leather under flexion. It starts at 3.030 and fades through the measured 0.22 mm gap at frame 98. The last nonzero glove sample is 157952. No machinery, tool hit, reading or voice plays. The material impression needs a human ear.
- D06 requires the held object and active journal read. It has no subtitle, writing, sound or playback request. Closing cancels the view. Its 4.200 seconds only define an edit budget. Every one of 1,209,600 audio bytes must be zero. The one-shot analyser returns status 1, −Infinity and two warnings about silence and low peak. Both warnings are retained. A nonzero sample fails this study.

## Previous audio comparison

The original unedited checker still returns code 1, `ValueError: Changed project source game/induction/FrontLine.tscn`. Three comparison records preserve this fact. The first [tool preflight](preflight-relative-path.json) also caught a missing NumPy import in the child process when the scratch path was relative. The [a5656b12 attempt](march-a5656b12.json) fixed the path and regenerated all 17 tracks exactly, then detected a concurrent visor change on the second source pass. Both attempts remain failed. The separate [4b5d44ec comparison](strike-4b5d44ec.json) verified stable inputs and outputs before and after rendering.

- P15 retained 12 of 15 original inputs unchanged. Differences from b739ba2f affect the camera, knock pose and shore presentation in FrontLine.tscn, front_line.gd and orders.gd. Shared audio resources, full timeline and sound control match.
- E11 retained every one of its 12 inputs. Its 91200-sample reply is byte-identical to the response at sample 120000 in P15 and 2572800 in the Prologue knock stem. The 80 ms anticipation remains intentional.
- Prologue retained 80 of 83 inputs. The remaining three are the shore scene, shore script and visor_telemetry.gd. Every changed file must match an exact reviewed Git revision. The accepted STRIKE revision uses only rendered contact changes on top of the earlier shore, rig, camera and reach work. The visor uses the original HIT at 11.910 s. All ten player blocks and their streams match. The second projection explicitly reverses only the reviewed visual expressions in two shared functions for equality testing. An unknown revision fails before that comparison. No playback is added by the visual components.
- All original checksums, including rendered tracks, clocks, approved clips, supporting effects, table versions and archived receipts, are accounted for in the report. The 11 speaking sources, 124 triggers, SRT, waveform, meter reports and all 17 Prologue PCM tracks reproduced exactly. Each track has 3062400 samples per channel. P15's eight files and E11's two files passed their independent checks. The new comparison also checks the six P15 intersections with the isolated 384-sample edge treatment respected. The earlier evidence and checker remain untouched.
- Five negative probes rejected changes to HIT, player volume, speech delay, an extra visor playback and one byte of previously unreviewed text. They operated on memory or local scratch copies only. No sound or code mutation entered the project.

## Reproduction and limits

Run at the integrated project root. The read-only manual and the protected authoring inputs must be present. The verified tools were Python 3.13.15, FFmpeg 7.1 from imageio-ffmpeg 0.6.0 on macOS arm64 (SHA-256 `6d175a4743ca50256e89a8cdd731100f9cee33bd79aeea46894d209410dc6617`), ffprobe 9.0.2, NumPy 2.5.5, SciPy 1.18.1 and Pillow 13.0.0. Use an absolute path for the scratch dependencies to keep subprocesses reproducible across roots. The commands below verify the current files without writing production media.

```sh
MANUAL="$PWD/docs/handoff/cg-1223"
ASSET_PLUGIN="$HOME/.codex/plugins/cache/game-3d-plugins/game-3d-asset-production/0.22.4"
AUDIO_CLI="$ASSET_PLUGIN/scripts/audio/audio_cli.py"
WORK="$PWD/tmp/cg-foley-v001"
mkdir -p "$WORK"
touch "$WORK/.gdignore"
uv pip install --offline --no-build --target "$WORK/lib" numpy==2.5.5 scipy==1.18.1 pillow==13.0.0 imageio-ffmpeg==0.6.0
export PYTHONDONTWRITEBYTECODE=1 OPENBLAS_NUM_THREADS=1
export PYTHONPATH="$WORK/lib"
export FFMPEG="$WORK/lib/imageio_ffmpeg/binaries/ffmpeg-macos-aarch64-v7.1"
python3 -B tools/cg_sound/last_ride.py --manual "$MANUAL" --audio-cli "$AUDIO_CLI"
python3 -B tools/cg_sound/ride_inserts.py --manual "$MANUAL" --audio-cli "$AUDIO_CLI"
python3 -B tools/cg_sound/reconform.py --project "$PWD" --manual "$MANUAL" --audio-cli "$AUDIO_CLI"
```

The first two commands compare every PCM print, subtitle, manifest and objective receipt. Creation uses `--print` in an isolated unapproved version only. The original WAVs are guarded against overwrite. Recheck the archival reader separately if any input changes. For a new comparison, `--record` on reconform.py takes a fresh short name inside the checker's own CG-FOLEY folder. A changed revision, new player, new source, missing source or non-identical rendering blocks the new result. Review any difference before adding a new exact revision. The original failed strict entry is deliberately kept.

The independent standard-library delivery pass reuses the unmodified CG-TRACKS validator.

```sh
PYTHONPATH=tools/cg_sound python3 -B - "$MANUAL" <<'PY'
from pathlib import Path
import sys
from check_tracks import GRAVEFARE, validate
shots = [
    ("SC06", "LastSeat", 501, 12), ("SC02", "F08", 111, 5), ("SC02", "F09", 123, 9),
    ("SC02", "F10", 120, 4), ("SC02", "F11", 90, 4),
    ("SC04", "D04", 99, 3), ("SC04", "D06", 126, 1),
]
for chapter, name, frames, count in shots:
    version = GRAVEFARE/chapter/name/"v001"
    print(name, validate(version, Path(sys.argv[1]), 1600*frames, count))
print("CG_FOLEY_DELIVERY tracks=38 failures=0")
PY
```

The receipt records the output of the final comparison. Every new print has a separate local receipt suitable for the asset plug-in. A representative command follows.

```sh
ROOT="$PWD/docs/execution/CG-1223/GRAVEFARE"
python3 "$ASSET_PLUGIN/scripts/asset_cli.py" handoff --kind audio \
    --input "$ROOT/SC06/LastSeat/v001/review/audio/local_print.json" \
    --asset-id CG-FOLEY-LastSeat --game-version ed25e3ab
```

```text
LASTSEAT_SOUND prints=12 samples_per_channel=801600 LUFS=-16.05 dBTP=-2.12 sha256=9a27de5b0205b26c57226ff5d9afb3d45716476216137bae66761800209dbd65 failures=0
F09_SOUND prints=9 samples_per_channel=196800 LUFS=-15.71 dBTP=-2.5 sha256=44908694b2c14a595e00969fa9c5738b85a38b8d9091b92509aa8e5bb22ea515 failures=0
F08_SOUND prints=5 samples_per_channel=177600 LUFS=-27.08 dBTP=-11.3 sha256=79a389691e53de2a8350b690f59b95edfac92f7be2e8e2a2cb48df25732699c4 failures=0
F10_SOUND prints=4 samples_per_channel=192000 LUFS=-28.32 dBTP=-13.34 sha256=cd00edfa7143b68ba614ee1ac8fc8d0da2cbd7e27919941a6abd7dd9b37c6330 failures=0
F11_SOUND prints=4 samples_per_channel=144000 LUFS=-27.9 dBTP=-11.56 sha256=0c5df7f2a35bd29861be5a7eeef9b3b653ab50f22bb1d516ed76baa8d58a479a failures=0
D04_SOUND prints=3 samples_per_channel=158400 LUFS=-32.33 dBTP=-10.03 sha256=cbbf7fa8c127e6ab646a21453d09e3b4c0ac284b94c3d2a6c1d373e1d011fc84 failures=0
D06_SOUND prints=1 samples_per_channel=201600 LUFS=None dBTP=None sha256=f380ccd913a1adca85f76869ccc7e436a9ff71f5517101fec18ec916b33caa5a failures=0
CG_FOLEY_DELIVERY tracks=38 failures=0
CG_FOLEY_NEGATIVE rejected=5 failures=0
RECONFORM_P15_E11 tracks=10 matched_knock_samples_per_channel=91200 failures=0
CG_RECONFORM prologue=17 p15=8 e11=2 max_error_lsb=0 original_check_tracks=failed sound_differences=0
```

An early F08 trial exceeded the reading target at 17.027 visible characters per second. Splitting at the sentence addressed it. The first filtered exterior foot buffer needed contiguous interleaved storage before writing. The initial D06 receipt rejected the analyser's IEEE negative infinity. Its two nonfinite values now serialize as strings after explicitly validating silence. These fixes retain the original cues and all previously printed audio bytes.

All seven asset handoffs reported `can_integrate=true` for local assembly, `listening_review=not_run`, `runtime_check=not_run` and unknown output rights. The existing archive register attributes c1_tunnel to LilMati and labels that source CC0-1.0. The fabric, key, steps, latch and dry sources have their own reported records in audio/field_takes/sources.json. Their original project source hashes are checked. These metadata do not grant publication rights to the voices, score, finished edit or other layers.

The lead owns the full picture check. Review the silent touch and delayed spring, free space around the reply, the residual wheel rhythm at the fade, the strap clearance against the child's line and the D04 glove impression on headphones and a single speaker. Keep the reading study inactive until the explicit journal conditions hold. No device listening, hardware synchronization, commercial rights, public use or platform admission is claimed here.
