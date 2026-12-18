# Grey Line • Light on moving armour

Belfry and Foundry share a cast enamel finish. Belfry receives a diagonal
shaft from the west. Narrow roof openings light the mill. Both fittings
describe the same machine language as Seven's wrist and the lamps on the
quay. A solid cap tells the player that the machine accepted the action.
The exposed strip below it shows how much work remains.

Start **01 Belfry**, finish or skip the introduction and walk around the
crate. Turn towards the stained glass while crossing the red strip, face
the first group, then follow the amber marker into the left gallery. The
bridge is initially down. Clear the gallery and pull its lever before
trying to cross. The hold begins on the far side. In **02 Foundry**, watch
the pressure reader on either deck. Leave the operating radius during a
turn and come back. The earned part of the reading should remain lit.

## How the hall is lit

The project uses Godot 4.7.2, Compatibility on desktop and mobile, and
Jolt. The near arms keep the original depth scale of 0.6. The separate
[relay fingers](../../../tests/seven/day_glove.md) keep full depth to meet the
lamp. Their paint and roughness come from the rig's vertex colours. The world,
fingers and armour share the same room function. The visible panels, underlying
actor bones, HUD and simulation clock are separate. The route uses the
project's existing output transform. The new finishes require neither a
floating-point screen target nor a scene-colour copy.

| Surface or signal | Controls | Limits |
| --- | --- | --- |
| Opening and pier shadows | West wall at x = 18 m, centre z = 39.50 m, ray slope (1, −0.49, −0.52) | The fixed projection uses the masonry silhouettes. The room reflection omits loose objects and moving figures. |
| Fill and return | Position and height at the doorway, rear wall, runner, north platform and mill | No lightmap or probe atlas was present. The material approximates the aperture and return. Installed local lights still shade the scene. |
| Red cloth and dry stone | Roughness 0.82–0.92 and 0.72–0.91 | The edge binding and herringbone fade with distance. Puddles keep a broken reflection. |
| Enamel and exposed steel | Metallic 0 and 1, roughness 0.52 and 0.31 | One local wear value controls pigment, metalness and roughness. The floor on distant details rises to 0.48. |
| Copper, oxide and rubber | Metallic 1, 0, 0 and roughness 0.442, 0.784, 0.776 | Edge wear follows the articulated surface. Colour textures are sampled as colour. Packed wear, oxidation and occlusion are linear. |
| Relay and valves | One opaque reader per station, 1,592 triangles, one iron texture | The centre slit marks standby. Both vanes signal availability. A cap confirms the start. The fill follows live progress, including the empty and full endpoints. |
| Belfry brass | 96 intervals around the connected dial, 80 in the interrupted arc | The raised shoulders share radial normals along the turn. The cut ends and recessed fasteners retain hard facets. Only one variant is visible at a time. |
| Local contacts | Eight independent receivers, 22 m reach, 138 ms for hard contact and 98 ms for a soft surface | One floor accent at most per sweep, lasting up to 115 ms. No additional scene light. |

The scene uses full-scale 2× MSAA on medium and high, and a 0.75 3D
scale with MSAA off on low. Medium and low keep 60% and 35% of the
original directional shadow distance and 60% and 30% of ordinary
level particle counts respectively. Action cues are exempt. The west
lightwell has density 0.059 and cap 0.145, with one depth read on medium
and high. Low keeps the window pattern and removes the transparent shaft.
Automatic quality can move down after sustained slow frames. An explicit
tier stays under player control.

## Inspection controls

Use the [light survey](../../../tests/seven/sun_route.md) for the grey
block, metal, ceramic and the untextured walk. Use the
[rounded sample](../../../tests/seven/alloy_study.tscn) to compare
surfaces under equal pigment, and the
[pressure bench](../../../tests/seven/terminal_inspection.tscn) to
inspect the dial. The benches are independent of the campaign.

