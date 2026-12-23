# CG-PILOT • Belfry to Mercer

[Local acquisition check](../../../tests/seven/cg_free_route.gd) at `2a606a93`, original game and locked creator files on `401cf7aa`. Chapter choices use mouse clicks. Headless checks open the menu through the game's existing helper. The operator uses the ordinary prologue skip and player intent for movement, aiming, fire, defence, reload and interaction. NPCs and mission transitions run normally. Both routes stop after F03 with both wheels untouched, the furnace still hot and the door closed. No ticket prompt or entitlement request was reached.

## Reproduce

Start in a disposable imported project with the same creator inputs. Every run uses a fresh private home. The checker supplies it automatically. The fixture refuses a non-private destination or existing player settings.

```sh
bash tools/install_webrtc_native.sh
engine-cli check import --project "$PWD"
engine-cli code check --project "$PWD" --file tests/seven/cg_free_route.gd --write --json
engine-cli check scripts --project "$PWD" --timeout 600
engine-cli check run --project "$PWD" --script "$PWD/tests/seven/cg_free_route.gd" \
  --label cg-pilot-v001 --resolution 640x360 --fps 30 --timeout 480 -- \
  --language=en --v2-seed=54 station_seed=5401 seed=5402 route=through exit=listen shots=on post=bridge
```

For independent entry set `route=direct`. For the pursuit comparison omit `post=bridge`. For the interrupted lever prompt also set `exit=early`, omit `shots=on` and add `--headless` before the argument separator.

For the lead's separate full-size movie, create a new directory per take under ignored scratch. The following is the recording recipe. The worker only ran the smaller checks listed below.

```sh
mkdir -p "$PWD/tmp/cg-pilot-v001"
touch "$PWD/tmp/cg-pilot-v001/.gdignore"
TAKE="$(mktemp -d "$PWD/tmp/cg-pilot-v001/take.XXXXXX")" || exit 1
mkdir "$TAKE/home" || exit 1
env HOME="$TAKE/home" CHECK_OUT="$TAKE" GREYLINE_EDITION=seven "$GODOT_BIN" \
  --path "$PWD" --disable-vsync --windowed --resolution 2560x1440 --audio-driver Dummy \
  --write-movie "$TAKE/raw.avi" --fixed-fps 30 --quit-after 12000 \
  --log-file "$TAKE/take.log" --script res://tests/seven/cg_free_route.gd -- \
  --language=en --v2-seed=54 station_seed=5401 seed=5402 route=through exit=listen post=bridge film_audio=on
```

Use the take's own `data.ranges` and `data.lines` in `result.json`. Draw numbers start at zero and every out point is exclusive. Verify the numbering against decoded frames. Remove the menu, opening skip, report and shutdown tail for play-only clips. Preserve the report gap for a continuous review of the actual transition. Never concatenate independent paths or pad radio windows. `timeline` has both process and physics counters. Events outside `post_draw` use the latest completed draw. A draw of −1 indicates a logic-only observation. A visible frame is the first caption sample with opacity at least 0.9.
## Local evidence

Studio engine-cli 0.1.38 used Godot 4.7.2.stable.editor_host.custom_build, OpenGL 4.1 Metal 90.5 Compatibility on Apple M2, fixed 30 fps with 60 Hz physics. WebRTC preparation, cold import `20261223-161336-import-a1cc` (46.72 s), incremental import `20261223-162210-import-d834` (5.83 s) and engine compilation `20261223-162711-scripts-47f3` all succeeded. All 1,836 scripts compiled without engine errors, stale imports, failed imports or project drift. The final script passed formatting and lint. Static project analysis remained incomplete because the bundled WebRTC extension lacks API documentation. All 44 SHA-256 values matched the handoff tables, covering 19 repository sources, 2 creator revisions, 10 legacy references in the main checkout, 11 bound WAVs and 2 unbound WAVs. No reference still or candidate voice was inserted.

The [check records](receipts.json) include development runs and execution IDs. The final route checks reported `passed` and printed `CG_FREE_ROUTE_RESULT checks=N failures=0`, with no engine errors or exit diagnostics. Times are CLI durations, separate from the on-screen intervals at the specified frame rate.

