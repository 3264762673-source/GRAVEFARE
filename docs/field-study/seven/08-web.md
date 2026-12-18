# Spanwatch • Browser and input checks, 16 December

These runs use the [16 December build](07-build.md). The browser runs unpack
the actual Web ZIP and load the WebAssembly game over loopback. The separate
engine checks mount each PCK under the native Godot renderer. All runs took
place on an Apple M2 Mac. These results cannot establish performance, colour
reproduction, touch latency or audio quality on a phone.

## Browser controls

Chrome 159.0.8154.59 ran in a fresh Playwright 1.64.1 context for each
case. The [driver](../../../tests/induction/field_greyline_web.py) requested
mobile touch, device scale 1 and English. External requests and service
workers were blocked. The inset cases requested 34 CSS pixels on each side
and 12 below. The driver read the actual canvas rectangle and operated
the game through visible controls. Each run loaded the same 20 pack chunks
and WebAssembly binary under cross-origin isolation.

| Run in `tmp/answer/browserQA/` | View | Inset canvas | Checks | Aim rim | Scope rim | Menu, s | Tap to first caption, s |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| day24PhoneCut | 844 × 390 | 775.98 × 358.58 | 75 | 46 | 92 | 47.922 | 42.068 |
| day24PhoneFull | 844 × 390 | Full | 68 | 53 | 93 | 12.920 | 6.466 |
| day24NarrowCut | 640 × 360 | 572 × 321.75 | 75 | 45 | 98 | 12.943 | 6.393 |
| day24NarrowFull | 640 × 360 | Full | 68 | 52 | 100 | 12.895 | 6.359 |
| day24WideCut | 1280 × 720 | 1212 × 681.75 | 75 | 53 | 97 | 13.178 | 6.720 |
| day24WideFull | 1280 × 720 | Full | 68 | 53 | 100 | 13.283 | 6.736 |

All 429 checks passed. The six reports and 282 PNGs agreed on state names
and dimensions. The silver Aim control and the warm outer ring each use
128 angular samples. The minimum counts required are 39 and 65. The smallest
gap between outer and inner counts while zoomed was 83, above the required
23. For inset runs the driver scores a projection of the safe rectangle.
The PNG files retain every physical pixel, including black margins.

The sequence starts in Belfry, loads Foundry, then returns to Belfry.
It covers the following transitions.

- Touch outside Skip during both calls, rotate to portrait, restore the
  timeline and skip early. In play, restore the same ammunition after rotation.
- Check the next item, switch to the sniper, hold Aim, release and repeat
  through focus loss. Confirm Aim disappears with the saw and rifle.
- Hold fire to automatic reload, cancel the contact and check the reserve.
  Move and fire together, release the contacts, swipe to look and dash.
- Pause from touch and keyboard, resume by touch and change chapters.
  Check fresh ammunition on return and look for a lingering cooldown overlay.

At 640 × 360 the two-line objective, route marker and bottom instruction
remain inside the inset frame. The lower instruction sits close to the
status panels. At 1280 × 720 the boiler grille, steam and the reflected
floor light can be distinguished behind the dials. See `belfry_entry.png`,
`scope.png`, `two_contacts.png`, `foundry_entry.png` and `return_entry.png`
inside each run folder. Both films advanced and all 18 audio clock checks
passed. A clock check alone cannot identify a voice in the mix.

The first row took unusually long. Menu time starts at driver creation.
The second interval runs from the recorded first station tap to the first
recognised caption. Both include polling and screenshot overhead. They
measure waiting time on this local machine. They do not measure frame
pacing or identify the cause of the delay.

## Paired browser views

To check the slow launch, four more runs used 844 × 390 with the same
insets, Chrome version, WebAssembly binary, driver and default settings.
They started from fresh browser profiles on the same computer, with
no cache purge at the system level. The reference was the issued ZIP
with SHA-256 `e7e78ac9022556b61c8324082dc9c29842f92aabb61078d56e36254b1f167c2f`.
The two inside runs use that reference. The outside runs use the candidate.
All four passed the extended 75-check sequence.

| Run order | Version | Menu, s | Tap to caption, s |
| --- | --- | ---: | ---: |
| day24RepeatCut | Candidate | 13.179 | 6.604 |
| day24RefA | Reference | 14.511 | 15.134 |
| day24RefB | Reference | 13.089 | 6.087 |
| day24RepeatB | Candidate | 12.896 | 6.405 |