| Object | Diagnostic | Return to regular play |
| --- | --- | --- |
| `GlassHall` | `set_window_enabled(false)` closes the shared light | `set_window_enabled(true)` |
| `RoomLight` | `show_mask(1)` wear, 4 metalness, 5 roughness, 6 edge, 7 rub, 8 direct light, 9 visibility | `show_mask(0)`. The shell only supports 0, 8 and 9. |
| `PressureReader` | `show_mask(2)` channel and 3 earned length | `show_mask(0)` |
| `GameRoot/StrikeRack` | `mask_only` isolates contacts. `prime_on_entry` prepares three surfaces. [Foundry](../../../tests/seven/day_outline.md) repeats the contact quad beyond the key light on a fourth covered draw. | Disable the mask and enable priming for each new run. |

For a reversible comparison in the running editor, use
`RoomLight.set_enabled(false)` and `PressureReader.set_enabled(false)`
on the selected instance. Each restores its original local materials or
fittings. Turn the same flags on to sample the current game state again.
Clearing `StrikeRack.enabled` retires its overlays. Re-enable it to receive
the next event. A player can reduce flash strength independently of
movement. These switches do not require a second installed edition.

## What the tests establish

The [window survey](../../../tests/seven/sun_route.md) measured the
centre at 57.8 before a fast turn and 58.0 on return in 8-bit display
values. A sample behind the pier read 18.0 with the window both open
and closed. The directly lit runner moved from 32.6 to 119.6. These are
local desktop measurements. They do not measure a phone's panel luminance.

The [armour walk](../../../tests/seven/alloy.md) covers both directions
of travel, the two side occlusion controls, the mill and four moving
carapaces. In the paired test the hit changed 73 and 76 pixels in the
struck chest at 30 and 60 Hz. The matching crop on the untouched actor
had zero channel delta. The [reader study](../../../tests/seven/terminal_readme.md)
covers both valve orders, entrance reach, floor restrictions, interruptions
and an activation during the transition to dialogue.

The [sweep](../../../tests/seven/strike_check.gd) uses real input.
The [receiver stress test](../../../tests/seven/strike_cycle.gd)
invokes the subscriber directly to force pool turnover. The latter
exercised 9,000 placements over 900 cycles, 385 interruptions, 129 actor
replacements and 258 resets. Orphan counts stayed at 62 before and after.
A separate [re-entry test](../../../tests/seven/tier_reentry.gd) detaches
one fixture, frees another and queues a third before the quality manager
processes the live replacement. Each chapter passed 265 checks. The
deferred callback now resolves the instance ID at use time. A retired
light or particle no longer needs to survive until the next frame.

After preparing the project as described in the [README](../../../README.md),
set `GODOT_BIN` and run the following from the project directory. Give
each take an empty home. Check the final result marker and read the
engine log even if the process returned zero.

```bash
function inspect_spanwatch_contact() {
    export CHECK_OUT="$PWD/tmp/seven/inspection/$1"
    local script="$2"
    local fps="$3"
    shift 3
    mkdir -p "$CHECK_OUT/home"
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
        --fixed-fps "$fps" --disable-vsync --audio-driver Dummy \
        --script "res://tests/seven/$script.gd" -- --language=en "$@" \
        > "$CHECK_OUT/run.log" 2>&1
    grep -E 'RESULT |ERROR:|WARNING:' "$CHECK_OUT/run.log"
}
inspect_spanwatch_contact sweep strike_check 30 live
inspect_spanwatch_contact dark strike_check 60 dark quiet
inspect_spanwatch_contact mask strike_check 60 mask
inspect_spanwatch_contact first tier_reentry 45 chapter=1
inspect_spanwatch_contact second tier_reentry 90 chapter=2
```

The desktop trials exercise touch packets, keyboard or mouse input as
specified per take. A fixed-step film is suitable for checking order
and silhouettes. Use a separate, uncaptured run for timing. Physical
touch latency, display brightness, haptics, phone thermals and native
mobile graphics still require a device.
