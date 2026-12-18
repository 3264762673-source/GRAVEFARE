# Field pulse and armour break

## Behaviour

Both field chapters use the three existing GreyBlast slots. The presentation
listens to `CombatEvents.player_damaged` and reads the local player's
`shell_broken` and positive `armor_loss` during that receipt. It pairs the
break with one tagged relay pulse in either order. The process frame, draw
count and current player camera must all match. This covers multiple physics
steps feeding one low-rate frame while rejecting a later frame that happened
to run no physics. There is no extra damage, scan, bus event, material
overlay, lamp, mesh or post-processing pass.

`GreyBlast.break_halo` defaults to 0.25. The existing short lamp, warm spill
on the pier, metal streak, outer star and extra emission on the hot folds
yield to the damage indicator. Between 90 and 250 ms, the same weight also
opens a view through the [moving plume](day_plume.md). The physical centre,
deck contact, moving dust boundary, HUD, confirmed losses and 1.5 second
smoke clock keep their own values. A setting of 1 bypasses the attenuation.
A setting of 0 suppresses the decorative glow while keeping the folds
partially visible. The broader pulse feature has its own `pulse_enabled` switch.

The receipt is single-use. Pause, loss of focus and clearing the director
discard a pending match. The live effect stays on its existing pause or
hold clock. A temporary pre-draw check releases the attenuation if the
view changes while processing is suspended. It detaches on view change,
stop, zero flash, slot reuse, exit or the end of the hot phase. The normal
window ends at 250 ms, extended only when the authored lamp duration is
longer. Lowering flash strength while paused limits the displayed sample
immediately. Raising it again applies to the next release. Untagged
740 ms effects and the original combat contracts are unchanged.

## Reproduction

Run from an imported checkout with the project's Godot binary. Each test
enters the live game in an isolated home. The headless test stresses the
event boundary. The rendered test uses the existing HUD's checks for both
cracks, the direction tooth, exact loss counts, crosshair and action control.
The stage holds mission progression to keep unrelated attacks out of the
comparison. All damage uses `FpsPlayer.take_damage` and all pulses use
`RelayCast._pulse`. The separate [capsule test](spanwatch_pulse.md) covers
the full touch, release, bounce and scan path.

```bash
function field_overlap_test() {
    local script="$1" rate="$2" tier="$3"
    shift 3
    export CHECK_OUT="$PWD/tmp/seven/cinder/${script}_${rate}_${tier}"
    mkdir -p "$CHECK_OUT/home"
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
        --audio-driver Dummy --disable-vsync --max-fps 60 --fixed-fps "$rate" \
        "$@" --script "res://tests/seven/$script.gd" -- \
        --language=en --v2-seed=54 "tier=$tier" reload
}
for rate in 15 30 60 120
do
    field_overlap_test cinder_priority "$rate" high --headless
done
field_overlap_test cinder_overlap 15 low
field_overlap_test cinder_overlap 30 low
field_overlap_test cinder_overlap 60 medium
field_overlap_test cinder_overlap 30 high
```

Require a `CINDER_PRIORITY_RESULT` or `CINDER_OVERLAP_RESULT` marker with
zero failures and inspect the engine log. A missing marker is a failure.

## Recorded evidence

A Mac with Apple M2, macOS 26.5.2 and Godot 4.7.2 Compatibility rendered
an 844 × 390 window. Low requested 0.75 scale and no MSAA. Medium and high
requested full scale with 2× MSAA. These are fixed simulation rates to
stress event ordering. They do not measure phone performance.

Each of the four headless runs passed 365 checks, including the two orders,
an immediately following release, partial armour, health-only damage,
invulnerability, a disabled effect, a prolonged authored lamp, live tier
changes, holds, focus loss, interruption and the 1500 ms cutoff.

| Rate | Physics ticks apart, matched | Physics ticks apart, rejected on a later process frame |
| ---: | ---: | ---: |
| 15 | 3 | 4 |
| 30 | 1 | 2 |
| 60 | 0 | 1 |
| 120 | 0 | 0 |

Both event orders gave the same offsets. In the 15 Hz rendered run, four
physics steps after resuming still left the effect at age zero before the
first new presentation. At the draw boundary its age was 66.7 ms. The
resumption check waits for that actual presentation.

The four rendered runs each passed 199 checks. Each sent nine real pulse
and break pairs. They include a covered position behind the east pier,
zero flash with the master bus muted, pause and camera transfer, a change
to flash preferences while paused, restarting the first station and entering
the foundry during an active effect. In the earlier implementation a paused
high-tier lamp retained 0.5847 energy after muting and rose to 2.3387 when
the view changed. It now reads zero at both steps.

### Same-event image comparisons

Compare `early_roll_before.png` against `early_roll_fracture.png` for the
damage-first order. The former temporarily restores full decorative light
on the same slot. Both use the same seed and pose and hold the existing HUD
for the comparison. `late_roll_fracture.png` reverses the event order.
The live onset, occlusion, muted and second map frames are
`early_fracture.png`, `pier_fracture.png`, `silent_fracture.png` and
`foundry_fracture.png`.

The scene comparison pauses after collecting the live composite. In-game
pause hides transient HUD cues. The separate world samples use the same
slot at 0, 86 and 600 ms with the current halo, the full halo and the slot
hidden. The reported image values use the positive weighted RGB change on
an 8-bit image. The outer sample covers the 15–102 px annulus around the
projected pulse. The centre and isolated deck tests use 6 and 7 px radii
at onset. The bearing sample uses the 34 px circle around the real HUD tooth
in the held composite, so its location follows the actual damage direction.

| Tier / rate | Outer at 86 ms, full → reduced | Reduction near bearing | Centre at onset, both | Isolated deck, both |
| --- | --- | ---: | ---: | ---: |
| Low / 15 | 26.03 → 18.19 | 16.35 | 194.35 | 127.56 |
| Low / 30 | 26.08 → 18.26 | 14.89 | 194.31 | 127.65 |
| Medium / 60 | 39.76 → 27.51 | 16.95 | 192.99 | 126.70 |
| High / 30 | 49.45 → 33.67 | 30.53 | 192.75 | 126.89 |

The covered centre had zero measured change. The 600 ms and zero-flash
frames showed no difference when switching the decorative factor. The two
visible cyan flanks each retained at least 33 sampled pixels on the front
rolls. Those counts establish drawing and placement at this camera. They
do not establish readability for every player, panel or orientation.
The directional shape, HUD layering and actual losses remain owned by the
[existing damage presentation](sight.md). On-device brightness, sustained
thermals and native touch latency still need hardware validation.

### Regression scope

The existing sight fixture passed its 280 checks at low quality. The fresh
low and high `cinder_replay` runs used `timed budget sparse` without a shell
break. Each passed 146 checks. At 600 ms the off-axis leg mask retained
99.63% low and 99.39% high, matching the [earlier study](spanwatch_pulse.md).
Peak draws for the active view remained at 240 low and 312 high. On this Mac
the slowest of the first three presented intervals after ordinary pulse
dispatch measured 5.10 ms low and 6.41 ms high. These are short desktop
observations after title warmup with no screenshot readback during timing.
The matched-pair image tests freeze parts of the presentation for comparison
and cannot support a frame-time claim.

The separate touch and bounce regression, `cinder_chapters` at fixed 30 Hz,
passed all 80 checks in both chapters combined. Its first presented core
sample was 18 ms in each chapter. The collision and contact producers ran
unchanged. The real action control and the synthetic touch events run inside
the desktop viewport.
