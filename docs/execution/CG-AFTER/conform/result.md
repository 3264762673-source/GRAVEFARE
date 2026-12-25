# After Two Taps · sound and picture conform

Internal previsualization for [CG-AFTER-MIX](../MIX.md), based on 5705f1a3. The dialogue and audio print reside in this directory. The lead owns the final conform, the visual decision, private delivery and version receipt. Nothing in this study is linked into a level.

## Playback and source record

[AfterTwoTaps.wav](AfterTwoTaps.wav) runs exactly 28.300 s, 1,358,400 samples per channel at 48 kHz, PCM24 stereo. Its SHA-256 is `8c9e44027a28eb2d0674c71d4f48bced7e8584c01bd8c3b6e1d544a2f114b167`. [levels.json](levels.json) retains input and output fingerprints, source windows, measured onsets, per-voice levels and every caption.

The opening uses the prologue's wet dialogue, background fabric and isolated knock tracks over source frames [1419,1680). Omitting the composite and music keeps the question and the reply isolated. The Lowbank section uses the local bell and the three existing bound takes. The short loop in the F09 wheel and cabin tracks is the horn-free 750 ms period from the project's train recording. The edit fades the iron faster than the low train body, leaving room for Ellie's correction. The bag shot retains its original dialogue, cloth, strap and wheel balance. The closing E11 mix contains the reply once. No camera audio, score, extra clicks, generated voices or new effects enter the print.

The six dialogue takes and the reply match the source hashes and existing-use decisions in the [cue sheet](../../../handoff/cg-1223/shots/cues.csv) and [casting review](../../CG-1223/v001/02-casting.csv). Use is confined to the existing private project. Speaker casting, future uses and distribution rights remain unapproved. The [bell](../../CG-1223/v001/direction.md) matches its archived source hash. Its first sample would otherwise jump to 22,936 in PCM16. A 96-sample raised-cosine lead treats that edge after rate conversion. The remaining tail has fixed gain throughout. The mix uses the original receiver response and delays in `tools/cg_sound/mix.py` with NumPy's Fourier transform and a zero-padded buffer. The project Python environment lacks SciPy. The 24 and 44.1 kHz takes use a Kaiser polyphase conversion with no onset delay.

## S07 · signal and listening

| Event | Global time | Observation |
| --- | --- | --- |
| First reply | 6.380 and 7.390 s | First active 10 ms bins. The largest samples fall 6 ms later. |
| Visor | 7.440 s | Only the decay of strike two. No added transient. |
| Bell | 8.966667 s | Sample 430,400, frame 269, local frame 8. One 4.8 s toll at −11 dB relative to source before common trim. The first sample at or above −42 dBFS is 430,417. |
| Seven | 8.990 s | Full source, 3.070 s. The first 130 ms from 9.070 s average 10.44 dB above the bell, the full take 7.52 dB above it. |
| Driver | 12.790 s | Full source, 4.790 s. Measured voice gap to Ellie is 905 ms at the −50 dBFS sample threshold. |
| Ellie | 18.290 s | Full source, 3.510 s. At −42 dBFS the bypass crosses at 18.358646 s and the receiver at 18.359188 s. The receiver crosses −20 dBFS at 18.4775 s. |
| Seat | 22.400 s | Original F09 voice starts 100 ms into the shot. The last half second retains only the room and wheels. |
| Answer | 26.480 and 27.490 s | The last 1.82 s match the first answer sample for sample. Silence lasts 34,056 samples at the end. |

The intended wrist arrest at local 292 is film frame 553, or 18.433333 s. This reaction comes 74.146 ms after the receiver's quiet initial consonant and 44.167 ms before the louder syllable. A trial check for simultaneous contact flagged the intended reaction delay. The final check verifies that the reaction falls between the two thresholds. The visual check remains with the lead.

Both peak spacings measure 48,480 samples or 1.010 s. The 2% onsets fall +17.312 and −6.021 ms from the two corresponding frame starts in each pair, within one frame. The source P15 receiver decay reaches −114.39 dBFS at 6.300 s and ends before 6.308 s. An early comparison that included the 80 ms preceding the first contact picked up those 375 samples. The test now verifies both isolated 1.9 s effects tracks, checks the low pre-roll and compares the actual answers from first contact.

