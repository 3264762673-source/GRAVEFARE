# First steel in the mill

Track Cutter now enters the picture on the first accepted draw. In Foundry that draw could still take almost two 30 Hz frames. [Delaying individual surfaces](day_switch.md#separating-the-foundry-delay) moved the delay with the small untextured edge. The larger painted body did not carry the delay.

## What to draw under the title

The opening already uses a quad in front of the film camera for Far Beacon's enamel on draw six. Foundry reuses it for a single plain StandardMaterial3D on draw seven. At that point the lens has moved to the player's location, the shutter is fully opaque, the simulation is suspended and speech has yet to start. The temporary material uses the current view model's depth compression. The post-draw callback hides the panel and restores enamel immediately. No extra geometry, light, actor, camera, ammunition change or gameplay event is needed. Belfry keeps its original sequence.

The initial comparison on Apple M2 used Godot 4.7.2 Compatibility, seed 54, fresh profiles at 844 × 390, low at 30 Hz and a 0.75 viewport scale. Each cell below contains the two runs in milliseconds. The run order was off, quad, full, full, quad, off. These short desktop runs are sensitive to process startup and host timing.

| Sample on draw seven | Title interval | Tap to first blade draw | Acceptance to first blade draw |
| --- | ---: | ---: | ---: |
| None | 478.08 / 470.71 | 73.64 / 72.17 | 43.35 / 43.39 |
| Plain quad with depth compression | 494.45 / 500.11 | 43.82 / 43.10 | 16.74 / 11.38 |
| Actual edge mesh and tinted finish at reduced scale | 493.93 / 487.69 | 47.05 / 40.51 | 16.31 / 10.87 |

All six runs retained 18 hidden draws. The biggest interval after the first draw remained on step three. The first blade was also faster with the original panel layer retained (41.84 ms in `forgeWorld7`). Without depth compression, the first blade still took 65.81 ms in `forgePlain7`. The actual edge had no consistent advantage over the simple quad. A separate low run moving the patch to the earlier film position on step four reached 49.56 ms. The selected location uses the same camera position as play.

Local diagnostics in `tmp/seven/day24` use `swatch.gd` at the source version preceding the change. The six folders are `forgeOff1/2`, `forgeMini1/2` and `forgeFull1/2`. The corresponding user arguments are `probe=none`, `probe=mini` and `probe=asset`. Only the diagnostics change the sample for comparison.

## Reproducing the integration check

Use [the isolated switch recipe](day_switch.md#reproduction) with `res://tests/seven/day_steel.gd`. Follow the same rules for the profile, saved tier, viewport, chapter, seed and clock. Require `DAY_SWITCH_RESULT` with zero failures and a clean log. For a separate input check append `interrupt quiet` to the user arguments. A touch during the covered sample and a skip attempt cannot advance the opening or select a different item on return. The quiet preferences apply to the subsequent six selections.

The [probe](day_steel.gd) observes the original dial material and visibility, confirms a single steel draw in Foundry, checks the camera and opaque shutter, and verifies that the still-hidden quad has its original material, layers and geometry at step eight and again at handoff. `result.json` includes title steps with wall intervals, the pre-draw to post-draw interval, selection receipts and poses. Use a separate fixed run with `pixels save` for images. Only the continuous clock run records durations. All timing here ends at the engine's post-draw callback and excludes physical touch, device display and sound latency.

### Turning the display

Append `rotate` to the user arguments to turn the 844 × 390 game window upright immediately after step seven. The four additional portrait draws must keep the title paused on that step with the turn prompt visible, no speech, the quad hidden and the original enamel, mesh and layers restored. The next landscape draw must continue the original sequence. The observer counts the four draws separately. Exclude rotation runs from ordinary opening time comparisons.

Before the HUD change, `steelGuard30b` in `tmp/seven/day24` combined this interruption with `interrupt quiet` in Foundry at a 30 Hz cap. All 144 checks passed with 233 observed updates. Belfry at a 60 Hz cap in `bellGuard60b` passed 136 checks with 431 observed updates. Both resumed the six selections after four portrait draws. A separate fixed 30 Hz Foundry run with `rotate interrupt pixels save` in `steelGuardPixb` passed 172 checks. The three first draws left the sight clear and exposed 7,858, 17,419 and 8,220 pixels of the selected item above the HUD.

## In-game comparison

Same host, seed, resolution, language, saved tier and cap within each pair. The three original runs at `9daff7e7` passed 119 checks each and failed the new missing-sample assertion. After integration the same scripts passed 123 checks each. The clock runs use the actual gameplay switch after a fresh chapter load. Tap to render includes the wait until the physics tick that receives the input. The next column begins at acceptance within that tick.

| Tier and cap | First blade from tap, ms | First blade from acceptance, ms | Repeat from tap, ms | Seventh title interval, ms | All covered intervals, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Low 30 | 66.78 → 46.78 | 38.10 → 16.23 | 36.38 → 35.80 | 490.37 → 490.70 | 7,277 → 7,228 |
| Medium 60 | 44.59 → 27.40 | 32.01 → 14.31 | 17.52 → 18.30 | 480.90 → 505.62 | 7,267 → 7,346 |
| High 60 | 44.15 → 22.73 | 32.13 → 10.44 | 22.34 → 21.99 | 487.50 → 503.50 | 7,285 → 7,297 |

The matching folders under `tmp/seven/day24` are `steelBeforeLow/Mid/High` and `steelFirstLow/Mid/High`. Medium and high used 1.0 scale. All six runs kept the same 18 draws. The medium title took 79 ms longer overall, with 25 ms more on the seventh draw. Keep the change for the lower initial delay on all three settings. The cost is now paid during preparation and the first response can still take longer than a single display interval. These pairs do not establish thermal stability.

The independent `steelQuiet` run with attempted interruption passed 124 checks. The blade took 36.73 ms on first use and 33.28 on repeat. Belfry medium (`steelBell`) retained its 16 covered draws and passed 116 checks without the new sample. The test profiles use dummy audio. English speech assets and timings were untouched.

## Journey with the integrated sample

At `dc7e3f71` the English menu journey ran at 30 Hz low. Use the route driver in a separate process with a new label and no recording.

```bash
python3 tools/field/greyline_routes.py "$GODOT_BIN" steelRoutesRepeat \
  --fps 30 --encounters 54 --language en --size 844x390 --tiers low --film watch skip
```

The touch entry and scripted movement followed both valve orders with story scenes watched and skipped. The four accepted runs reached the ending with no deaths. All 18 title draws remained in place. Each run passed 48 checks including the silent exterior samples, valve cut count, hidden coolant and retirement of the offstage actors. The first batch at `tmp/answer/steelRoutes` reported one failure. The final skipped run ended at 2880 × 1556, so its timings are excluded. Repeating sample 003 with pilot seed 5403 in `tmp/answer/steelFrameRetry` passed the required 844 × 390 resolution, route, clean log and result checks.

| Valve order and story | Gameplay P50 | P95 | P99 | Maximum | First playable interval |
| --- | ---: | ---: | ---: | ---: | ---: |
| Lower first, watched | 33.33 | 39.52 | 41.35 | 74.73 | 74.73 |
| Upper first, watched | 33.31 | 39.85 | 41.39 | 81.50 | 81.50 |
| Lower first, skipped | 33.32 | 38.92 | 43.16 | 82.45 | 82.45 |
| Upper first, skipped, repeat | 33.36 | 41.22 | 43.03 | 168.46 | 80.82 |

Times are milliseconds. All four first playable intervals included only 12–14 ms inside the render callbacks. Check what happens between the last shot of the film and the start of rendering, including actual cue times. The repeat also recorded a different spike at 0.63 s near (24.65, 2.0, 47.3) with 142.06 ms inside the render callbacks. On the watched upper route the same area took 68.01 ms at 0.62 s. The last scene had further visible peaks near 0.03, 7.80 and 11.91 seconds. Repeated positional timings are needed before attributing any of these to a specific surface or actor.

The separate fixed 30 Hz Foundry run `tmp/seven/day24/steelFinalEyes` passed 151 checks. The first exposed counts for Far Beacon, Track Cutter and Last Light were 7,858, 17,282 and 8,220 pixels. First and repeat selections kept the protected centre clear on the measured draws. The images are taken after skipping the opening. They do not measure frame time.
