# FIRST · Local verification · 26 December 2026

The test used branch `codex/cg-after-first-1226`, based on `141594c7`, with the existing frozen film and two subtitle files. The script checks the source hashes before writing `../FirstView.html`. The generated page needs just the adjacent original MP4. The two original SRT strings are embedded byte for byte after JSON decoding. Only the director fragment changes the display of cue 10.

## Reproduce

From the project root, run these two commands separately with the project Python environment, Playwright and local Chrome. The test runs both 28.300-second screenings and four director takes in real time. Look for `FIRST_VIEW_RESULT passed`.

```sh
.venv/bin/python -B docs/execution/CG-AFTER/first/build.py
.venv/bin/python -B -u docs/execution/CG-AFTER/first/check.py
```

For the child run the same main Python executable was invoked by absolute path in the isolated checkout. The optional `--capture` flag writes review screenshots only to an existing task directory at `tmp/checks/CG-AFTER-FIRST/`. The ordinary test creates no screenshots.

## First viewing

The offline browser was Chrome 159.0.8154.113 on macOS 26.5.2. The desktop run used Enter and clicks. Three smaller windows used Playwright touch emulation. The test started with no title of the film, frame, story prompt, question, link, timeline or automatic playback. English was selected. Chinese and captions off were selectable. Only the local HTML and MP4 were requested on valid runs. The browser exposed zero native text tracks for this MP4 and disabled a test subtitle track set to showing after load.

CSS pixel measurements during the longest two-line opening cue follow. The text boxes use DOM ranges across the two rows. Both languages used the same 16:9 picture bounds. The text remained below the picture and all on-screen controls were at least 44 pixels in each dimension.

| Viewport | Film | English text | Chinese text |
| --- | --- | --- | --- |
| 568 × 320 | 434.00 × 244.13 | 215.72 × 39.47 | 214.20 × 40.19 |
| 844 × 390 | 565.33 × 317.98 | 215.72 × 39.47 | 214.20 × 40.19 |
| 390 × 844 | 366.00 × 205.88 | 215.72 × 39.47 | 214.20 × 40.19 |
| 1366 × 768 | 1023.13 × 575.50 | 352.02 × 63.41 | 340.38 × 63.72 |

An earlier desktop pass found 4 px of document overflow and a 2.02 px vertical shift when a two-line caption cleared. Reserving two full lines removed the overflow. The complete playback checks compare image position in the opening and a caption gap. The earlier SCREENW record lists 309 and 434 pixels of picture width in the two landscape windows. The first-view page has 434 and 565.33 pixels respectively.

The uninterrupted English playback and the Chinese playback with touch pause and Space resume both started at 0.000 s at 1× with sound enabled. Both reached the native ended event at 28.300 s with 848 live frame callbacks after the initial frame. The Chinese run resumed at the measured pause position of 0.283388 s and was marked interrupted. Both screenings showed all 11 cues. No user seek operation was exposed. A test-only external seek skipped to the end and triggered the incomplete-viewing error. Other injected faults covered missing media in both views, invalid duration and deferred preload. The manual load button recovered the deferred case.

The neutral end screen appeared before the three exact questions. Only the host action showed the fields. Synthetic strings with spaces, punctuation and line breaks were preserved. A click sent plain text to the test's in-memory clipboard double. With clipboard access unavailable, the manual field contained the same text. Cancel preserved edits. Confirming next viewer cleared them and reset the subtitle choice. Attempting to change the URL fragment with uncopied edits prompted before discarding them. Both cancel and confirm were tested. No answers remained in the director view or on returning to the neutral entry. Browser local and session storage stayed empty. Tests used no participant data, wrote nothing to the system clipboard and establish no audience interpretation.

## Director comparison

Only `FirstView.html#compare` selects this view. An initial callback at f669 supplies the still image. The browser sometimes skips the duplicate f669 callback when seeking back to the same frame. The page now reuses that verified frame at the start of each take. The comparison draws decoded frames at 1920 × 1080 on a surface of the same dimensions, then fits it to the screen. The movie remains unchanged. The blind screening uses the native video element directly.

An early pass received f792 before the media clock crossed 26.400 s. A separate test of the first timer guard reached 26.402301 s. The current page only draws f669–791, keeps the last in-range frame, and schedules pause and mute about 6 ms before the media cutoff. The test observes actual frame callbacks, draw calls and the pause event. Each take was manually started at 22.300 s, unmuted at 1×. No automatic replay occurred.

| Run | Order | Last callback | Last displayed | Pause clock (s) |
| --- | --- | ---: | ---: | ---: |
| English touch | A first | 791 | 791 | 26.394569 |
| English touch | B second | 791 | 791 | 26.395075 |
| Chinese desktop | B first | 792 | 791 | 26.395011 |
| Chinese desktop | A second | 791 | 791 | 26.394229 |

The four takes verified A retaining all of cue 10, B changing phrases between f713 and f714, and the final phrase visible on f754 and absent on f755 through f791. The authored blank interval is 25.180–26.400 s. B remains a separate timing proposal. These observations establish browser frame and clock behavior on this machine. Device audio output, sample-accurate stops, playback under heavy load, physical phones and other browser engines remain unverified.

## Tested SHA-256 values

```
2232fda99416e2e454b8fc7bc1e4056293fb97445dcebdf4048ff018ce49b5d7  ../FirstView.html
e587dd6e23aeb639e6968c2fabcb39a49a4f394f94be0e6f2c5da79ca7136bfe  ../AfterTwoTaps.mp4
2bfc833550a22938a02b773e0da203f65bfd4e9a17f23482db619548afeb586a  ../conform/AfterTwoTaps.en.srt
f4cf290985af696daf6ad262043c808bc6a48e53324c5c51654170c39f7bd49f  ../conform/AfterTwoTaps.zh.srt
c481e49d8cfd87b39e1a13d1b26be85be65cb324cc9fbe4e4d14625774871805  build.py
a27372d91b515a0c851917059b6569367f80a42416b480eb99bb6684682cfb82  first.js
5dad761682ae33e40559228f1d54961daa4b96c8ca1333f5a34992ba1b6b6b3e  first.css
3545bc482f8008c09e1e5f146bc4417683b31a0c5222afb6889a5d2f229e752c  template.html
ee50b43576069cd736c0af01d082289a5ea6e5e00b9f9a63680a34bff599ddd3  check.py
```

The final run printed `FIRST_VIEW_RESULT passed`. Screen captures were inspected for the film, subtitle band, controls, static F09 view, both treatments, end card and host form. The child build and captures were removed after the local browser sessions exited. The lead assembles the review page in the main checkout.
