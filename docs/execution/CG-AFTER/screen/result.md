# CG-AFTER-SCREEN · Local screening controls

The generator has been checked with both assembled films. The lead owns both final MP4s, the completed screening document, its review and the decision to adopt a cut. The tool does not authorize game integration.

## Build and verify

From the project root, once both edits, both language tracks for each edit and the review PDF are present, run each command separately.

```
python3 docs/execution/CG-AFTER/screen/build.py
```

```
.venv/bin/python -B docs/execution/CG-AFTER/screen/check.py
```

Open `docs/execution/CG-AFTER/Review.html` locally in Chrome. The build uses Python's standard library and writes just that file. Keep `AfterTwoTaps.mp4`, `private/LastSeat.mp4` and `AfterTwoTaps.review.pdf` in their relative locations. The generator embeds the four original SRT tracks and the editable CSS and script. Rebuild after changing them. The optional check uses Playwright with local Chrome and no network. A successful run prints PASS for both desktop and touch. It checks the assembled edits against their full-length frame maps, including frames 191, 222, 794 and 825.

## Viewing choices

The initial view withholds the shot list, action descriptions, shot boundaries, contact buttons and PDF. Exit blind viewing to see them without interrupting playback. Both the separate ending and the illustrated PDF have explicit spoiler labels. The opening view makes no request for the ending. Choosing the ending replaces the video node and resets the picture, caption and timecode. Local files remain accessible outside the viewer.

The English, Chinese and off choices affect the gutter below the picture. Both opening cues of the separate ending have a caption-only note. Native MP4 text tracks are disabled on arrival, change and playback. Timecode is HH:MM:SS:FF at 30 fps, starting at zero. Click the numbered contacts to park at the centre of each picture sample. R01–R06 divide one take for inspection. Full playback from zero includes the audio head. Space and arrows work outside focused controls. Copy uses the local clipboard on request, with manual selection when unavailable.

## SCREENW · Landscape revision on 25 December

At baseline `1c224e1f`, the ordinary 844 × 390 view placed the image bottom at 532 px, subtitles at 606 px and the controls at 727 px. The revised layout places the controls beside the film in short landscape windows. Captions stay below the image. The index and review notes use the normal page scroll. Short landscape full-screen mode also uses a side column so the image can grow. The same build and verification commands above apply.

Measurements below are CSS pixels from the top of the ordinary viewport, rounded to the nearest pixel. Both films and both viewing modes returned the same bounds for the opening English cues.

| Window | Picture width | Picture bottom | Caption bottom | Control bottom |
| --- | ---: | ---: | ---: | ---: |
| 568 × 320 | 309 | 236 | 312 | 303 |
| 667 × 375 | 407 | 291 | 367 | 330 |
| 844 × 390 | 434 | 306 | 382 | 338 |
| 1024 × 540 | 682 | 445 | 521 | 408 |
| 320 × 568 | 296 | 304 | 384 | 558 |

Chrome 159.0.8154.113 on macOS 26.5.2 passed the desktop, touch and rotation runs with the assembled 849- and 501-frame files. The five sizes above covered the two films in blind and review modes, with the two-line English and Chinese opening captions, the ending's unvoiced label, touch stepping, keyboard arrows and 44 px minimum targets. Additional checks covered full-screen entry and exit, speed, playback, shot boundaries, returning from the index to a contact, rotation at frame 191 and the four actual contact frames 191, 222, 794 and 825. The reviewer saw only three local URLs per run. Chrome reported zero native text tracks on these files, so the test separately verified disabling a late subtitle track. Physical handsets and other browser engines remain untested.

The SCREENW browser sessions exited before removal of the child-only generated page and screenshot directory. The main checkout's document was untouched. The tested page can be regenerated from the unchanged builder and script plus the revised inputs below.

```
8063f80d4f261decca118f8bd0a8b4b107075f3c40904c6c1aade5d5041eb51c  screen/check.py
fbb4c0e14367f947ee7a1cc427b9e9a7e744d4acea4dd9b3230a5ba89eb393a0  screen/template.html
9d670c3a6e8d5da955587ef2c1c99566dff0dd42f97bcc0fc196c3da7bfc20cc  screen/screen.css
a3a82fac0d602663526cc870354253bf3765ef44eaacd0fcacf09a6707ad84e4  Review.html
e587dd6e23aeb639e6968c2fabcb39a49a4f394f94be0e6f2c5da79ca7136bfe  AfterTwoTaps.mp4
1e88b4999d26ad9d2d5e730b3660a26eab967d81e3acb1d4b7e6d8dcdf7b7150  private/LastSeat.mp4
```

## Original short-clip evidence

- Tested on macOS 26.5.2 with Chrome 159.0.8154.113. The sole media fixture was the read-only 4.1-second, 123-frame F09 clean clip. Temporary links pointed both roles to that clip. Test captions and compressed jump points 26, 32, 116 and 120 exercised the same viewing logic. The original 849- and 501-frame tables were independently checked in the built data. Both actual ending SRTs parsed with the expected four cues. Deliberately overlapping cue data was rejected before any write. An incorrect clip duration disabled playback and showed a warning.
- Both mouse/keyboard and simulated touch passed. Chrome's presented timestamps matched the target samples at every test contact, shot start and preceding frame. Tested half-open boundaries, play and pause, both speeds, first and last frame limits, slider, mute, focus protection, caption switching, unvoiced indicators, manual timecode copy and repeated film changes. One video remained after each change. All three requested URLs were local. The fixture exposed no embedded text tracks. A late browser subtitle track forced to showing was disabled automatically.
- An initial 1366 × 768 check found controls below the fold. Revised the deck size and raised the timeline hit area to 44 pixels. A test-only string evaluator conflicted with the document's content policy. Function predicates now work with the original policy. The final runs passed for 1366 × 768 desktop and 390 × 844 simulated touch. Additional layout checks from 320 × 568 to 2560 × 1080 showed the full 16:9 picture and controls with no horizontal overflow. Visually inspected desktop, phone and full-screen captures in both viewing modes. No physical handset, final encoded presentation, native MP4 subtitle availability or human comprehension was certified here.
- All browser sessions and commands exited. Removed the registered `tmp/checks/CG-AFTER-SCREEN/` directory and verified the original F09 clip remained intact. No game, SDK, video, source scene or original subtitle was modified. The inherited historical LFS font status was left untouched.

## Original short-clip source fingerprints

SHA-256 for the tested inputs follows.

```
cd1d9ec2fe287f501ccb8b7caee5755e5ce029f693cc29afbf4ea1b1540cfc2f  build.py
e4b3e4c99553550cf7f99e670039b0b99b65c88f117e1d74bb0cf1bad5e203b7  template.html
c2c56d06789ae2ca3c6e7bb55cadc56ab74bb8d72468c18662c1bc7f250f1c72  screen.css
c01612fe67b998bdcd3db6e81fa5bc12c99340c674e04238f14612c6872a9e4a  screen.js
dc28accb6dc3f8a7d6e4bf3c02b0022d783eb075d3cfd58b075f5f0f4220ebfe  check.py
```
