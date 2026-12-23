# CG-SHORE | FrontLine local review

## Recovery

This component belongs to `cg1223-shore` at `aa08b5b6`, implemented by
`0120ce12` then `08c36b48`. Apply both in that order. The local change
to `front_line.gd` is confined to the wake and mist in the wing setup.
It does not touch the cast, `sample`, `stop`, the visor or approach.
The contact rig loads only when `FrontLine.tscn` is played directly.
The final campaign assembly, full reel review and one scene card belong
to the coordinator.

All local renders have exited. Read the compact evidence next to this
record. The official production scene gates are runs
`20261223-161537-cg-shore-v001-b918` and
`20261223-161544-cg-shore-v001-58b0`. Contact, controls and the 12-shot
comparison use the same source in runs ending `7022`, `9755` and `cc11`.
The original supplied images, models and approved hand animation stay
under their respective owners. No new source material was acquired.

## What to open

Play `res://game/induction/FrontLine.tscn` as the current scene.
`Standalone` attaches an editable `ContactView.tscn` at the production
origin once its parent is ready. The visor lens uses the normal-strength
Orders pose for frame 1610, centred at 53.683333 s. This is 3.333 ms after
the exact first contact. The pose, wet plate, glove, surf and Night
environment all come from the actual set.

The independent view contains no UI or additional weather. In the campaign
the existing `RailDrama/Quay/Weather` draws 448 rain instances and six banks
of spray. They use vertex placement by instance ID. The rendered campaign
check shows rain streaks on the left over the surf. The standalone surface
check only visits the production `Defence` subtree. In RailDrama, the
standalone node had no children or frame callbacks and set no environment.
The only cameras below Defence were the existing Side and Front inspection
cameras. Reset hid both stage and study.

| Evidence | Reading |
| --- | --- |
| [Production first contact](p15_m1610.png) and [standalone](standalone_m1610.png) | Same crouched eye, curled glove, rim and wet metal. The finger contacts the plate and clears its hardware. |
| [Crane](harbour_m0031.png), [moon](moon_m0106.png), [rain](rain_m0249.png) | Warm port signals, blue water, moving foam and textured shallows remain distinct. |
| [Turn](turn_m1740.png) | The railway yard stays behind the landward horizon. No detached structure or second moon appeared in the reviewed turn. |
| [Approach](approach_m1790.png) and [iron disabled for comparison](plates_off_m1790.png) | The plate seams follow the deck. Only the approach changes in this pair. |
| [Evidence](evidence.json) | Run IDs, renderer, effective slots, weather counts, contact measurements, comparison metrics and dependency digests. |

## Production materials

All entries reuse textures present in the source project. Scale is in metres
per texture cycle unless noted.

| Surface | Treatment | Consumer |
| --- | --- | --- |
| Wet beach and breakers | Preserve the 320 × 184 m grid with 234 × 368 subdivisions at z = −9. Sand 1.61, shingle 2.08. Wave normals retain their two animated scales. | `Shore/Tideline`, `south_surf.gdshader` |
| Port walk and rails | Iron plates 1.5625. Only the South Bank scene-local Walk material enables the extra sample. The other instance was distinct, off and unbound. | `game/seven/quay/channel_iron.gdshader` |
| Arch and station | Iron 1.5625 with projected faces and compensation for station length scale. Lighting strips keep their original pigment. | `calder_port.gd`, `station_mouth.gdshader` |
| Districts | Ashlar at 3.51, with authored window emission and haze preserved. | `calder_windows.gdshader` |
| Ladder paint and brass collars | Use the interior 0.375 UV span of one iron sheet. Mean colour correction keeps the authored warm finish and avoids joints across small parts. | `coast_works.gd` |

The grid now lives in the editable scene. Layout, collision, navigation,
light positions, ambient energy 0.83 and exposure 1.29 are unchanged.
The same continuous wash controls wet sand and open water. The sea has no
separate surface at this location. See [surface exceptions](../../design.md)
for the visible mist, plumes, lights and finite sky. No threshold was relaxed.
Empty bow waves now stop drawing. Seeking from contact to 1.05 s restored
57 instances. The material branch uses the existing local resource, leaving
the other quay's shader sample disabled.

## Results

The rendered surface check found 2 ground meshes, 3 other marked meshes,
5 effective slots, 18 healthy MultiMeshes and no uncovered candidates.
Four small plain groups totaled 6.30 m² under the 25 m² aggregate limit.
The Sky shader is active over the sea and the original 134 m spherical depth
boundary remains over the port. Both share cloud and moon math. Reflection
from the added background stays disabled. The existing wet surface keeps
its original sky response.

