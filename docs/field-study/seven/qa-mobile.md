# Mobile Web checks for Spanwatch

Play in landscape. Start with an ordinary screen, then repeat with a cutout.
The Web shell fits the whole game rectangle inside the safe area. The projected
scene, letterbox, title menu and controls keep one aspect ratio. The tradeoff
is a narrow black border and slightly smaller buttons. A player can increase
button size in Settings. Godot maps touches through the canvas bounding box.
The shell adds no second input handler or in-game JavaScript.

## Packaging

A disposable Web import enables mobile texture compression before the regular
two-pass theme and font import. It leaves both desktop codecs and the artist's
original import records alone. The Web archive gate pairs each block-compressed
texture by source and hash. In the comparison run the original client had 72
desktop textures without mobile equivalents. The revised one had 72 pairs.
The gzip payload increased by 25,723,942 bytes from 136,083,749 to 161,807,691.
This is the cost of distributing one archive. Uncompressed PCK size increased
from 155,861,616 to 193,119,160 bytes. These are measurements on the paired
builds before the final content changes. The mobile setting is documented in
[Godot's Web exporter](https://docs.godotengine.org/en/stable/classes/class_editorexportplatformweb.html#class-editorexportplatformweb-property-vram-texture-compression-for-mobile).
The presence of a format in the pack does not establish the GPU's active codec.

## What changed on screen

1. The exported radio subtitle strip originally lost its right anchor during
   binary conversion. The film and review strip now use the full rectangle
   preset. The mounted-pack test checks all 32 lines across both routes.
2. A shell-only probe originally gave an optimistic result. On the full player
   Godot also wrote the left and top inline. The left inset was 17 CSS pixels
   against the requested 34. The page now accounts for those inline styles.
3. At 844 × 390 the mobile-sized glass lost part of its warm outline during
   browser scaling. The perimeter and silver control rim now carry more width
   while the central gap remains unchanged. In the same pose the measured
   warm arc increased from 53 to 91 of 128 directions. The minimum for this
   test stayed at 65. The aim button passed its original test of 39 directions.
4. At 640 × 360 the timeline faded into the lower edge. The cut script had
   been writing a three-unit bar on every frame. Its six-unit replacement
   stays fixed within the lower matte. The manual and automatic line markers
   sit above it. The mounted Web run passed 1,687 checks including a bar
   position test for each spoken line and eight unvoiced cards.

## Cutout run

The browser requested 34 CSS pixels on each side and 12 below. The three
English runs include portrait holds, restoration of a running call, two
contacts, release and cancellation, automatic reload, loss of focus, a trip
to Foundry and a return to Belfry. The Chinese route used English audio.
The test captures full screenshots and checks the physical rectangle and
touches. It samples a copy of each frame in game coordinates for consistent
colour tests. No engine variables are read by the browser driver.

| Trial | Raw viewport | Fitted canvas | Silver arc | Bronze arc | Checks |
| --- | --- | --- | --- | --- | --- |
| safeNarrowE | 640 × 360 | 572 × 321.75 | 45 | 98 | 75 |
| safeMidE | 844 × 390 | 775.98 × 358.58 | 46 | 91 | 75 |
| safeDeskE | 1280 × 720 | 1212 × 681.75 | 53 | 98 | 75 |
| safeLocalE | 844 × 390 | 775.98 × 358.58 | — | — | 38 |

These cases used desktop Chromium 158.0.8127.108 on Apple M2 and a locally
served Web candidate with PCK SHA-256
`91329a4d2e311640a62ed05cf2dc3874a85d9d9c2f18df3f26b68145144a32b4`.
The independent HTML test checked 90 combinations on both source and archive.
It includes left, right, top and bottom obstructions, plus full-screen
landscape, portrait and tablet sizes at device scales from 1 to 3.

## Repeat on a release

Use the project Python environment with Playwright and Pillow. Supply the
path to a Chromium executable with `--chrome` on other machines. Use a fresh
tag for each run. Keep a second run without `--notch` for the ordinary layout.

```sh
python3 tests/seven/cutout.py --archive export/Spanwatch-Web.zip
PYTHONPATH=tools python3 tests/induction/field_greyline_web.py \
  export/Spanwatch-Web.zip --language en --size 844x390 --mode extended \
  --tag fresh_cutout --notch --timeout 75
```

Review `belfry_film_landscape.png`, `sniper.png`, `scope.png`,
`two_contacts.png` and `return_entry.png` in the run's
`tmp/answer/browserQA` directory. Physical tap comfort, Safari's changing
address bar and gesture region, memory pressure, heat and audio output remain
device checks. Test a phone over a secure origin with cross-origin isolation.
