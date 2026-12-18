# Grey Line thumb controls

The player needs to recognise what the next press will do, even with a finger over the action icon. The field buttons keep the original circles, hit tests, order, labels, focus handling and controller. The changes are in the field branch of [the button painter](../../game/hud/circle_touch_button.gd). None of the SDK menu widgets represents a live combat control. The existing game HUD and its theme font remain in place.

- Amber marks the two attack actions. Side tabs distinguish the primary action. An aimed reticle changes to a toothed blade on a swing and a skull on a red ground for an offered finisher. The verb remains visible.
- The glazed blue button shows the silhouette and name of the actual next slot. Its paired chevrons occupy their own space. The hand and the scope still follow the controller's visibility rules.
- Steel double arrows indicate the dash. The reload mark is grey at rest and amber on a low magazine. A cyan arc with a white head shows elapsed time on reload, dash and melee. It follows the existing timing values. Long labels move toward the wider centre of the circle.
- The first pass superimposed the press flash on the progress ring. In English at 640 × 360 it crossed the last letter of Reload and made the total charge ambiguous. During a charge, feedback now enlarges the moving bead and brightens the face, leaving the unfilled part of the ring dark.

[The sheet](../../game/greyline/dials/phone_dial.gd) contains eight finishes and eight glyphs. It rasterises once into a shared 512 × 512 texture with mipmaps on first field use. The script keeps this texture available between missions. A 1280 × 720 desktop sample took about 2 ms for the initial call. The camera and simulation do not participate in icon drawing.

## Reproduction

Use the normal prepared and imported Godot checkout. Run the [inspection](field_dials.gd) with a rendered window and an empty profile for each size. Do not pass a real save directory. A missing result marker or an engine error invalidates a run.

```bash
set -eu
mkdir -p tmp/answer
for locale in zh en; do
  for size in 640x360 844x390 1024x768; do
    folder="$(mktemp -d "$PWD/tmp/answer/dial-${locale}-${size}.XXXXXX")"
    mkdir "$folder/home"
    HOME="$folder/home" CHECK_OUT="$folder" "$GODOT_BIN" --path . \
      --resolution "$size" --audio-driver Dummy --disable-vsync --fixed-fps 60 \
      --quit-after 5600 --script res://tests/induction/field_dials.gd -- \
      "--language=$locale" --v2-seed=54 > "$folder/log" 2>&1
    grep '^FIELD_DIALS_RESULT checks=236 failures=0$' "$folder/log"
    if grep -E 'ERROR:|WARNING:' "$folder/log"; then exit 1; fi
  done
done
```

The test boots the normal client and opens both chapter entries. It injects real viewport touches to cycle all three slots, scope, hold fire and dash in the first room. The following state sheet freezes each room, drives the existing presentation setters and samples the resulting pixels in all four quadrants. It uses a 99.9% stop just before a ring vanishes. The controls are restored on return to the original campaign. The staged offer and charge samples check appearance only. [Action tests](field_actions.gd) separately exercise the live offer, execution, reload, dash and legacy guard.

Each run saves 25 frames and the canvas draw calls, primitives and image dimensions in that order. Those canvas counters include all visible HUD layers and are separate from the 3D scene budget. The validation used a Mac M2 and Godot 4.7.2 Compatibility at fixed steps, with synthetic touches and safe insets of 68, 0, 68, 24 logical units. This does not test a physical phone, a browser or sustained frame times.

## Isolated rendering comparison

The local comparison in `tmp/answer/dial/coupon2` used the old button script from the parent of `b8326e89` and the new one in one process. It placed seven circular controls on a solid background and forced 32 redraws per state. The charging sample displayed two partially filled rings. These figures describe that isolated set, not an entire room. Both the unchanged campaign controls and the restored controls matched the old pixels exactly.

| State | Canvas draws before | After | Primitives before | After |
| --- | ---: | ---: | ---: | ---: |
| Campaign | 55 | 55 | 4,788 | 4,788 |
| Ready | 61 | 21 | 4,840 | 108 |
| Charging | 77 | 39 | 6,572 | 1,474 |
| Pressed | 66 | 27 | 5,362 | 630 |
| Execution offer | 76 | 39 | 5,442 | 878 |

## Field checks on 14 December 2026

The six live runs measured 236 checks each, including 104 samples of the actual ring pixels per run. They produced 150 game images for the new design. All 150 corresponding baseline images also passed the basic frame checks. All seven button rectangles matched between versions at each size. Five out of six campaign images were byte-identical. The sixth, English at 1024 × 768, differed at 18 pixels of distant particles around the centre of the scene, outside the controls.

| Screen | Chinese | English |
| --- | --- | --- |
| 640 × 360 | meterCn | gSmall |
| 844 × 390 | gZh | meterWide |
| 1024 × 768 | meterTablet | meterIpad |

The table identifies local capture directories under `tmp/answer/dial/`. For the comparable older views, replace `meter` or `g` with `before`. The concurrent lighting and navigation changes make full-frame performance comparisons unsuitable. Use the isolated comparison above for button geometry and draw counts.

Live checks at 844 × 390 also covered [the 50 action checks](field_actions.gd), [82 simultaneous touch and interruption checks](field_touch.gd) and [281 English layout checks](field_legibility.gd). During a live close-range offer, the finisher incremented the execution count by one while the shot count and magazine stayed unchanged.

[The buffered action suite](field_phone_actions.gd) passed another 57 checks per chapter for focus loss, portrait interruptions, pause, owner changes, automatic reload and release after a finisher offer. Use `chapter=1` or `chapter=2` after the Godot user-argument separator to replay those checks.

The two new scripts passed the offline formatter and linter. The separate offline project build stopped at the existing native WebRTC extension's unavailable API description. The rendered checks above loaded the game scripts directly.
