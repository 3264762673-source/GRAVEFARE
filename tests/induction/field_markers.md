# Grey Line destination tickets

A player turning away from a door needs to know where to turn, which object to expect and how far to walk. The artwork on the ticket follows the current target of `ObjectiveState`. This matters on the return from the bridge and along both routes to the valves, where the mission can keep the same step ID while changing its next landmark.

## Reading the marker

| Shape | Meaning |
| --- | --- |
| Tapered railway | A passage, landing or bend |
| Suspended span | The bridge or one end of an incline |
| Ball handle | The bridge lever is the current objective |
| Power ring, then shield | Start the relay, then hold the position |
| Bell | The clock is ringing |
| Horns in brass | The mission is tracking a live creature |
| Four-spoke wheel | The target is the valve itself |
| Arched doors | The maintenance hatch or final gateway |

A solid point indicates a projected target. An open chevron points towards an off-screen destination. A bent arrow asks the player to turn around. Close to the exit the ticket moves towards the jamb to uncover the station clock. The short line under the distance reports the existing relay or valve progress whenever the objective provides it.

The dark plate uses the project theme's bold objective font. The distance uses the existing rounded three-dimensional player-to-target measurement in metres. It measures the current waypoint rather than the length of a future path. The open fork in the foundry has no selected waypoint, so no marker appears there. No input control, texture, translation or additional objective state is required.

## Geometry

`game/greyline/wayfinding/route_tag.gd` draws on the existing ObjectiveMarker and EdgeArrow canvases. Both retain their mouse filters. The classic campaign still calls the original drawing code.

The solver reserves the reticle, current objective and notification panels, streak, readouts, guide, context prompt, all action slots, pause and the stick. The moving stick reserves the swept thumb radius around its actual origin. The projected target also keeps a clear centre. On a horizontal pan, the preferred marker stays above the sights. Each obstacle expands by the ticket footprint. When the preferred point is blocked, the solver visits the free intervals at its height and at each obstacle edge and takes the nearest valid point. It omits the mark if there is no free space. Rear bearings use the camera's local horizontal plane so a target directly behind the player cannot point upwards.

## Rendered checks

Run in an imported checkout after installing native WebRTC. The fixture needs a rendered viewport and a separate home directory. Here is the notched English case.

```sh
out="$PWD/tmp/answer/needle/repeat640"
mkdir -p "$out/home"
HOME="$out/home" CHECK_OUT="$out" "$GODOT_BIN" --path . --resolution 640x360 \
  --audio-driver Dummy --fixed-fps 60 --script res://tests/induction/field_markers.gd \
  -- --language=en notch=on --v2-seed=54
```

Require the `FIELD_MARKERS_RESULT` marker with zero failures and inspect the complete log. Inspect `entry`, `center`, `behind`, `moving`, `threat`, `streak`, `turning`, `terminus` and `legacy` in the screenshot directory. `result.json` records the projected target, actual distance, chosen glyph, placement and the streak text.

The fixture starts each real chapter, skips the opening, stops wave progression and stages the player and mission phases for repeatable views. It uses the actual target objects, an invulnerable player, scripted placements and a simulated floating-stick gesture. The valve is engaged through its normal interaction and advanced to 45%. The fixture also sweeps 153 projections and 120 edge directions in each of four HUD states. The desktop case omits the moving-stick sweep. Complete journeys use [the campaign driver](../../docs/field-study/greyline/through.md).

### Apple M2, Godot 4.7.2 Compatibility, 14 December 2026

| Render size | Arguments beyond the seed | Fixed simulation FPS | Checks passed | Placement probes | Mean solver time | Nominal type size |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 844×390 | `--language=zh` | 60 | 215 | 1,092 | 20.11 µs | 14.08 px |
| 640×360 | `--language=en notch=on` | 60 | 215 | 1,092 | 23.82 µs | 13.00 px |
| 1024×768 | `--language=zh` | 24 | 215 | 1,092 | 18.38 µs | 20.80 px |
| 1280×720 | `--language=en touch=off` | 60 | 204 | 819 | 6.75 µs | 26.00 px |

No protected area was crossed in the 4,095 sampled placements. The 640×360 case simulates 68 logical units inset on either side and 24 at the bottom. The English view showed “Streak ×10”. The timings include anchor selection and control inspection only. These are desktop readings with simulated mobile input. Device performance, live finger positions outside the controls and recognition by human players need separate checks.

At 844×390, the previous and current campaign frames named `legacy.png` matched byte for byte. The touch fixture passed 82 checks, the action fixture passed 50, and the English legibility fixture passed 281. The offline formatter and linter passed for the two new scripts. The separate offline project API stage remained incomplete due to the bundled WebRTC extension lacking an API description.

### Distance visibility comparison

Use `marker=baseline` only when collecting the old HUD images, with the new fixture in a separate pre-change checkout. The old HUD source has Git blob prefix `391f1bea`. Compare matching 844×390 Chinese frames from the same seed. Seven views had identical projected points and unobstructed samples under the old distance. The near gate changed during art production and was excluded.

The raster check counts rows with at least one pixel brighter than the local background by more than 32 units of Rec.709 luma on a 0–255 scale. In the old image sample the 20×12 region around the original baseline, using the newly unobstructed scene at the same coordinates as the background. In the new image sample the 36×15 interior of the strip, using its opaque fill `#06131b` as the background. This estimates the visible stroke height, with sensitivity to movement, antialiasing and threshold choice.

| View | Distance | Previous bright rows | Ticket bright rows |
| --- | ---: | ---: | ---: |
| centre of gallery entrance | 14 m | 5 | 11 |
| gallery bend | 27 m | 5 | 11 |
| creature | 5 m | 4 | 10 |
| lever | 2 m | 5 | 11 |
| low valve | 2 m | 5 | 11 |
| turning valve | 2 m | 3 | 11 |
| tower exit | 34 m | 5 | 11 |

The median increased from five to eleven rows. This is an image measurement. No user study was conducted.
