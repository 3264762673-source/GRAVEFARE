# After Two Taps · second screening · 26 December 2026

The creator retained the existing pause and look back when Ward hears “Forty-eight!” in B09. That direction covers the performance of this beat only. Keep the [28.300 s film](../AfterTwoTaps.mp4) as the first screening. Withhold the ending, the questions, shot names and the caption comparison until the appropriate review. No audience accounts, performer permissions, physical device observations or runtime approvals were obtained here.

[Measurements and file identities](second-view.json) · [Original QC](review.md) · [Director’s tests](../../../handoff/cg-1223/03-acceptance.md)

## S01, S02, S03, S05 and S06 · what remains readable

Frame numbers start at zero. Add 261 to a [low-bank frame](../lowbank/track.csv) to obtain the edit frame. Maintain the original direction. The high-contrast visor crosses the front of the helmet while the numbered left shoulder stays on screen right. The shoulder yaw spans 1.071° against a 66.642° head turn. On the smallest original review layout, the head and shoulder do most of the storytelling.

| Film frame | Original screen | Evidence |
| --- | --- | --- |
| 548 → 549 | The caption first appears at 18.300 s on the sampled grid. | SRT starts at 18.290 s. At −42 dBFS, the processed voice first reaches threshold at sample 881,241 or 18.359 s. |
| [553](small-screen/W568_553.png) → 566 | The supporting hand checks. | The hand driver holds at 0.31 for 14 frames, or 467 ms. The frame starts 74 ms after the voice threshold. The small head and body movement continues. |
| [585](small-screen/W568_585.png) → 588 | The visor faces camera. The finger leaves support. | The maximum sampled pad clearance is 39.014 mm at 586. The largest displacement relative to the arrested pose in projection comes two frames later. |
| [610](small-screen/W568_610.png) | The grip settles while the head continues turning. | Pad clearance is 0.035 mm. The finger marker is still inside the image. |
| 628 → 629 → [668](small-screen/W568_668.png) | The rising composition favours the face and number. | The projected pad crosses the bottom of the image between 628 and 629. It has already returned to support 19 frames before 629. |

**Two different recoveries.** Compare 57 matched frame centres from the [opening](../../CG-KNOCK/contacts.csv) and [reply](../../CG-1223/GRAVEFARE/SC05/E11/v001/qc/centres.csv). Start at film frames 189 and 792. For the first, sample the original 240 Hz log at (1419 + film frame + 0.5) / 30 seconds. For the second, use the logged local frame plus 792.

| Beat | Opening | Reply |
| --- | --- | --- |
| Highest sampled index clearance between strikes | [217](small-screen/W568_217.png) · 82.78 mm | [820](small-screen/W568_820.png) · 31.93 mm |
| Recovery at the same elapsed time | [245](small-screen/W568_245.png) · the forearm takes the load | 848 · the heel of the open palm rests on the plate |

On the reply, after the second strike at 825, the palm heel moves from 32.49 mm above the surface down to 0.034 mm at [844](small-screen/W568_844.png). Only frames 844 through 848 have the settled pose. The comparison measures amplitude. It cannot determine force. Identical knocks may make the reply sound like a second proof of life. Record whether the viewer links the change in posture to the invitation. Keep this interpretation out of the prompts.

**Measurement.** Use the gun-local coordinates and camera projections for each of the 129 B09 frames in [surfaces.csv](../lowbank/surfaces.csv). Withhold support vertex 3469. Fit a 3 × 4 projection matrix to the other 12 point pairs separately for each frame, using the last coefficient as 1. The 24 linear equations for the other 11 coefficients use both rows of the image position after multiplying through by the projection denominator. The largest residual on the withheld point is 0.00487 px at the 2560 × 1440 gate. Project its gun-local position at 540 or 553 through the current frame’s matrix and measure the distance to the actual projected position.

At 588 this gives 80.892 px from rest and 58.167 px from the catch. At the original 309.3 px picture width this is only 9.8 and 7.0 CSS px. At 544 px width it is 17.2 and 12.4 CSS px. These describe geometric positions of a single glove point. Occlusion, shading, screen density, eyesight and perceived movement need separate evaluation. Use [the native close-up](../lowbank/contact.jpg) after the unprompted viewing.