Neither repeat reproduced the initial candidate delay. Keep that first
result in the record. There were too few runs to infer a launch speed
improvement. These timings are separate from the first quality change
and the post-pause scan in the [build review](07-build.md).

The table below gives the 10th and 90th percentiles of display luma,
pooling both runs for each version. The reader uses 0.2126 R + 0.7152 G
+ 0.0722 B on the original 8-bit screenshots. Each rectangle lists left,
top, right and bottom in pixels. Right and bottom are excluded. The first
four use `return_entry.png`, the fifth uses `foundry_entry.png` and the last
two use `foundry_film_landscape.png`.

| Region | Rectangle | Reference P10 / P90 | Candidate P10 / P90 |
| --- | --- | ---: | ---: |
| Belfry lamp and frame | 242, 168, 270, 200 | 33.26 / 159.36 | 40.90 / 126.86 |
| Brick above the sign | 138, 65, 237, 128 | 63.08 / 141.44 | 60.25 / 133.40 |
| Striped barrier | 291, 181, 366, 210 | 17.45 / 75.31 | 19.81 / 70.63 |
| Case front | 387, 229, 423, 248 | 21.23 / 73.55 | 28.41 / 83.51 |
| Foundry left lamp | 133, 100, 156, 126 | 57.69 / 238.83 | 58.73 / 238.68 |
| Seven's torso | 480, 124, 550, 215 | 3.22 / 63.75 | 14.49 / 64.34 |
| Far left window | 36, 128, 150, 195 | 49.93 / 177.17 | 49.90 / 179.88 |

The first three rectangles each reproduced exactly within a version.
At the Belfry lamp the frame gained detail while the bright part dimmed.
The brick darkened, and the case front brightened. The near Foundry
lamp remained nearly unchanged at the bright end. In the Foundry call,
the shadow on the torso is more legible. The highlight and window
changed much less than the dark side. In the Belfry opening, the torso
rectangle at 497, 122, 557, 209 gave 1.94 / 97.81 on both versions.

These are observations about specific screen regions. Geometry, pose
and moving steam also affect the pixels. The Foundry frames were taken
between 5.09% and 5.81% of the call. The browser driver cannot certify
the internal quality tier. For attribution, use the fixed-tier poses,
actor masks and empty backgrounds in the [exposure check](../../../tests/seven/day_exposure.md).

## Matching English speech in the Web mix

Three separate candidate runs played the two openers all the way to
the gameplay HUD. An external Playwright test tapped the local page's
Web Audio connections to the destination. A parallel AudioWorklet
captured samples at 48 kHz with zero outputs. It recorded no microphone
or other application. The game, launcher and ZIP stayed unchanged.

For each chapter the reader averaged the stereo channels, resampled
to 24 kHz and searched the complete capture for the four English WAV
masters in [story order](../../../game/induction/last_train_story.gd).
The thresholds were 0.65 or higher for each normalized correlation, no
overlap and less than 0.25 for every line from the opposite opener. The
measurement establishes line identity in the mixed game audio. It cannot
isolate the ends of quiet words under the score or measure speaker output.
The separate [dialogue test](../../../tests/seven/day_dialogue.py)
checks individual line endings on the isolated voice bus.

| Browser run | Matched lines | Lowest match | Highest wrong line | Highest sample in L or R |
| --- | ---: | ---: | ---: | ---: |
| day24StereoEN | 8 | 0.95468 | 0.16031 | 0.71211 |
| day24StereoZH | 8 | 0.94680 | 0.15740 | 0.75497 |
| day24DualEN | 8 | 0.94728 | 0.15815 | 0.77365 |

In the second run `?language=zh` changed the HTML progress display. The
game itself still displayed the English captions and controls seen in
`belfry_cue.png`, `foundry_last.png` and `foundry_entry.png`. The
[SDK language contract](../../../addons/gamewave_sdk/docs/i18n.md)
requires a host context for Web game language. This run did not test
hosted Chinese subtitles. The separate Mac launcher requests them
through a native argument.

The first, mono-only probe `day24ListenEN` found four samples above full
scale in Belfry. To investigate, `day24DualEN` recorded the same signal
through two parallel channel conversions. Chrome reported an explicit
two-channel speaker destination. The upstream mix reached six channels.
With the destination's stereo layout there were zero overs in either
chapter. The additional one-channel conversion peaked at 1.08863 and
1.07624, with ten and two overs respectively. It produced about 1.405
times the level of the stereo average. Retain that warning for mono
testing. No gain changes were made to the verified stereo mix. These are
sample peaks, with no claim about intersample peaks or physical phones.

