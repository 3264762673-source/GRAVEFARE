# Screening evidence · 25 December 2026

Private animation study. All clocks count from 0 and use 30 progressively scanned frames per second. The locally approved input decisions remain in [the shot record](../../CG-1223/v001/direction.md). [Internal requirements](../../../handoff/cg-1223/03-acceptance.md) S01 through S10 supply the benchmark. No external certification, in-game acceptance or sign-off is represented by these records.

## Version and independent inputs

[Source verification and permission limits](sources.json) traces the selected layouts, typefaces, rig, weapon, recorded voices and underlying score. All four edit sources, 26 main conform records, 205 ending picture dependencies and 33 ending audio inputs still match their respective digests. The lists overlap. The Marine wrapper resolves to the HD body. The body and weapon retain their existing lifecycle labels. The casting register has no new-use permission and the two mismatched takes stay out. Distribution remains on hold.

The cinematic release hold covers the [main film](../AfterTwoTaps.mp4) and [the private ending](../private/LastSeat.mp4). The first is a 28.300-second, 849-frame cross-chapter performance study. The second is a separate 16.700-second, 501-frame uninterrupted take. Keep these files out of runtime packs. Opening the main film is not evidence that access to any later chapter has been granted.

| Zero-based picture interval | Material used at 1× | Trace |
| --- | --- | --- |
| [0,114), [114,261) | P14 and P15, prologue source [1419,1680) | [Existing camera and contacts](../../CG-1223/GRAVEFARE/SC00/P15/v001/qc/signoff.md) |
| [261,375), [375,540), [540,669) | New low-bank coverage [0,408), one body clock and three lenses | [Geometry, lighting and repeated exposures](../lowbank/result.md) |
| [669,792) | F09 [0,123), offered seat | [Cuff, strap, loaded cushion and exterior silhouette](../../CG-1223/GRAVEFARE/SC02/F09/v001/qc/motion.md) |
| [792,849) | E11 [0,57), quiet reply | [Moving carriage and plate](../../CG-1223/GRAVEFARE/SC05/E11/v001/qc/signoff.md) |
| Private [0,501) | R01 through R06, new post-correction render at event 53 | [501 samples](capture.json) · [4,615 bench checks](seating.json) |

The [native inputs](inputs.json) and [assembly receipt](../picture/qc/AfterTwoTaps_conform.json) distinguish the old P14, P15, F09 and E11 plates from new performance. The source prologue MOV is an existing local dependency. It was available in the main checkout and has not been added to Git by this task. Preserve it for a source rebuild. The delivered native master is tracked and does not need that MOV to play.

**Film scope.** The leading soldier in the middle section is the game's physical Ward, with the original two-hand rig and 3D weapon. Front view places his marked left pauldron on screen right. The wrist, stock, bearing pads and unclenched finger are separate quantities. B07 and B08 use the same coach and track. B09 studies a pronounced look back with the body still facing away. The proposal includes parts of the helmet to make the turn legible. Direction should judge the amplitude, the graphic, sparse background and the change of scale against the prior board. Thin mist, rain trailing from the barrel, sling motion and a complete environment polish have no separate approval in this test. The cabin cut skips elapsed travel. It is a narrative match on the visor, not a claim of instantaneous physical proximity to the departing train. The film contains no route pair, camera handback or campaign-level substitution.

## Full-frame comparison of the delivered files

The two files identified by the hashes below were decoded at native resolution with FFmpeg 7.1. For the first video stream only, preserve timestamps, output raw YUV420p, and run the framehash muxer with SHA-256. Each decoded picture has one tick on the 1/30 time base. Presentation and decoded output timestamps start at zero, equal the output index and have no gaps. No two decoded images within either file were byte-identical.

| Screen file | Frames | Distinct pictures | Bytes per frame | Digest of ordered hashes |
| --- | ---: | ---: | ---: | --- |
| AfterTwoTaps.mp4 | 849 | 849 | 3110400 | `2d755ddf9be18aa3bc57bc9472e7e7ca05c17302cb87911f090b1682edfffef2` |
| private/LastSeat.mp4 | 501 | 501 | 5529600 | `f4a54f755c29e27030256c27b905d83b9f83f526133deee45f72259996a5d349` |