The first mix read −14.75 LUFS and −2.23 dBTP. The second uses a linked voice guard that leaves the bell alone, then an overall −1.25 dB trim. The verified WAV reads **−16.00 LUFS, −3.48 dBTP, 11.2 LU range**. The maximum channel DC magnitude is below 0.000015. All three edit boundary steps are zero. The stereo and folded mono RMS levels differ by 0.008 dB.

The agent auditioned the full second print in overlapping 24 kHz mono excerpts, then compared the unfiltered dialogue version at Seven's opening, the correction and the bag line. The driver completes “safe” before “Forty-eight”. The soft fricative is audible, Seven's first words are distinct over the low bell, and the short muted knocks sound as two isolated hits each time. Ellie's bag line sounds brighter and flatter than the breathier correction. The same shift is evident on the bypass. Retain the bound performances. A listener on headphones and a phone speaker should check this change of timbre, the projected metal contact and the bell against the final picture. Device listening, English reviewer approval, game playback and artistic sign-off remain open.

## S08 · independent captions

The [English](AfterTwoTaps.en.srt) and [Chinese](AfterTwoTaps.zh.srt) UTF-8 files have 11 aligned, non-overlapping cues each. Both preserve the exact source text for the six lines. The two tap labels accompany the replies. The Chinese opening breaks after “列车。” for narrow screens. The three new exchanges split at each spoken pause. Each language uses at most two lines. Maximum line lengths are 31 and 17 characters. Peak reading rates are 16.604 and 6.700 characters per second. Cue lengths span 1.300 to 3.433 s. No text is burned into the clean or mixed review. Phone layout and the lead's switchable-caption packaging are separate checks.

## Rebuild

Run at the project root. Use Python 3.10 or later with NumPy for [sound.py](sound.py). Supply the full local CG FFmpeg 7.1 build to both commands. The Studio ffprobe remains on PATH. A second invocation without `--write` rebuilds the audio in memory and checks exact bytes. Use `--write --out NEW_DIRECTORY` for a fresh print and `--stems NEW_DIRECTORY/stems` for diagnostic dry, wet, bypass, air, bell and tap copies.

```sh
python3 -B docs/execution/CG-AFTER/conform/sound.py --ffmpeg FULL_FFMPEG
python3 -B docs/execution/CG-AFTER/conform/conform.py --ffmpeg FULL_FFMPEG --lowbank Lowbank_clean.mp4 --out docs/execution/CG-AFTER --master --timecode --preset fast --dry-run
python3 -B docs/execution/CG-AFTER/conform/conform.py --ffmpeg FULL_FFMPEG --lowbank Lowbank_clean.mp4 --out docs/execution/CG-AFTER --master --timecode --preset fast
```

[conform.py](conform.py) also accepts explicit `--prologue`, `--f09`, `--e11`, `--wav`, `--en`, `--zh` and `--ffprobe` paths. It expects the original local Prologue MOV, which is absent from the sparse worktree. Select it explicitly if the main checkout's original path differs. The three locked MOV hashes, 2560 × 1440 raster, Rec.709 tags, square progressive pixels and 30 fps clocks are checked before encoding. The source shot windows are [1419,1680), [0,408), [0,123), [0,57). All cuts occur at their original speed. The encoder preserves the existing limited-range Rec.709 display transform.

The default outputs are a silent 1080p clean and the same H.264 stream with AAC stereo at 256 kb/s. Two optional flags enable a 1440p 10-bit 4:4:4 MOV with PCM24 and a separate 1080p review with frame counter and timecode. An 8-bit Lowbank source retains its original detail under the common 10-bit encoding. Each output must satisfy the project's strict full-decode QC. The receipt records source and output hashes, stream measurements, faststart and decoded contact positions. Existing output files are protected. Choose a fresh output directory for a new take.

## Local conform exercise

Only the centre source was substituted. The test used a muted 2560 × 1440 H.264 4:2:0 8-bit extract of frames [0,408) from the local prologue. Its SHA-256 was `8eb2caabb683f00ac6d84f79628dbc360522371ce2b493668aa094616d81936f`. Its pictures are unrelated to the new Lowbank performance. The exercise can establish technical timing and encoding only. The real Lowbank render and all tests on the final assembled footage remain with the lead.

