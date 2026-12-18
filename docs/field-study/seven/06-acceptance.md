# Spanwatch • Belfry and Foundry

## Play the 16 December build

**[Open the film and downloads](spanwatch.html)** to jump to any of
18 scenes or 30 English lines and step through a contact frame by frame.
The [final verification](16-delivery.md) covers both playable archives,
the movie, the eight original stills and the two comparison viewers.

[Mac app](../../../export/Spanwatch/Spanwatch.app) · [Mac ZIP](../../../export/Spanwatch-macOS-arm64.zip) · [Web ZIP](../../../export/Spanwatch-Web.zip) · [Gameplay](../../../export/Spanwatch-Gameplay-EN.mp4) · [Eight screenshots](../../../export/Spanwatch-Stills.zip) · [Compare 16 views](../../../export/Spanwatch-Before-After.html)

- On Apple Silicon open `Spanwatch.app`. Its Godot 4.7.2 debug runtime
  has a local ad hoc signature and no notarization. The default text
  and speech are English. For Chinese text with English voices, use
  `Chinese Subtitles.command` beside the app.
- For a local browser session, extract the Web ZIP and open
  `Play Web.command` on a Mac with Python 3.9 or later. A phone browser
  needs HTTPS, cross-origin isolation and WebGL 2. The local language
  query changes the loading page. The game needs host language context.
- The [Godot project](../../../README.md) and local
  [World export](../../../export/seven-rc1) are available separately.
  We left the existing saves and settings in place. No build was
  published to a host.