Each aggregate above is the SHA-256 of the lowercase hexadecimal frame hashes, one per line, with an ASCII line feed after every hash including the last. Each of the two quiet windows below contains 15 distinct pictures at full resolution. Differences can be as small as codec noise, so timing and image checks remain separate from the acting decision.

```sh
"$FFMPEG" -hide_banner -loglevel error -nostdin -threads 1 -i "$SCREEN_FILE" -map 0:v:0 -an -sn -dn -fps_mode passthrough -c:v rawvideo -threads:v 1 -f framehash -hash sha256 -
```

## Picture disposition

**Keep both low-motion windows for previsualization.** The [final technical report](film.json) and the four conform reports retain their automatic REVIEW result. There were no failed rejection checks, and presentation times follow the 30 fps grid exactly. The main AAC, clean and timecode copies raised [22.300,22.800) and [25.900,26.400). The archival MOV raised the first interval. The detector measures low change. Do not remove or shorten these frames to silence the alert.

- [Window review](seat-window.png). Inspected both contiguous ranges [657,697) and [764,805) in the actual subtitled MP4. Chrome presented the requested frame before each screenshot. Decoded desktop screenshot comparisons at 972 × 547 yielded 40 and 41 unique frames respectively. For [669,684) and [777,792), each had 15 unique frames. The minimum number of differing pixels between consecutive samples in the two small ranges was 15,470 and 15,907 respectively. These are presented-image measurements. A changing compressed pixel alone cannot prove a performance.
- At 669 the satchel still loads the seat. The first readable sleeve crosses the edge around 685–686. The hand meets the strap by 703. It gathers slack before the weight lifts around 720. The bag clears the rail by 731 and travels right. The visor lowers in the glass. The last 15 frames leave the cushion and handrail clear. At 792 it cuts to the answering hand. The [source's close inspection](../../CG-1223/GRAVEFARE/SC02/F09/v001/review/F09_v001_contacts.png) confirms the order of contact and support.
- [Four contacts](contacts.png). Desktop seeking checked the two preceding and following frames of all four selected contacts, as well as the recovery pose at 848. The first pair closes down onto steel before supporting the body. The return pair has a visibly smaller stroke. The palm relaxes. The pause between replies and the smaller second action were retained. The [diagnostic contact viewer](../lowbank/review.html) was separately exercised on all six marks with probes enabled, both step directions, and quarter-speed into normal speed through local 407.
- The source [plain witnesses](../lowbank/plain.jpg), [look sheet](film-look.png), [private look sheet](last-seat-look.png) and closing boundaries were inspected. The first exposure in the ending has a deliberately almost closed shutter. Review under real phone brightness extremes is still open. The supplied post tool produced both PNGs but its ffprobe build did not recognise PNG for the final look check. Both sheets were identified using sips and opened directly. No automatic look pass is claimed.

## Audio, text and clocks

The [mix record](../conform/result.md) documents the six supplied takes, the one authorised toll, detached camera audio and the locked effects. The two reply windows have matching PCM from each first strike for 87,360 samples per channel. The gap between strikes is 48,480 samples, exactly 1.010 s at 48 kHz. The return at 7.440 s contributes no new transient. The bell hits at global f269, sample 430,400. The hand arrest at f553 follows the first audible consonant by 74 ms at the measured −42 dBFS threshold.

| Reference onset (s) | First picture sample after contact | Difference (ms) | Decoded AAC peak sample |
| ---: | ---: | ---: | ---: |
| 6.380 | 191 | +3.33 | 306,528 |
| 7.390 | 222 | +26.67 | 355,008 |
| 26.480 | 794 | +3.33 | 1,271,328 |
| 27.490 | 825 | +26.67 | 1,319,808 |

The table compares the audio start with the centre of each exposure. The 2% onset compared with the frame's leading edge uses a different reference and is also within a frame. The [cue log](../conform/levels.json) supplies those values. Every encoded mix retained the spacing. The master measures −16.00 LUFS and −3.48 dBTP, 1,358,400 samples per channel. AAC decoding adds 448 silent samples to the end of the main edit, 9.333 ms. The container durations are exactly 28.300 s. The private ending's AAC tail is 4 ms. Both are within the allowed single-frame margin.

**Secondary analyser.** [Film](film-content.json) and [private ending](last-seat-content.json) preserve the post tool's warnings, including the difference between its −14 ±2 target and the project's −16 ±1. The film scan identified seven short internal spans at its digital-silence threshold. Compared the 24-bit source beneath −80 dBFS for at least 20 ms on both channels. They occur near 2.950–2.978, 2.978–3.910, 6.284–6.380, 6.480–7.390, 7.490–8.406, 26.400–26.480 and 26.580–27.490 s. These rest intervals are already present around the dialogue handoff and replies. The source and output carry the same pauses. No speech was cut or added to conceal them. The final tail is a separate 710 ms rest. Auditioned the entire PCM source using overlapping 24 kHz mono excerpts. Both strikes read distinctly in each pair. The taps sound quite dry. The correction has more breath than the later window line. Confirm the voice match and the balance of the low bell against Seven in stereo headphones and on a single handset speaker. No physical device or performer approval was obtained.

**Caption check.** Both edits mux separate mov_text tracks in the order eng (default), zho. The file names and sidecars carry the display names. The local player renders its own timed cues in a separate gutter and disables native captions to prevent doubles. Chrome exposed no built-in MP4 text tracks here. Native availability in a different player remains a device question. The text of the two missing recordings in the ending is clearly identified as subtitle-only. Keep the [pickup brief](../private/pickups.md) with the source list.

A packet-by-packet comparison between each cleanly mixed MP4 and the matching two-track MP4 used ffprobe stream index, presentation timestamp, duration and compressed packet SHA-256. The full lists matched for all 849 video / 1,328 AAC and 501 video / 784 AAC packets respectively. The caption pass did not change those pictures or tracks.

## Playback and reproduction

Use [the local HTML build and check](../screen/result.md). The integrated check on both real files passed with three local URLs only. Initial viewing withheld the ending file, the shot descriptions and the illustrated PDF. Switching films, keyboard control, phone touch simulation, caption visibility, copy fallback, shot boundaries, four exact contacts, first and last frame clamps and 1× and ¼× were checked. The initial desktop full-length silent runs presented every frame in order at both speeds with zero dropped frames reported by Chrome 159. The client was inspected at 70 main and 19 ending frame stops plus the 81-frame check above. These are browser and image tests, not three independent audience reports.

The initial 844 × 390 ordinary window put the controls at y727. The revised page puts the picture bottom at 306, the caption bottom at 382 and the controls at 338. Tests now include 568 × 320, 667 × 375, 844 × 390, 1024 × 540 and 320 × 568 in addition to 390 × 844 and 1366 × 768. The real display, brightness, phone speakers, game startup and both access routes still require their separate checks.

For a rebuild use the commands in the subordinate records, the existing project encoder (FFmpeg 7.1), and Studio ffprobe 9.0.2. Supply the full FFmpeg executable path. Use an unused output directory and retain that encoder for the post-processing tools for this job only. The short test clip used before delivery does not appear in any of the four picture sources. On the root checkout run the following command first with `--dry-run` and then without it.

```sh
python3 -B docs/execution/CG-AFTER/conform/conform.py --ffmpeg "$FFMPEG" --lowbank docs/execution/CG-AFTER/lowbank/Lowbank_clean.mp4 --out "$NEW_PICTURE_DIRECTORY" --master --timecode --preset medium --crf 15
```

Use game-media-post caption mux mode on the review mix with the two SRTs and English default. Check the new file with the project film gate, both SRTs, 849 frames, strict review, and run the media content review. Keep return code 3 and its findings in the log. A reviewer must inspect the two low-motion windows again after every picture revision. A changed performer or media hash requires new evaluation.

| Screen file | SHA-256 |
| --- | --- |
| AfterTwoTaps.mp4 | `e587dd6e23aeb639e6968c2fabcb39a49a4f394f94be0e6f2c5da79ca7136bfe` |
| private/LastSeat.mp4 | `1e88b4999d26ad9d2d5e730b3660a26eab967d81e3acb1d4b7e6d8dcdf7b7150` |
| lowbank/Lowbank_clean.mp4 | `84ea9308e84f410c2aa60af645a47026b5ac9c5d0bb92d76171396efdbf1f44f` |
| Review.html | `a3a82fac0d602663526cc870354253bf3765ef44eaacd0fcacf09a6707ad84e4` |
