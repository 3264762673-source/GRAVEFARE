# CG-TRACKS • Sound turnover for Eastgate and South Bank

Internal review, 23 December 2026. The source checkout was `8bb37bd5` on `cg1223-tracks`. The E11 print is in `eefec67a`. The complete opening and the cross-shot check are in `f7af9139`. The lead owns the picture, review assembly and subsequent decisions. No new recordings, generation, upload, service purchase, engine run, runtime edits or changes to existing footage occurred here.

| Window | Review mix | English sidecar | Inspection | Samples per channel | Integrated / true peak |
|---|---|---|---|---:|---:|
| E11 • 57 frames | [Two taps](../CG-1223/GRAVEFARE/SC05/E11/v001/master/stems/mix.wav) | [E11](../CG-1223/GRAVEFARE/SC05/E11/v001/master/subtitles/E11.en.srt) | [Overlay](../CG-1223/GRAVEFARE/SC05/E11/v001/review/audio/waveform.png) | 91,200 | −21.39 LUFS / −2.23 dBTP |
| Event 0 • 1,914 frames | [Opening](../CG-1223/GRAVEFARE/SC00/Prologue/v001/master/stems/mix.wav) | [Prologue](../CG-1223/GRAVEFARE/SC00/Prologue/v001/master/subtitles/Prologue.en.srt) | [Overview](../CG-1223/GRAVEFARE/SC00/Prologue/v001/review/audio/waveform.png) | 3,062,400 | −16.01 LUFS / −2.28 dBTP |
| Event 0 • same clock | [Helmet bypass](../CG-1223/GRAVEFARE/SC00/Prologue/v001/review/audio/mix_bypass.wav) | Same SRT | [Measurements](../CG-1223/GRAVEFARE/SC00/Prologue/v001/review/audio/signals.json) | 3,062,400 | −15.97 LUFS / −2.24 dBTP |

All WAVs are 48 kHz stereo PCM24. Start each mix once at frame zero of its own edit. Keep the native game sound muted during this comparison. The original game streams stay in charge of interactive playback.

## E11 • isolated insert

- [Original level](../CG-1223/GRAVEFARE/SC05/E11/v001/master/stems/knocks.wav) preserves the mono performance at unity after 160/147 sample-rate conversion and channel duplication. The source interval is `reply.wav` [2.500, 4.400) seconds. The 4,410 omitted source samples are all zero. The game gates the cue in `FieldDawn._depart`, seeks by 2.5 s in the field channel and specifically skips the opening radio click. This insert makes no claim about a live boarding attempt or current permissions.
- The review print applies only the existing P15 knock gain of +2.75 dB. Use one file at a time. It matches P15 knocks [120000, 211200) and opening knocks [2572800, 2664000) for every stereo sample. No suitable wheel loop was established for this cue. The taps remain isolated without a rolling bed, extra contact, voice or music.
- The 10 ms windows at 2% of the peak start at 80 and 1,090 ms, local samples 3,840 and 52,320. The absolute sample maxima fall at 86 and 1,096 ms. Both separations equal 48,480 samples. Review frames 2 and 33 use the shot table rounding rule. The SRT displays only `[Two taps]` at 0.080–1.900 s.
- [Shot report](../CG-1223/GRAVEFARE/SC05/E11/v001/review/audio/local_print.json) retains the one-shot analyser's exit 1 and its only warning about 80 ms of lead silence. Advancing the first attack would violate the boarding clock. The manual's shot audio and SRT checks passed. The film loudness target applies to the opening. The recorded tap ancestor is NoisyRedFox's *HitWood* with a reported CC0-1.0 label. Check its impression against the metal prop.

## Event 0 • editorial decisions