The [mobile brief review](15-mobile-review.md) maps five impact
comparisons and six lighting comparisons to the measurements,
original images and open hardware checks. Inspect the
[first frame of each switch](14-controls.md), the return from Execute
and the [smaller surface highlight](14-controls.md#local-light-on-a-moving-character).
One [older turn check](turn-test.md) remains below its minimum on
the 844 × 390 layout. A separate test using the same fraction of
available screen width passed in both chapters.

## Inspect the lighting and models

Use the [offline comparison](../../../export/Spanwatch-Before-After.html).
Choose a view, tap Compare, then drag across it. Zoom keeps the detail
in view. Each pair uses the same camera and quality setting. The labels
identify the development stages or isolated lighting changes in that
pair. The [eight unretouched stills](../../../export/Spanwatch-Stills)
come from the new gameplay film.

| Place | What to look for | Measured change |
| --- | --- | --- |
| Belfry entrance | The lamp rim remains visible beside the dimmer emitter. | In a matched browser crop the 90th percentile of luma fell from 159.36 to 126.86. The 10th percentile rose from 33.26 to 40.90. |
| Bridge and yard | Look along the turnover of the crate corner, the open links and the edges of the controls. | Thirteen distinct yard resources total 27,840 triangles, up from 7,638. |
| Foundry call | Seven's chest plates separate from the shadow under the collar. | The torso crop rose from 3.22 to 14.49 at the 10th percentile. Its 90th percentile moved from 63.75 to 64.34. |
| Foundry valves | Turn past the flange to see the rim, pointer and scale in relief. | The wheel and valve housings total 14,632 triangles, up from 4,648. |

These are local measurements. The [browser comparisons](08-web.md#paired-browser-views)
also show a Foundry lamp that barely changed at its bright end. In
six controlled story views, isolating the added reflection gave zero
measured change on the empty background. In the reunion shot more of
the subject still falls into deep shadow. The cab operator remains
less detailed than Seven. The [geometry inventory](geometry.tsv)
counts each distinct resource once, including alternate states.

Inspect the [relay and valve close-ups](11-readers.md) to see how
their raised edges and lit channels show progress on Low, even with
flashes and glow disabled.

Use the [ten frame pairs](field-review.html) to inspect the glove,
the pillar reflection and the space between approaching creatures.
Tap a detail to compare it at the same location in both images.
In the [lighting checks](13-sightlines.md), the darker glove pixels
gained light at every recorded pose when compared with the earlier
room shader. The brighter pixels also gained a little on most frames.
The separate floor patch behind the pier remained unchanged on all
three presets when the window opened.

## Try the contact response

In Belfry, turn while firing, release, then use Melee. Compare a miss
with a soft contact and a strike on armour. A plate checks the wrist
more sharply. With camera reaction and flashes disabled, soft and
plate hits placed the palm 4.89–7.65 pixels apart at 33 ms in the
[isolated swings](09-installed.md#contact-and-recovery-inside-both-packs)
at 844 × 390. The extra forearm rotation fell below 0.2° by 100 ms.

Hold Relay, turn, release and move behind a column. Watch the occluded
pulse and the direction of incoming damage as the armour breaks.
The [side-by-side captures](12-overlap.md) show all three swings at
the same moment during a pulse. The hand still reacts differently
to each surface. A missed swing adds no resistance.
The [impact guide](04-impact.md) covers gesture tests and resetting
the touch layout. The [lighting guide](05-light.md) lists quality
settings, material controls and inspection modes.

Fire changes to Execute beside a vulnerable target. Lift and tap again
to commit. The switch icon shows what comes next. Only Far Beacon
has a scope. An empty magazine reloads automatically if reserves remain.
Dash is available. These actions passed the [button and recovery
checks](08-web.md#mounted-control-and-recovery-checks) on both packs.

## Watch the run

The [four-minute film](../../../export/Spanwatch-Gameplay-EN.mp4) follows
a continuous scripted run of the exported Apple Silicon pack at
1280 × 720 and a fixed 30 fps. Watch the driver at 00:08, the first
contact at 00:23, the bridge hall at 01:56, the Foundry call at 02:39
and the pump floor at 03:12. The 7,509 frames span 250.30 seconds.
The [film and sound review](07-build.md#film-and-sound) matches all
30 lines on this route to English masters. Both valve orders together
cover 32 lines. The stereo browser mix stayed below full scale.
A separate [mono conversion](08-web.md#matching-english-speech-in-the-web-mix)
exceeded full scale on twelve samples. Phone speaker playback needs
a listening test.

## Acceptance and repeatability

The [build record](07-build.md) identifies the three packs by SHA-256.
The [change list](changes.tsv) covers 331 tracked files outside docs
from the previous build `a9071cd9` through `84fd3c32`. The input
snapshot also included existing local import settings, tuning and
UID files. The commit alone does not identify the package.
The [delivery checksums](delivery.sha256) cover 70 files at their final
paths. Run the following at the project root.

```sh
shasum -a 256 -c docs/field-study/seven/delivery.sha256
```

The release checks included client startup isolation and an exported
server smoke test. The [browser matrix](08-web.md) passed all 429
checks across three landscape sizes with and without simulated cutouts.
The [two full native routes](09-installed.md) passed 1,080 checks with
restarts. Both launchers also ran for 240 frames in separate temporary
homes at the final paths. The archive reader matched both final ZIPs
against their corresponding game data.

We also ran the [existing-profile test](../../../tests/induction/field_through.gd)
at the final paths. The driver wrote a version 1 settings file in a new
temporary home, finished both chapters with the lower valve first, retried
Foundry and restarted. All 491 checks passed. Nine snapshots agreed,
including the file digest, progress, controls, Medium quality and volume.
The menu still offered Belfry, Foundry and Settings. Only the test driver
entered the older campaign scene to probe save compatibility. No player
save was used.

On the Apple M2, both [96-round runs](10-sustained.md) exceeded their
frame budgets at P95. Low measured 35.683 ms against 33.333 ms over
28,608 intervals. Medium measured 20.473 ms against 16.667 ms over
57,314 intervals. The slowest intervals were 47.713 and 32.554 ms
respectively. All 1,344 scripted presses reached a drawn pose.

Earlier short runs reached 111.220 ms during relay preview and 89.099 ms at
a pulse overlapping armour break. Neither peak recurred in the
[short repeats](09-installed.md#retesting-the-two-delays). The first
paused redraw after changing quality took up to 138.695 ms. These
results leave room for first-use stalls.

Physical phones, sustained handset temperatures, touch latency, haptics,
speaker playback and hosted service behaviour remain unverified.
This delivery includes no native Android or iOS binary. The local
Storage fixture passed with an ASCII temporary path and failed with
a CJK temporary path. The platform rejected the report with HTTP 401,
so it was not submitted. See the [work log](24h.md) for the evidence.
