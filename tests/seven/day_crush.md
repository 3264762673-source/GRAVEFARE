# A moving cut during a relay flash and armour break

Seven keeps moving as the Melee button is pressed, then releases that button and starts turning with the same hand. The check compares a plated survivor, a soft target killed on the first contact, and an empty sweep. The pulse and the last armour loss happen even on the empty sweep. This separates the response to the incoming hit from the response to the cut.

## Replay

Prepare the project following the [README](../../README.md), including native WebRTC before import. The [observer](day_crush.gd) inherits the [walking cut](day_sweep.md#repeat). Use the function in the [isolated launch instructions](day_wake.md#repeat) with the script changed to `res://tests/seven/day_crush.gd` and the marker changed to `DAY_SWEEP_RESULT`. Give the function the name `check_field_crush`. Run from a warm import on a desktop in a fresh private home per client, keeping the saved graphics quality and requested tier identical. Render only one client at a time. Keep the 844 × 390 window, 68-unit side margins, English, seed 54, a fixed step matching `hz` and Dummy audio.

```bash
check_field_crush glintBLPF30 low 1 30 --fixed-fps mode=plate order=first hz=30
check_field_crush glintBLSF30 low 1 30 --fixed-fps mode=soft order=first hz=30
check_field_crush glintBLMF30 low 1 30 --fixed-fps mode=miss order=first hz=30
d=tmp/seven/day24
.venv/bin/python -B tests/seven/day_crush.py "$d"/glintBL{P,S,M}F30
.venv/bin/python -B tests/seven/day_glint.py "$d"/pressBLPF30 "$d"/glintBLPF30
```

Local labels start with `press` for the original and `glint` for the installed material. `B` and `F` select Belfry (1) and Foundry (2). The next letter selects low or medium. `P`, `S` and `M` indicate plate, soft and miss. `F` and `L` set the armour loss first or last relative to the pulse. `A` selects `order=alone`, omitting both incoming events. The number gives the fixed draw rate. Suffixes `R`, `Q` and `N` mean the additional arguments `reverse`, `quiet` and `images=off`. Keep `images=on` for the Python checks.

The mission waits while the left touch walks from the entrance, then strafes past the target. The player presses the real melee control. The observer waits for the existing swing test to complete and uses the first process frame after collision resolution for the incoming events. It uses the same condition for the miss. A 48-unit free-look drag starts after the melee finger rises. The attack, hit determination, elapsed swing time, return, local receiver and floor light all come from the running game. The observer supplies the incoming loss through the player and calls the relay's normal pulse at a fixed point by the target. This omits the physical flight of the lamp. The [release test](spanwatch_pulse.md) covers flight.

The optional `lag` is a whole number of draws between the two incoming events. It must stay below 80 ms in this fixture. The optical merge and the [paired halo](cinder_overlap.md) have different windows. The camera combines events within 80 ms. The halo reduction requires a single presented frame. Pausing, changing camera and reusing a slot are covered separately. `quiet` sets flash and camera strength to zero. The sensor and sound output of a physical phone remain untested.

## What the samples mean

The [three-way comparison](day_crush.py) rejects differences in movement, yaw, timing, witness position, input, prior wrist position, damage order and swing progression. It measures the camera-relative positions of the right wrist and elbow at the end of skeleton modification. Wrist separation in millimetres uses one metre per model unit. Each result row lists elapsed milliseconds, plate versus miss, soft versus miss, then plate versus soft. The 35 ms resistance is a constraint on a moving wrist. The wrist can still compress and rebound. The empty cut must have no resistance, material response, local light or contact ribbon. The incoming break still has its own effect.

The [flash comparison](day_glint.py) requires a clean engine log and matching first pulse age, contact, arm pose, lamp, input, view and timing. In the lower opening, columns 284–511 and rows 199–304, it counts RGB values at least (236, 221, 185) as bright. Its separate warm count requires red above 229, green strictly between 122 and 221 and blue below 182. These counts include any bright local material in the window. A separate whole-picture difference uses mean absolute channel change of 16 or more. The protected central sample is 27 × 27 pixels. Differences elsewhere may also include spark variation because the shared hit hold uses elapsed wall time. Capture counts do not measure continuous frame rate.

## Choice of flash

An early observer reused two inherited member names and did not parse. Its log is in `crushParse`. Six corrected pilot runs in `crushB*` and `crushF*` passed 331 checks. The committed observer adds per-pose, gesture, merge, time scale and light checks. In the original plated Belfry case `pressBLPF30`, the lower opening held 2,138 bright pixels on the first pulse draw and 2,132 on the next. The target's hit hold also held the relay's visual age at zero across those pictures. In the soft hit and miss it advanced immediately. Both use the same 35 ms hand setting on a confirmed hit.

Two local shader trials in `tmp/seven/day24/flare_trial.gd` kept the game actions and effects in place. `flaresizeBLPF30` shrank the quad when the armour broke. The first exposure retained 1,244 bright and 194 warm pixels, with the same uniform white appearance. `flarerimBLPF30` tightened the radial falloff, retained the horizontal streak and moved the warm colour closer to the centre. It gave 927 bright and 320 warm pixels. All three first draws had the same mean RGB (251, 246, 233) in the six-pixel square at columns 389–394 and rows 246–251. The latter trial keeps the hot centre and has a visible amber edge.

The installed [shared sheet](../../effects/grey_blast/cinder/sheet.gdshaderinc) uses the second treatment. The original colour and radius functions remain active for an ordinary pulse or zero flash. Only the flash family uses the additional arithmetic. There is no new texture fetch, screen copy, light, geometry, input branch or event. The original deck wave, smoke, occlusion and hold timing remain in place.

## Independent light checks

The [pillar fixture](cinder_overlap.md#reproduction) ran in `tmp/seven/cinder/glintLow` and `glintDeep` with the installed shader. Both used the reload option. Low used 30 Hz, medium used 60 Hz. Together they passed 398 checks over 18 scans. At age zero both event orders gave the same mean difference from the unlit view over the central six-pixel radius as the unattenuated reference. Low measured 194.31 and medium 192.99. The outer 15–102 pixel annulus in the loss-first order dropped from 28.09 to 21.00 on low and 36.90 to 23.91 on medium. The centre behind the pier measured zero on both. The low lamp energy stayed zero. These are image differences on the 0–255 scale. They are independent of the bright pixel counts for the walking test.

## Matched moving cuts

Each run uses one full gesture. The captured contact draw is counted from zero at the press. The first resistance sample on an accepted contact is one. A later sample in the 35 ms window can have a smaller weight. The table uses the first picture of the relay in separate launches and lists the lower-window counts. P denotes plate, S soft and M miss.

| Case | Draw | Resistance samples | Bright pixels before → after | Warm pixels before → after | Bright pixels in the sight disc before → after |
| --- | ---: | ---: | ---: | ---: | ---: |
| BLPF30 | 4 | 2 | 2138 → 927 | 194 → 320 | 0 → 0 |
| BLSF30 | 4 | 2 | 1718 → 766 | 204 → 296 | 0 → 0 |
| BLMF30 | 4 | 0 | 1820 → 805 | 205 → 307 | 0 → 0 |
| FLPL15 | 2 | 1 | 2612 → 1122 | 578 → 899 | 0 → 0 |
| FLSL15 | 2 | 1 | 2297 → 975 | 568 → 870 | 0 → 0 |
| FLML15 | 2 | 0 | 1876 → 917 | 549 → 763 | 0 → 0 |
| FMPL60 | 9 | 3 | 2523 → 1072 | 530 → 830 | 2 → 2 |

The disc is centred on the sight with a diameter of 18% of the window height. In these seven pairs the bright counts in it were unchanged. The full-window differences include movement outside the light. For example, the 15 Hz miss had 196 changed pixels in the central 27 × 27 square across separate launches. This motivated the held check below.

The original seven runs passed 1,122 scene checks and the nine installed runs passed 1,667 checks over 228 observed draws. Two additional installed cases, `glintFMSL60` and `glintFMML60`, complete the medium soft and empty controls. All three material groups passed the comparison. The 48-unit gesture turned 12.716° in every run and continued across contact. No heading sample changed after lift. The strongest incoming hit determined the only camera response at 0.60°. Only a successful contact left a receiver. There was no extra ranged brace or roll, and the simulation stayed at its original rate.

| Group | Elapsed from contact | Plate vs miss | Soft vs miss | Plate vs soft |
| --- | ---: | ---: | ---: | ---: |
| Belfry, low, 30 Hz | 33.3 ms | 16.97 mm | 10.89 mm | 8.49 mm |
| Foundry, low, 15 Hz | 66.7 ms | 15.10 mm | 13.90 mm | 9.66 mm |
| Foundry, medium, 60 Hz | 33.3 ms | 16.74 mm | 9.60 mm | 8.16 mm |

The 15 Hz interval cannot resolve a 35 ms stop directly. It samples the initial compression and the next pose during release. Because the soft target dies and the plated one survives, these comparisons describe actual outcomes, including their different reactions. Use the [isolated forearm comparison](day_motion.md) for the same hit strength on both materials.

## Held exposure

The local observer `tmp/seven/day24/core_hold.gd` extends the walking check. Create `tmp/seven/day24/core_before.txt` from `git show 4be16e09:effects/grey_blast/cinder/sheet.gdshaderinc`. On the first pulse, the observer uses the parent probe between a presentation and the next physics step. It makes a duplicate of the cloud material using the previous include in the same shader variant. It copies the existing burst, pulse, halo, cuts, book and turbulence parameters. It renders the current view, the previous material, then the current view again with `RenderingServer.force_draw(false)`. It restores the original material without advancing the effect. Use the same arguments as the corresponding moving cuts.

```sh
.venv/bin/python -B tests/seven/day_glint.py tmp/seven/day24/coreBLPF30
```

The bracket check requires the two repeated pictures to match exactly and the displayed age to equal the sampled pulse age. The additional pictures do not contribute to a timing claim.

Four initial brackets (`coreBLPF30`, `coreBLMF30`, `coreFLPL15`, `coreFMPL60`) passed 736 scene checks. They respectively changed 2,696, 2,446, 2,760 and 2,636 pixels. Every one was within the lower window. The central 27 × 27 square was clear. The outer part of the protected disc included 152, 115, 27 and 9 changed pixels respectively, with no increase in its bright counts.

The fifth bracket, `coreFLML15`, specifically repeated the Foundry miss that differed at the sight across separate sessions. All 131 checks passed. At the same 18 ms exposure the isolated change affected 1,888 pixels, all in the lower window, with zero changed pixels anywhere inside the protected disc.

## Timing controls

The lag suffixes below are encoded by the argument, independent of the local folder prefix. `afterLossFLPF15` and `afterLossFLPL15` used `lag=1`, a 66.7 ms delay in both event orders. `afterPulseFMPF60R` used `reverse lag=3`, placing the loss on draw 9 and the pulse on draw 12, 50 ms later. The three runs passed 511 checks. Each had one optical response and two merged requests. The loss-first curves peaked at 0.60°. With the loss second, the maximum was 0.386°. The later stronger contact used the existing envelope without restarting its attack. Both orders kept the ordinary halo for the separate pulse frame. Each turn still reached 12.716°.

Two cuts with `order=alone` (`soloCutBLPA30`, `soloCutBLMA30`) passed 312 checks. The plated hit had a 0.34° peak. The miss had zero. Both had the same direction and turn distance. `calmBLPF30Q` and `calmFLML15Q` passed 254 checks with both flash and camera strength at zero. The plated case still resisted for two samples. The miss had no resistance. Both retained the actual armour and health changes with zero extra camera rotation.

These measurements used Godot 4.7.2 Compatibility on Apple M2 and simulated touch events. They do not validate a handset, speaker mix, vibration motor or hosted build.