**Display checks.** In offline Chrome 159, the original [review player](../Review.html) showed the requested film frame, verified with the media presentation callback and displayed counter at 43 distinct window/frame combinations. The picture widths were 309.3 px at 568 × 320, 433.8 px at 844 × 390, 366 px at 390 × 844 and 544 px in the 844 × 390 fullscreen layout. Chinese captions stayed below the image. Only the HTML and main video were requested. These checks do not measure an actual phone panel at low or high brightness. Keep the picture uncropped for the audience.

## S07 · what the mix preserves

Offline Chrome decoding exposed 1,358,400 samples per channel at 48 kHz across the main presentation. This excludes the out-of-presentation AAC padding documented in [the original check](review.md). Fold the two channels to their arithmetic mean. The reference level is the square root of the mean of the two channel powers. In the six dialogue windows, the largest reduction was 0.0085 dB. Windows include ambience and effects. This is a phase check, with no speaker simulation.

| Pair | First sample and peak | Second sample and peak | Difference |
| --- | --- | --- | --- |
| Opening | 306,528 · −5.15 dBFS | 355,008 · −3.81 dBFS | 48,480 samples |
| Reply | 1,271,328 · −5.13 dBFS | 1,319,808 · −3.76 dBFS | 48,480 samples |

Both intervals are 1.010 s. The level figures are decoded mono sample peaks. The [mix record](../conform/levels.json) supplies mix loudness and the original contact check. In the dry excerpts the count correction has a more audible breath, the call at the window has a brighter, faster attack. Check voice continuity in context on headphones and a single handset speaker. The separate ending still needs [two matching takes](../private/pickups.md).

## S08 and S09 · when the viewer learns about the seat

At 22.300 s the original English and Chinese cue 10 already state that the girl moved the bag. Her hand first hooks the strap at 23.430 s, before the weight shifts and the bag rises. See [frame 703](small-screen/W568_703.png). The [F09 cue sheet](../../CG-1223/GRAVEFARE/SC02/F09/v001/source/audio/mix.json) places the next voice activity block at 23.820 s. As an independent check, average the channels and measure successive 5 ms RMS blocks in the 24 kHz dry take and 48 kHz processed dialogue stem. Both drop below −45 dBFS from 23.535 to 23.825 s. The original line can therefore give away the action about 1.52 s before the words are spoken.

| Event | Time in edit | Implication for comparison |
| --- | --- | --- |
| Cut to window, cue 10 appears | 22.300 | A shows the whole original cue. B shows only the call to the window. |
| Strap hooked | 23.430 | The gesture precedes the proposed second line by 370 ms. |
| Proposed text change, frame 714 | 23.800 | B switches to “I moved my bag.” or “我把书包挪开了。” |
| First lift, strap at tension, cushion free | 23.990, 24.270, 24.800 | The two versions use identical motion and audio. |
| Cue out, cut to reply | 25.180, 26.400 | Both leave 1.220 s uncaptioned. No reply is part of the comparison. |

The six main dialogue cues and four ending cues match the [project’s dialogue register](../../../handoff/cg-1223/shots/cues.csv) in each language after ignoring whitespace and rejoining lines. The proposed split preserves all characters in the two phrases. In English, 25 characters in 1.50 s and 15 in 1.38 s give 16.67 and 10.87 characters/s. In Chinese, the corresponding rates including punctuation are 6.00 and 5.80. Keep A for all first viewings. B is available only for [a later comparison](../FirstView.html#compare) and has no SRT or movie of its own. Compare the order of seeing the gesture and reading about it. A repeat observation cannot replace a first answer.

## S04 and S10 · limits

Verified the six previous [review identities](sources.json), both main sidecar digests and all 26 conform input digests. All four sidecars are ordered and within their own film. The main pair each has 11 cues, the separate ending pair each has four. Probing the existing films with game-media-post 0.26.0 confirms 849 and 501 frames, square pixels, 30 fps, BT.709, stereo AAC and English-default plus Chinese text tracks. The bundled FFmpeg preflight lacks some optional filters. The probes succeeded and no new encode, image grading or automatic pass is claimed. The prior low-motion warnings and release hold remain on record.

There is no playable camera handback, account state, access check, asset import or platform release in this review. The original source register and casting restrictions remain in force. Record three independent, unprompted accounts and real-device results separately in [the moderator’s notes](../first-view.md). The original ten checks remain open where evidence is missing.