## Launching the unpacked app

Extraction of the Apple Silicon ZIP with `ditto` preserved all 21 files.
The hashes and permission bits matched the staged app, including the
launcher, runtime, game data and licenses. The unpacked PCK matched the
World build. Strict deep signature verification passed. Both the default
launcher and `Chinese Subtitles.command` ran for 240 frames with separate
temporary homes, a dummy audio driver and no engine diagnostics. The
startup check establishes successful launch. It cannot verify a complete
run, speech, or the text shown after launch.

Local evidence for this build is under
`tmp/seven/day24/axle/inputs.7xxdpelx/verify.7tfimL`. See `browser9.log`,
`paired9.log`, `inputs9.log`, `unpacked.json`, `zip-signature.log` and the
two `day24App*.log` files. The browser run folders contain the original
screenshots and `report.json`. The sound runs also contain PCM and
`levels.json` or `dual.json`. The temporary readers are in the parent
of the evidence directory, outside the game and its packages.
## Mounted control and recovery checks

The `day24Input7xx` reports under `tmp/answer/packQA` cover both shipped PCK
formats. The runner checked each client against the archives before play.
It kept external drivers and fresh profiles away from player data. Each
client passed 830 checks at 844 × 390 with a fixed 60 fps simulation. The result files and engine logs matched their recorded hashes.
These fixtures exercise behaviour under scripted input.

| Fixture | Checks per client | What passed |
| --- | ---: | --- |
| [Quay](../../../tests/induction/field_quay.gd) | 230 | Loading progress, station touch targets, veil and camera handoff |
| [Valve order](../../../tests/induction/field_foundry_checkpoint.gd) | 88 + 91 | Upper then lower, and lower then upper, with a death and restore at each valve |
| [Actions](../../../tests/induction/field_actions.gd) | 50 | Next item label, scope only on the sniper, automatic reload, contextual Execute and Dash |
| [Recovery](../../../tests/induction/field_economy_recovery.gd) | 181 | 24 pickups and restoration from depleted supplies at four checkpoints |
| [Gestures](../../../tests/induction/field_phone.gd) | 37 × 2 | Swipe travel, corrections, movement, handoff, simultaneous aim and fire, interruption |
| [Buttons](../../../tests/induction/field_phone_actions.gd) | 58 × 2 | Tap buffering, cancellation, reload after pause, melee swap and finisher commitment |

A 48 × 12 swipe moved the view by 0.222436 and 0.055609 radians on its
two axes. Splitting the input into four packets, 24 packets or six frames
changed that vector by at most 4.61 × 10⁻⁸ radians. Both maps and both
clients returned identical gesture and recovery records.

The button fixture holds the mission, clears other enemies and presents
one staggered target. A touch on Execute commits once despite a drag on
that dial, a second finger looking around, a step back or a swap attempt.
The checkpoint fixtures place the player at selected stations and induce
deaths. See the [campaign runs](../../../tests/seven/day_routes.md) for
ordinary movement, combat and frame timing.

## Repeat from a prepared checkout

Set `RELEASE` to the World build directory and `ARTIFACTS` to the directory
holding both archives and the unpacked app. Use a fresh tag each time and
run the browser and native processes serially. The browser command below
covers the narrow inset case. Omit `--notch` for a full screen.

```bash
tag="screen-$(date +%Y%m%d-%H%M%S)"
PYTHONPATH="$PWD/tools" .venv/bin/python -B tests/induction/field_greyline_web.py \
  "$ARTIFACTS/Spanwatch-Web.zip" --tag "$tag" --mode extended \
  --size 640x360 --language en --notch --timeout 75
.venv/bin/python -B tools/field/greyline_pack_check.py "inputs-$tag" \
  --release "$RELEASE" --artifacts "$ARTIFACTS" --godot "$GODOT_BIN" \
  --client both --lang en --cases quay checkpoints actions gestures buttons recovery
```

Require both result markers with zero failures, inspect the reports, and
match the pack digests to the build being checked. Inspect the real
screenshots for small text and placement. A detector can find a button
that is still too small for a thumb.