- [Game bindings](../CG-1223/GRAVEFARE/SC00/Prologue/v001/source/audio/inputs.json) and [source history](../CG-1223/GRAVEFARE/SC00/Prologue/v001/source/audio/archive.json) identify the checked project files. The 11 lines match both the script and [casting review](../CG-1223/v001/02-casting.csv). All 37 [pickups](../CG-1223/v001/recording-pickups.csv) are excluded. The earlier decoded listening notes belong to the supplied takes only. No new words, speed changes, missing-line estimates or automatic speaker reassignment.
- [Voice timing](../CG-1223/GRAVEFARE/SC00/Prologue/v001/review/audio/line_timing.csv) separates beat, file start, source end, activity intervals, strongest 10 ms RMS, last active window and wet tail. The ordinary 110 ms lead belongs to the game. The separate nonverbal wake starts at 13.800 s. The vitals file starts at 16.480 s with activity at 16.560–17.230 s. The two calls start at 17.870 and 19.060 s. The performance ends at 20.220 s, leaving 5.100 s to Finn's disconnect. Energy windows are acoustic evidence only. Articulation, stress and breath labels need human review.
- [The 124 effect triggers](../CG-1223/GRAVEFARE/SC00/Prologue/v001/source/audio/events.csv) use continuous event-time crossings after silent preparation. Scene bindings supply 33 rifle shots, 58 squad volleys, seven impacts, five battery hits and eleven closing steps. Events list player, placement, pitch, gain, pan and 26 polyphony releases. The sound edit assumes ideal timing between game frames. The current rail switch ignores the flood tag. The visual tracer substeps, failed roster entries, timeouts and visor echo have no new sound. The blade recording starts once at 11.910 s. The following 12.780 s fall is already in ShoreAir.
- [Baked sources](../CG-1223/GRAVEFARE/SC00/Prologue/v001/review/audio/bed_activity.csv) were decoded from zero. ShoreComms contains four press/release edges and one incoming key. Its last key is authored at 43.710 s and first measures above −60 dBFS RMS at 43.720 s. The visual prompt at 43.660 s leads that window by 60 ms. Keep the original offset for review. The two rail opens at 3.000 and 44.100 s are independent. ShoreAir has isolated stride and harbour material. No continuous surf or receiver hiss was found in these bindings. No substitute was inserted. Review the quiet waits and the lack of a dedicated P10 armour sound.
- The unbroken `shore_score.ogg` uses the archived 234849 recording. The quietest full 250 ms interval of the rendered music stem measures −38.93 dBFS RMS. [Faders and signal paths](../CG-1223/GRAVEFARE/SC00/Prologue/v001/source/audio/mix.json) are offline editorial choices. Sum the 13 entries in `sum_once` exactly once, excluding both mix prints. Substitute `dialogue_dry` for `dialogue_wet` for bypass. The [source backup](../CG-1223/GRAVEFARE/SC00/Prologue/v001/source/audio/dialogue_as_supplied_48k.wav) has only sample-rate conversion, placement and duplication. The radio reports link and lost retain a direct path. Both mix sums reconstruct exactly at PCM24 precision.
- P15 retains the printed wet and dry performances and its two physical responses. Ellie's file ends at 53.582902 s, 97.098 ms before contact. The filtered tail runs until 53.607813 s. Hits start at 53.680 and 54.690 s. At 54.740 s the second decay continues. The isolated P15 print and the film are sample-identical across the mix except for the original 8 ms tapers at each isolated boundary. The final promise file ends at 63.660476 s. Its wet tail ends at 63.683104 s.
- The equal-channel mono fold measures −15.99 LUFS / −2.34 dBTP when duplicated to both channels. In the 300–4000 Hz mono band the lowest measured line-to-background RMS margin is +6.00 dB. The blade, fall and five receiver events have positive margins in the recorded windows. The two taps measure +9.26 and +8.45 dB. These are file measurements. Device intelligibility, helmet identity and actor approval remain open.
- [Caption evidence](../CG-1223/GRAVEFARE/SC00/Prologue/v001/review/audio/caption_timing.csv) covers 14 numbered English blocks including the optional sound description. The longest line has 36 characters. The maximum reading speed is 16.734 characters/s. The identity display switches at 45.700 s. The second English sentence waits until 45.833 s so the anonymous first sentence has enough reading time. No speaker tags or picture burn-in. The existing [audio and SRT checks](../CG-1223/GRAVEFARE/SC00/Prologue/v001/review/audio/local_print.json) found zero start and end offset against the frame budget in both film prints.

