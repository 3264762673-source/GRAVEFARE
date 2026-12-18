# Field view light and motion checks

The two field chapters share `GameRoot/FieldEdge`. It listens for accepted
actions and reads the final skeleton pose. `StrikeRack` still owns the target
response. The optional heavy profile enters the catalog only in these fixtures.

## Replay

Start in the prepared, imported project. Use the editor host specified by the
project README. Keep the test's settings and saves in a separate directory.

```sh
export CHECK_OUT="$PWD/tmp/seven/edge/review"
export HOME="$CHECK_OUT/home"
mkdir -p "$HOME"
"$GODOT_BIN" --disable-vsync --audio-driver Dummy --path . \
  --rendering-method gl_compatibility --fixed-fps 30 --resolution 844x390 \
  --quit-after 4500 --script res://tests/seven/edge_route.gd \
  -- --v2-seed=54 --language=en chapter=2 tier=low compact
```

Choose a fresh output path for each run. Inspect the log for the corresponding
result marker with zero failures and for any engine or shader errors.

* `edge_route.gd` uses the actual chapters, forced touch overlay, zero camera
  shake and scripted input. Use `timing` instead of `compact` to skip image
  readback. The middle and high runs use chapter 1 and 60 Hz. The marker is
  `FIELD_EDGE_ROUTE_RESULT`. Add `slow_cover` at fixed 60 Hz to age the
  one hidden particle by about 133 ms per draw. The test restores its speed
  before the actions. See the [distant wall comparison](day_retap.md) for
  the new emission checks and the corresponding real-clock measurements.
  Expect six samples in Belfry and seven in Foundry. The extra particle
  draw shares the Brute frame with the stamp and reuses its title interval. The additional
  [distant finish](day_descent.md) shares the eighth title draw.
* `edge_pixels.gd` needs rendering. Use `record` to keep the paired images.
  Each comparison freezes one actual pose and toggles one visible surface
  with the HUD hidden. The marker is `FIELD_EDGE_PIXELS_RESULT`.
* `shift_vapour.gd` exercises the delayed field puff after real three- and
  four-shot bursts. Pass `record compact` to keep the matched images at
  8, 20 and 28 physics ticks. Each group freezes the shader clock and
  compares the cooling folds and classic checker between two smoke-free
  controls. Background drift fails the check. At least one pair must be
  visible, and every sample must leave the sight clear. The marker is
  `SHIFT_VAPOUR_RESULT`.
* `edge_clock.gd` uses `--headless` in place of `--disable-vsync`. Repeat at
  15, 24, 30, 60, 90 and 120 Hz. The marker is `FIELD_EDGE_CLOCK_RESULT`.

## Observations

Local Godot 4.7.2 editor host, Apple M2, OpenGL Compatibility, 844 × 390.
These are desktop runs at fixed simulation rates. They do not measure
sustained phone performance or physical display latency.

| Scene and tier | Route checks | Pixel checks | Core pixels near socket, regular / heavy | First event to post-draw |
| --- | ---: | ---: | ---: | ---: |
| Foundry, low, 30 Hz | 216 | 28 | 740 / 1331 | 9.6 ms |
| First chapter, medium, 60 Hz | 210 | 38 | 759 / 1319 | 14.6 ms |
| First chapter, high, 60 Hz | 210 | 28 | 759 / 1329 | 13.9 ms |

All checks passed. The pixel comparison counts luminance increases of 0.045
or more. The socket radius is 8.5% of image height. All 18 pairs had zero
qualifying pixels inside the central radius of 4.4% of image height.

* A 120-physics-tick hold gave 14 regular or 30 heavy reports, each matching
  the change in the counter. An interrupted preparation produced zero reports
  and zero light. At most one local lamp was visible. The previous full and
  muted peaks were both 3.4 and 3.0, respectively. The new regular and heavy
  peaks are 0.31 and 0.62 at full strength, both zero at mute. The short cores
  last 29 and 39 ms and the reflections decay over 49 and 71 ms. The precision
  dial kept its angle and charge when muted during a visible pulse.
* Blade samples use the post-animation endpoints in camera space. The weak
  sweep gain of 0.27 rises to 0.56 on subsequent samples after a confirmed
  contact. The two actions reported zero and one contact. The 80 ms strip
  retired on the next sampled frame at 83.3 to 100 ms. Maximum measured
  endpoint error was below 2.43e-7 m across 5,423 clock checks. The final
  headless chapter and independent strike checks passed 177 and 111 checks.

## Startup tradeoff

The first foundry wall contact took about 63 ms with the older emitter and
60 ms with the new core disabled. Suppressing the wall effects in a temporary
diagnostic run reduced the figure to 7.5 ms. The retained solution draws
three real surface variants outside the prewarm lamp's radius plus the two
new materials in existing `MonsterPrewarm` draws. The samples were outside
the active camera and behind the opaque title shutter on all three runs.
The live lamp and strip remained hidden. The headless renderer skips this
work, including the one-instance buffer allocation.

The table times the first regular event to `frame_post_draw` in each run.
Two further foundry probes with the surface warm-up measured 14.8 and 14.0 ms.
One startup pair with `prime_on_entry` disabled and enabled took 17 opening
frames in both cases, about 6.36 and 6.45 seconds including load. Whole-frame
times during loading include other assets and vary across launches.

Local evidence is under `tmp/seven/edge`. The old field captures are in
`before60`. The comparison images are in `liveMid`, `liveHigh`, `productionLow`
and `pixMid`. The final route logs are in `productionLow`, `productionMid` and
`productionHigh`. The earlier full-size capture runs preceded the three extra
offstage surface draws. The separate precision regression passed 45 checks.
An additional legacy campaign check had a varying texture coverage assertion
and reported retained warning resources at exit. Its logs in `d54reg` and
`d54verbose` are separate from the field results. Follow-up 398e7a19
released the detached warning sample and shuffled both card sequences
without replacement. Four fresh rendered processes in
`tmp/answer/fixedAccount1` through `fixedAccount4` each passed 31 checks,
with no retained resources reported in the verbose logs. The separate
sequence test passed 8,850 assertions over 2,100 card events.
