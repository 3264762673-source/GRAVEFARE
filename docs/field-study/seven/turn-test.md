# Check steering against the usable width

The field camera [normalizes horizontal and vertical travel](../../../game/induction/field_controls.gd)
by a reference width of 1,280 units. At the default sensitivity the
turn in radians for a straight stroke longer than the 12-unit ramp
is `0.006 × (0.92 × distance − 2.76)`. The offset is the area of
the gain ramp, `12 × (0.92 − 0.46) / 2`. Use the stroke length
after scaling to the reference width. A corner starts another ramp.

In the [fixed-distance measurement](../../../tests/seven/feel_check.gd), 48 is a
distance on the current canvas. Keep that measurement when checking
a fixed touch displacement. Use the following second run to compare
sensitivity over a constant fraction of screen width.

| Stroke starting with one window pixel | Distance on a 1,422-unit safe canvas | Predicted turn | Observed turn |
| --- | ---: | ---: | ---: |
| Original | 1.846154 + 48 | 0.23111439 | 0.23111430 |
| Equal fraction | 1.846154 + 53.325 | 0.25757313 | 0.25757304 |

The first row fails the original minimum of 0.24 radians in both
chapters. The second row clears that minimum and passes the explicit
curve check. The [cutout test](../../../tests/seven/spanwatch_grip.gd)
also checks an 8.2% gesture on three safe areas.

## Replay both distances

[The steering check](../../../tests/seven/feel_check.gd) now sends both
strokes in the same run. Follow the [existing setup](../../../tests/seven/feel.md#replay)
with a fresh output directory and home per pass. Select 844 × 390 for
chapter 1 at 30 Hz and chapter 2 at 60 Hz. Also repeat chapter 1 at
740 × 360 and 30 Hz. Look for SEVEN_FEEL_RESULT with 28 checks and no
failures, warnings or errors. The fixture uses the default sensitivity
and its own cutout insets.

Both strokes must fit the equation above within 0.00001 radians. The
0.24-radian minimum applies to the constant fraction. Each stroke also
tests the first pixel, a fine correction at a corner and drift on lift.

| Dec 16 rendered check | Safe width | Fixed distance, radians | Equal fraction, radians |
| --- | ---: | ---: | ---: |
| Belfry, 844 × 390 | 1422 | 0.23111430 | 0.25757313 |
| Foundry, 844 × 390 | 1422 | 0.23111430 | 0.25757313 |
| Belfry, 740 × 360 | 1344 | 0.24629717 | 0.25891443 |