## Verification and recovery

From the project root the dependency-free check is `python3 -B tools/cg_sound/check_tracks.py --manual docs/handoff/cg-1223`. It checks source hashes, deliverables, portable paths, stereo headers, all 17 previous P15 evidence files and the three-way sample match. Review changed input hashes against the recorded baseline before updating any evidence.

For full reproduction set `MANUAL` to the absolute read-only manual root, `ASSET_PLUGIN` to game-3d-asset-production 0.22.4 and `FFMPEG` to the full FFmpeg 7.1 executable with loudnorm. The run used Python 3.13.15 and ffprobe 9.0.2 on PATH. Add `--print` to each film command only to write missing audio and refresh documentation. Existing WAVs are always decoded and compared.

```sh
mkdir -p tmp/cg-tracks-v001
touch tmp/cg-tracks-v001/.gdignore
uv pip install --offline --no-build --target tmp/cg-tracks-v001/lib numpy==2.5.5 scipy==1.18.1 pillow==13.0.0
export PYTHONPATH=tmp/cg-tracks-v001/lib:tools/cg_sound OPENBLAS_NUM_THREADS=1 PYTHONDONTWRITEBYTECODE=1 FFMPEG
python3 -B tools/cg_sound/eastgate.py --manual "$MANUAL" --audio-cli "$ASSET_PLUGIN/scripts/audio/audio_cli.py"
python3 -B tools/cg_sound/prologue.py --manual "$MANUAL" --audio-cli "$ASSET_PLUGIN/scripts/audio/audio_cli.py"
python3 -B tools/cg_sound/check_tracks.py --manual "$MANUAL"
base=docs/execution/CG-1223/GRAVEFARE
python3 -B "$ASSET_PLUGIN/scripts/asset_cli.py" handoff --kind audio --input "$PWD/$base/SC05/E11/v001/review/audio/local_print.json" --asset-id CG-TRACKS-E11 --game-version 8bb37bd5
python3 -B "$ASSET_PLUGIN/scripts/asset_cli.py" handoff --kind audio --input "$PWD/$base/SC00/Prologue/v001/review/audio/local_print.json" --asset-id CG-TRACKS-Prologue --game-version 8bb37bd5
```

The print and read-only verification returned the same hashes. Six in-memory rejection probes covered an obsolete candidate, missing pickup, effect as speech, altered wording, duplicate knock and incorrect vitals start.

```text
E11_SOUND stems_and_prints=2 samples_per_channel=91200 LUFS=-21.39 dBTP=-2.23 sha256=bbab3b6046faf4810dc07c964eb1f692cfb44d52f2ac02b7a5ab6ae8e4c35005 failures=0
PROLOGUE_SOUND stems_and_prints=17 samples_per_channel=3062400 LUFS=-16.01 dBTP=-2.28 sha256=e9db9b384231dd28199323879d802b896e19cdb7e8343b0a328bf808c9570539 failures=0
CG_TRACKS_FILES E11=7 sources=12 Prologue=27 sources=83 P15=17 matched_samples_per_channel=91200 failures=0
CG_TRACKS_NEGATIVE checks=6 failures=0
```

Both local handoffs returned `can_integrate=true`, `listening_review=not_run`, `runtime_check=not_run` and unknown output licence. New uses require rights review, including voice performances, the existing wake excerpt and user-supplied music. S07 file timing and S08 sidecars are checked. Picture contacts, caption clearance, headphones, single speaker, device playback, skip/re-entry, permission checks, artistic sign-off and S10 clearance remain with the relevant reviewers. There was no external publication.

All local processes exited. The dedicated `cg-tracks-v001` scratch tree was removed. The asset scratch scan returned no candidates and no scan errors. The worktree remains for lead integration and removal.