Lookdev raised two advisories. The ambient strength can flatten depth,
and this night exterior uses local illumination without a directional sun.
The production view retained dark gaps under the glove, visible relief on
the fasteners and separate blue and amber reflections. Of 4,224 luminance
samples the mean was 0.302, crushed black 0.6% and blown white 0.8%.
The viewport used 4× MSAA. No ambient or light compensation was applied.

The first surface run correctly flagged idle spray, zero droplets at the
exact contact and five transparent mist cards. The editor now opens on the
actual centre of frame 1610 with six droplets. At 53.680 s the physical
contact still had zero droplets, a 0 mm tip gap and 25.575 mm brace clearance.
The first infinite-sky attempt exposed a distant level at frame 1740.
Restoring finite port depth removed it. In the sea-facing pass adding the
old unshaded material's emission separately brightened the moon. The final
albedo matched the reference RGB (87, 143, 199) at (527, 88) on M106. The
whole-frame mean absolute component difference fell from 0.618 to 0.024
on an 8-bit scale. The comparison substituted the original dome shader in
a temporary second pass at the same film times. These measurements include
redraw differences. The M1790 plate switch changed only x 392–811 and
y 204–420, including the deck and its rails.

The standalone pose and time stayed fixed. The first and last 1280 × 720
readbacks 14 frames apart were pixel-identical. An intermediate redraw
differed around edges by 0.082/255 mean absolute RGB. This is not a
bit-exact frame guarantee. The four campaign samples matched the original
P15 v001 `clean_capture.json` in eye, rotation, frustum, world contact,
wrist, brace, plate position, gaps and droplet count. The normalized screen
coordinate difference was below 0.000000032 of frame width. At handoff the
eye and angle errors were zero. Input moved the player on the first frame
and the displacement measured 1.181 m.

## Reproduction and boundaries

The working project was `/Users/kl/Documents/类似doom/tmp/wt/CG-SHORE`.
Expand `WORK` to that project or the integrated copy, and `DEV` to
`/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.55.9`.
Run the following commands in the project root.

```sh
bash tools/install_webrtc_native.sh
engine-cli check import --project "$WORK" --timeout 240
engine-cli check scripts --project "$WORK" --timeout 240
engine-cli check run --project "$WORK" --label cg-shore-v001 --script "$DEV/scripts/check_scene_surfaces.gd" --resolution 1280x720 --timeout 120 -- res://game/induction/FrontLine.tscn
engine-cli check run --project "$WORK" --label cg-shore-v001 --script "$DEV/scripts/check_lookdev_baseline.gd" --resolution 1280x720 --timeout 120 -- --require-glow res://game/induction/FrontLine.tscn
engine-cli check run --project "$WORK" --label cg-shore-v001 --script "$WORK/tests/induction/cg_reel.gd" --fps 30 --resolution 1280x720 --timeout 240 -- --language=en view=clean width=960 frames=0,77,108,146 verify=return
engine-cli check run --project "$WORK" --label cg-shore-v001 --script "$WORK/tests/induction/cg_reel.gd" --fps 30 --resolution 1280x720 --timeout 240 -- --language=en view=track width=960 frames=31,106,249,1610,1726,1736,1740,1744,1752,1760,1774,1790
```

Imports returned `ok`. The final compile reported 1,829 scripts, zero
failed and zero stale. Both official rendered checks returned `ok: true`.
The campaign marker was `CG_REEL_RESULT checks=63 failures=0`.
The last command replays the review positions. The temporary comparison
driver extended that same capture and added paired sky and iron readbacks
for `CG_REEL_RESULT checks=52 failures=0`. The direct view and RailDrama
fixture emitted `CG_SHORE_RESULT failures=0`. The two temporary drivers
used isolated outputs and introduced no production test hooks.

The Studio AST preview rejected the assigned worktree as a root mismatch.
There was no planned or partial write. Edits used inspected files in this
worktree only. Offline lint passed all five affected scripts with 513
nonblocking style warnings in legacy files. The new script had none.
The offline project API stage was incomplete because WebRTC has no class
API documentation. Engine script compilation and direct reopens passed.
LFS checks found no unresolved pointers. No external jobs, paid operations,
exports, store release, device profiling or hosted acceptance were part
of this review. It covers the selected local samples before other scene
components are merged.