The first test extract contained all 408 samples on-grid but its last decode packet lacked a duration. FFprobe reported 13.566667 s at 12240/407. Preflight rejected it. The corrected extract uses a 1/30 encoder clock and explicit 30 fps CFR. Its duration is 13.600000 s. The conform checks every packet presentation timestamp before the CFR writer and audits all decoded timestamps afterward. A short source and an attempted fixture outside test mode both failed as expected.

Studio ffprobe 9.0.2 and the installed media probe accepted the three source MOVs. The Studio FFmpeg 9.0.2 shim lacks setpts, select and tile, so the media look tool declined the contact sheet before writing. The project workflow uses the existing `tools/cinematics/continuous.py` encoder and `docs/handoff/cg-1223/qc/cg_qc.py` gates with a local full FFmpeg 7.1 executable supplied by path. No PATH changes, remote providers or network requests were used.

The first four-output encode applied the 1/30 time base to both sound and picture. Duplicate audio decode timestamps stopped that run. Restricting the rate and time base to video only fixed the error. A 60-frame test then retained all frames and the full independent 48 kHz audio clock on all three sound-bearing outputs.

## Full exercise results

The local four-output test used the command above with `--fixture` and a scratch-only stand-in. The first strict audit stopped at the first motion warning. The revised `audit_outputs` method ran against all four existing test files with a fresh report directory after rechecking their source inputs. It keeps the strict return status, saves every review flag and prints `CONFORM_REVIEW` with exit 3 when human review is needed. `CONFORM_OK` requires all selected outputs to return `TECHNICAL_PASS`. Any actual failure stops the process.

| Print | Bytes | Peak and loudness | Result |
| --- | ---: | --- | --- |
| 1080p review | 42,373,840 | −3.52 dBTP and −16.01 LUFS | REVIEW, 0 failures, 3 motion flags |
| 1080p clean | 41,595,901 | Silent | REVIEW, 0 failures, 3 motion flags |
| 1440p master | 203,076,491 | −3.48 dBTP and −16.00 LUFS | REVIEW, 0 failures, 2 motion flags |
| 1080p timecode | 42,368,348 | −3.52 dBTP and −16.01 LUFS | REVIEW, 0 failures, 3 motion flags |

Each decode returned 849 progressive frames, 28.300 s, 0.000 ms maximum grid error, square pixels, full Rec.709 tags, faststart and no black-frame alarms. The AAC streams start at zero with a 28.300 s MP4 timeline. Decoding entire AAC packets returns 448 extra silent samples at the end, 9.333 ms within the one-frame gate. The PCM master has exactly 1,358,400 samples. All three decodes preserve peak positions 306,528, 355,008, 1,271,328 and 1,319,808. Both intervals remain exactly 48,480 samples and the last half second is silent. The independent media-format checker recorded five passes and one warning for absent embedded subtitles. Both external SRTs passed the project check.

The project contact sheets showed plate contact on frames 191 and 222, bag clearance on 735–791, the return taps on 794 and 825, and the settled glove on 848. Running counter and timecode agreed on frames 0, 261, 669 and 848. The review and clean have no burned text. The moving test extract ends in a dark fade at 21.466667–22.300 s. It produced the same low-motion flag in isolation at 12.766667–13.600 s. This centre shot is excluded from artistic assessment.

The other two prompts concern F09. The first 15 frames from 22.300–22.800 s establish the bag. The last 16 from 25.866667–26.400 s show the empty seats. The master and source flagged only the first interval. All three 1080p outputs flagged both. At the QC scale of 640 × 360 using area resampling, decoded frame checksums for the source, review and master were all distinct within each F09 window, 15 of 15 and 16 of 16. Minimum adjacent mean absolute luma changes in the review were 0.02114 and 0.01955 in 8-bit code values. These low-amplitude intervals contain visible movement in the entering hand and reflected helmet. Keep the original speed and inspect these intervals on the real assembled prints. No warning was suppressed and the test conveys no final approval.

## Handoff

The scratch tree peaked at 569 MiB. All one-shot processes exited. The assigned scratch directory was removed and its absence checked. The asset scanner reported zero remaining bytes and no cleanup prompt. About 13 GiB was free at that check. The existing local changes outside the conform directory were left unstaged. No test movies, listening stems or contact sheets were retained.
