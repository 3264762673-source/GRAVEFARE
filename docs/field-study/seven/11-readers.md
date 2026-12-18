# Spanwatch • Reading the relay and valves on Low

**All three signals remained distinct with glow, camera shake,
vibration, flashes and sound disabled.** The test used the installed
Belfry and Foundry scenes, their normal materials and the Low preset
on both [client packs](07-build.md). The original 844 × 390 captures
below show the Mac version. The Web pack ran in the same native
Compatibility renderer. For a browser sample with the full interface
see [the Chromium tests](08-web.md).

## Belfry relay

| Standby | Ready for a tap |
| --- | --- |
| [![One short amber groove](readers/01_standby.png)](readers/01_standby.png) | [![Two vanes pointing in](readers/03_ready.png)](readers/03_ready.png) |
| The middle groove lights up. A guarded station rejects the tap. | The vanes move in. Rotating to portrait freezes the motion until landscape resumes. |

| Active at 51.17% | Complete |
| --- | --- |
| [![Raised cap and a partly lit lower channel](readers/09_running.png)](readers/09_running.png) | [![Raised cap and the full lower channel](readers/10_full.png)](readers/10_full.png) |
| The top cap stays on and the lower channel tracks the mission. | Completing the turn lights all 116 columns and earns the checkpoint. |

The [relay test](../../../tests/seven/terminal_relay.gd) clears
defenders and places the player at the machine. The real touch
button starts the turn. The test hides the HUD when recording the
instrument. Leaving range held the progress at 21.16% for another
35 frames. Returning to the bridge checkpoint cleared that partial
turn. Restoring from the completed relay checkpoint recovered the
full reading. A new entry began at zero.

The [sample points](../../../tests/seven/terminal_check.gd) follow the
mesh in camera space. At each point the reader takes the mean luma
over a 3 × 3 pixel patch on a 0–1 scale. The margin is the dimmest
active mark minus the brightest inactive mark. The test requires a
margin greater than 0.20.

| State | Groove | Left vane | Right vane | Cap | Margin |
| --- | ---: | ---: | ---: | ---: | ---: |
| Standby | 0.687 | 0.004 | 0.004 | 0.004 | 0.683 |
| Ready | 0.004 | 0.836 | 0.865 | 0.004 | 0.832 |
| Active | 0.004 | 0.004 | 0.004 | 0.896 | 0.892 |

As a separate check we counted lit columns in the saved frames.
At the interaction distance we used x = 321–448 and y = 226–234,
inclusive. We took the median luma per column with RGB weights
0.2126, 0.7152 and 0.0722. At a threshold above 120 on a 0–255
scale the count was zero in standby, 24 at 21.16%, 59 at 51.17%
and 116 when complete. At the first active sample the mission read
0.33%, too little for a whole pixel. The cap indicates the start
even then.

We compared eight ordinary views and a separate fill mask on each
pack at thresholds 100, 120 and 140. All 54 counts stayed within
0.62 pixel of 116 times the mission progress. The two progress
markers inside the mask read 0.925 and the two beyond it read zero.

## Foundry

| Upper deck | Lower deck |
| --- | --- |
| [![Upper wheel and gauge under the warm pipe](readers/engaged_high.png)](readers/engaged_high.png) | [![Lower wheel and gauge under the cool light](readers/engaged_low.png)](readers/engaged_low.png) |
| Cap luma 0.950 | Cap luma 0.954 |

The [valve checks](../../../tests/seven/terminal_valves.gd) used both
orders. The machines share one housing mesh and keep separate material
instances. Starting one left the other idle. On the lower-first route
the upper machine stayed locked until the service deck was reached.
Restoring after each shutdown retained the completed valve and cleared
any unearned progress. Both caps cleared the 0.52 luma threshold.

In the separate [surface check](../../../tests/seven/terminal_residue.gd)
real collision queries verified contact with each instrument and
the floor. No residue remained on any reader. Three marks remained
on the floor near each one. This test uses its own lighting setup.

## What the checks cover

The game used Godot 4.7.2 on Apple M2, a 0.75 scale for 3D, English,
seed 54 and a fresh local profile per run. Fixed 60 Hz simulation
allowed matching state samples. [Pacing](10-sustained.md) comes from
separate real-time runs.

| Check per client | Assertions | PNGs |
| --- | ---: | ---: |
| Relay | 128 | 16 |
| Upper valve first | 180 | 6 |
| Lower valve first | 187 | 7 |
| Instrument and floor residue | 94 | 6 |

All 1,178 assertions passed. In the 35 image pairs, 24 PNGs matched
byte for byte. The eleven other pairs were in Belfry. The largest
mean absolute RGB difference was 0.6155 or less on the 0–255 scale.
In that frame the player had stepped back. Of 11,052 differing pixels,
10,005 were in the leftmost 300 columns, where debris was moving.
The smaller reader face at x = 384–456 and y = 173–213 matched
exactly on both the range-exit and paused frames. All four luma
samples and the fill measurements agreed between packs.

Local evidence is in `tmp/seven/day24/axle/inputs.7xxdpelx/inspect12`.
The `macos_` and `web_` folders contain the original frames, driver
hashes, logs and recorded mission state. The readers compared the pack
hashes to the [delivered files](delivery.sha256). The checks establish
the signal shapes in the recorded views. Screen brightness, glare,
thumb occlusion and speaker playback still need phone testing.