| Run | Check ID | N | Wall s | Actual playable draws | Active s |
| --- | --- | ---: | ---: | --- | ---: |
| [Bridge](through/result.json) | `20261223-163026-cg-pilot-v001-c4a1` | 89 | 52.51 | [247, 2798), [2810, 3156) | 96.567 |
| [Pursuit](pursuit/comparison.json) | `20261223-162244-cg-pilot-v001-1269` | 86 | 52.17 | [247, 2588), [2600, 2946) | 89.567 |
| [Direct](direct/result.json) | `20261223-162221-cg-pilot-v001-ad0d` | 32 | 17.89 | [219, 566) | 11.567 |
| [Early](early/result.json) | `20261223-162805-cg-pilot-v001-4358` | 65 | 13.52 | Headless | — |
| Bridge logic | `20261223-162739-cg-pilot-v001-483c` | 73 | 13.76 | Headless | — |
| Direct logic | `20261223-162842-cg-pilot-v001-c927` | 29 | 10.88 | Headless | — |

The rendered direct and pursuit checks used `ec183ede`. The later revision adds a choice of defensive position, fixture snapshots and midpoint markers. Current-script logic checks used new profiles. The 640 × 360 screenshots keep the actual game HUD. The comparison retains two alternate views.

### Findings

- The direct Foundry button opened Mercer on a fresh profile with no station stamp. The opening frame shows the hot furnace behind the steam, the tunnel marker on the left and stairs on the right. The operator then looked at the lower pump entrance and the actual elevated entrance. The operator turns back to the fork before stopping. No branch was chosen.
- [Early lever](early/result.json) used the actual interaction to cut off B03 at process 483 after 33 observed process intervals, with 1.955 s left at the last sample. B04 took its place. This player stayed near the relay so B06 was never requested. B09 and B10 ended naturally before evacuation. No result-screen cutoff of either line was observed.
- [Lever switch](../../../game/d54/common/lever_switch.gd) and [route sign](../../../game/induction/yard/ReactiveYard.tscn) are distinct from the bell. At B03 the lever lamp was `#9f2e18`. At B04 it had changed to `#1a523b` with the bridge still moving. The sign reversed by B05 when the bridge connected. The pressure reader replaced the original relay light.
- [Belfry mission](../../../game/d54/m1_belfry/belfry_mission.gd) rings the bell after full relay progress and completion of its defence waves. B07 had a physical swing and the warm `#ffb359` bell lamp, illuminated Choir and visible Crown. The [field scene](../../../game/induction/FieldBelfry.tscn) clears the Toll stream. A dedicated green railway clearance signal, train departure and narrative bell audio remain unverified. No replacement was introduced.
- The [pursuit sightline](pursuit/B09_correction.png) put a railing in front of the reticle. Choose one whole [bridge run](through/result.json) for acquisition. The operator covered the south bank in the centre of the bridge, near (30, 0, 22.5) m. [B09](through/B09_correction_mid.png) changes from melee to firearm and [B10](through/B10_terminus.png) remains in combat. The proposed quiet regrip and exit during the reply were absent. The game registered 67 kills and 144 damage taken. The checkpoint sequence was bridge then relay. The first shot was at process 260 after live control returned on draw 247 with a 63° perspective camera.
- All thirteen bridge calls appeared once. For a continuous cut begin with live play at draw 247 or with B01 at 298. The 12-draw report lies between the two playable intervals. B08, B09 and B10 were [1985, 2151), [2151, 2279) and [2279, 2367). F01, F02 and F03 were [2810, 2918), [2918, 3009) and [3009, 3145). The direct run uses [219, 328), [328, 419) and [419, 555).
- F01 and F02 carried real English subtitles and no dialogue stream. The independent Voice bus stayed at −200 dB for both. On entry after Belfry the shared bus reached −31.21 dB during F01 with no corresponding dialogue stream. F03 used `two.wav`. Voice bus peaks and stream changes cannot verify clean consonants or complete playback in a movie. The fixed-step checker used a 44.1 kHz Dummy device. Check actual source audio against the delivered waveform and conform to 48 kHz separately.
- This checks local scripted play, camera source, captions and interaction. Human comprehension, release clips, hardware timing, mastering, visual sign-off and hosted access remain outside this fixture.
