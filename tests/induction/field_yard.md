# Grey Line · Chapter 1 · A8 interaction checks

[ReactiveYard](../../game/induction/yard/ReactiveYard.tscn) is a placement scene.
Each direct child is a reusable packed scene. All repeated copies share one
indexed mesh per type with independent materials. The 13 meshes total 27,840
triangles before duplication. See the [matched field study](../seven/day_yard.md)
for the cost of the rebuilt castings. The only positional light is the fuse light
with 10–13 m fading. The nozzle plume appears during venting only.

## Primary observations

X and Z are metres from the level origin. The floor is at Y = 0 except for
the relay instrument on the 0.06 m dais. Proximity uses the player's feet,
a 0.55 m vertical tolerance and an exit margin to prevent double triggering.
The slats and pool instead test the local footprint. Other activations check
line of sight on the existing architectural collision layer.

| Station | X, Z | Trigger | Visible confirmation | Re-arm after leaving |
|---|---|---|---|---|
| EntryBraid | 27.45, 40.95 | 1.40 m or swing | Copper insulation bows away, then springs back | 0.32 s |
| EntryTide | 29.35, 39.86 | Step inside the 2.82 × 1.78 m ellipse | Three concentric ripples travel from the step | 0.33 s |
| RouteFlip | 26.83, 38.26 | 2.80 m | Stripes flip to left chevrons, then right upon the bridge phase change | 0.70 s |
| StrandedTrunk | 28.02, 36.67 | Swing contact only | Fourteen loose parts fall away from the pallet | Fresh level |
| MouthFuse | 24.44, 36.44 | 3.70 m | Lens and local light flicker together | 1.55 s |
| TicketDrift | 23.53, 41.15 | 1.60 m or swing | Seven rail tickets scatter and fall in sequence | 1.46 s |
| GalleryStep | 19.65, 40.55 | Step inside the 2.02 × 0.95 m plate | Slats depress and both strips illuminate | 0.23 s |
| LiftingHook | 16.20, 39.70 | 1.55 m or swing | Links swing and settle below the wall bracket | 0.60 s |
| PierDial | 11.24, 41.55 | 2.80 m | Pressure needle overshoots, then rests at the new reading | 0.60 s |
| PierImpeller | 6.095, 37.50 | 4 m | Blades accelerate behind a stationary grille and coast to a stop | 1.73 s |
| Backwash | 6.54, 35.68 | 2.20 m | A red service wheel turns before steam vents | 1.91 s |
| RiseBarrier | 11.66, 27.40 | 2.50 m | Striped cylinder retracts below its collar | 0.62 s |
| SwitchSweeper | 14.42, 23.48 | 3.20 m | Reflector rotates and brightens | 0.75 s |

Cooldown starts on activation. A stationary player cannot continuously re-arm.
The yard reads the authored swing profile at its contact time. The current
profile has a 2.8 m radius, 55° horizontal half-angle and 0.14 s contact.
Cancellation, turning out of the cone and a wall prevent the break. There
are no new collision bodies, rewards, inputs or save fields. An intact level
instance retains any broken crates across same-scene checkpoint restoration.
The route sign reads the restored bridge state on phase change.

## Repeated instances

| Area | Same response | Instances and X, Z |
|---|---|---|
| Gallery mouth | Braid | GapBraid (14.68, 41.29) |
| Gallery and south bank | Trunk | PierShipment (12.61, 41.45), SouthBankTrunk (25.64, 33.74) |
| Pump room | Hook | PumpHook (14.30, 31.47) |
| Pump room and north rim | Tide | Spill (10.55, 34.79), NorthTide (30.19, 18.46) |
| Switch and relay | Dial | SwitchDial (14.50, 27.66), RelayNeedle (32.38, 12.34) |
| Side exit and bridge | Plate | ReturnPlate (16.48, 34.50), SouthPlate (30, 28.63) |
| Gallery, crossing and exit | Tickets | SpentFares (10.23, 31.64), BridgeFares (29.86, 32.62), LastTicket (30.20, 7.21) |
| Bridge approach | Sweeper | SouthSweeper (33.77, 27.58) |
| Relay approach | Barrier | RelayPin (31.68, 15.82) |

## Reproduce

Run after project import. The first command controls isolated mechanisms.
The second loads FieldBelfry without opening menus, teleports a real Player
to navigation-checked feet positions, advances its swing manually, then
snaps the existing bridge to its open state to probe the four northern
stations. It does not run enemy waves or award a checkpoint. Verify the
result marker, zero failures, a scene attachment, and a clean engine log.
Both checks accept an absolute `CHECK_OUT` directory. Their subfolders are
`stills/` and `on_site/`, with `tmp/answer/yard/` as the default root. The before/after
sign pair is `RouteFlip.png` and `return.png`. For logic runs replace the
rendering options with `--headless`.

```sh
"$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy --fixed-fps 60 --script res://tests/induction/field_yard.gd
"$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy --fixed-fps 60 --script res://tests/induction/field_yard_route.gd
```

To reuse on another map, attach the same driver to a new placement scene,
assign its mission_path, and instance the selected packed children there.
Leave return_flag empty for fixed signs. Set it to a boolean mission
property for phase-aware reversal. Keep the local +Z axis toward the
approach. A wall bracket needs 0.70 m behind a hook or 0.075 m behind a
fan. Rebuild geometry only when the mesh authoring script changes.

```sh
"$GODOT_BIN" --path . --headless --script res://tools/field/yard_bake.gd
"$GODOT_BIN" --path . --headless --script res://tools/field/yard_bake.gd -- --verify
```

The second command only verifies the meshes. Expect
`FIELD_YARD_BAKE_RESULT objects=13 triangles=27840 failures=0`.
