# Sustained combat rehearsal

This check runs the same staged contacts in Belfry with the field
presentation intact. Use a prepared project and one visible client
at a time. The engine renders normally with the Dummy audio driver.
Keep other captures, imports and exports out of the timing window.

```bash
set -eu
PYTHONPATH=. .venv/bin/python -B tests/seven/day_coverage.py

measure_combat() {
    local tag="$1" tier="$2" cap="$3" root="tmp/seven/steady"
    test ! -e "$root/$tag"
    .venv/bin/python -B tools/field/seven_steady.py "$GODOT_BIN" "$tag" \
        --tier "$tier" --fps "$cap" --rounds 96 --profile full
    .venv/bin/python -B tools/field/seven_sustain.py "$root/$tag" > "$root/$tag/audit.json"
}
measure_combat low-96 low 30
measure_combat medium-96 medium 60
```

Require the engine marker with zero failures, a clean run log, the
`SPANWATCH_STEADY_RESULT` line and a successful audit. The audit
checks the original frames, host record, revision and input traces.
At least 900 seconds must come from draws during the rehearsals.
Exclude the resets between rounds. Report the first and last 120 s
of the measured timeline separately from the first and last ten complete
warm rounds. Each interval belongs to one phase, starting at its
marker and ending before the next one. The armour break and pulse
share a phase. The late intervals remain in the distribution even
if the window lost focus.

These desktop timings run from synthetic input through the engine's
post-draw signal. They exclude the touchscreen, compositor, display
scanout and audio hardware. Host temperature pressure is a status
sample. No phone was attached and the GPU timer returned no readings.

## Low, 30 Hz

The run in `tmp/seven/steady/vigilLow` used source revision `7abc3b9e`
with Godot 4.7.2 Compatibility on an Apple M2. The 844 × 390 canvas
used a 0.75 internal 3D scale, glow, exposure 1 and camera reaction.
The 96 rounds took 1,032.76 s between first and last samples with
953.71 s of active intervals. All 1,736 engine checks passed. All
672 input traces reached a pose and a draw callback. Maximum drift
after lifting the aiming finger was zero.

| Measurement | Count | Median | p95 | p99 | Maximum |
| --- | ---: | ---: | ---: | ---: | ---: |
| All draw intervals | 28,608 | 33.347 | 35.553 | 37.899 | 73.566 |
| First two minutes | 3,325 | 33.359 | 36.424 | 38.295 | 52.673 |
| Last two minutes | 3,325 | 33.313 | 37.426 | 38.424 | 41.505 |
| Sweep through the next preview | 3,839 | 33.318 | 36.304 | 38.864 | 73.566 |
| Heavy contact through the final approach | 3,116 | 33.371 | 35.181 | 37.604 | 68.667 |
| Scripted input to draw | 672 | 12.183 | 14.977 | 16.457 | 17.177 |

Timings are in milliseconds. The median end-of-round static allocation
went from 293.823 to 294.108 MiB. Median node count stayed at 4,720
with 63 orphans in both warm windows. Median process resident memory
went from 1,301.92 to 1,092.16 MiB across the two-minute windows.
All 85 host pressure samples in the active span read nominal.

Three intervals exceeded two frame periods. Round 14 recorded 73.566 ms
seven samples after the first melee contact. Round 79 recorded 67.053
and 68.667 ms during the sweep and heavy windows. At update 221 of
round 79 one draw covered two updates. The ending focus flag was false
in rounds 79–96. The viewport remained drawable at each round end.
Overall coverage was 28,704 draws for 28,705 updates. Focus is only
sampled at round end, so the flag alone cannot explain a slow frame.
All 2,451 samples from the armour break to the return were under
40 ms. The approach phase had the largest p95 at 37.536 ms.

## Medium, 60 Hz

The second trial, `tmp/seven/steady/vigilMed`, used `4bc28506`. Only
the audit and records changed since the Low trial. The same desktop
and 844 × 390 canvas used a full 3D scale and the Medium preset. Both
trials predate the new balcony and parapet meshes.

The 96 rounds passed 1,736 checks over 1,032.78 s. Timed intervals
accounted for 955.23 s. All 57,407 updates had a corresponding draw.
Every round ended with focus. All 672 traced inputs reached the
post-draw signal and maximum drift remained zero. The fixture counted
1,342 contacts including 838 armour hits and 480 blade hits, matching
the Low run. The times below are in milliseconds.

| Measurement | Count | Median | p95 | p99 | Maximum |
| --- | ---: | ---: | ---: | ---: | ---: |
| All draw intervals | 57,311 | 16.649 | 18.122 | 19.105 | 64.697 |
| First two minutes | 6,662 | 16.651 | 18.019 | 18.873 | 25.917 |
| Last two minutes | 6,662 | 16.657 | 18.346 | 19.370 | 26.061 |
| Sweep through the next preview | 7,680 | 16.667 | 18.205 | 20.193 | 27.674 |
| Armour break and pulse | 4,896 | 16.629 | 17.957 | 18.706 | 22.793 |
| Heavy contact through the final approach | 6,240 | 16.652 | 18.145 | 19.017 | 20.855 |
| Scripted input to draw | 672 | 11.261 | 13.365 | 14.183 | 19.131 |

The first and last warm windows had median static allocations of
293.975 and 294.396 MiB. Both medians were 4,707 nodes and 63
orphans. Process resident memory medians for the two-minute windows
were 1,290.77 and 586.78 MiB. The host reported nominal pressure
on all 86 samples within the measured span.

Four intervals exceeded two frame periods. The preview windows in
rounds 27 and 42 included 64.697 and 40.832 ms draws, respectively.
Round 46 had a 46.842 ms gap during approach and round 69 had a
36.100 ms gap on return. The corresponding viewport CPU readings
were all below 6 ms. Timing alone cannot attribute these four gaps
to an individual effect.
