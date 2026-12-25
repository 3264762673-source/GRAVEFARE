# GRAVEFARE entry and regression checks

The [measured results](entry-1530-results.md) include timings, coverage and
limits. Use the [440 main launch records](entry-1530.csv) to compare individual
runs. The [mobile supplement](entry-1530-mobile-tiers.csv) contains another
80 cold launches using low and high mobile packs. The desktop engine uses
the mobile loading path for both studies. The [feedback records](entry-1530-mobile-feedback.csv)
include those 80 launches and another 80 with reversed order.

## What loads on each path

| Path | Owner | What to verify |
| --- | --- | --- |
| Ordinary launch | `scenes/Launch.tscn` | A visible loading curtain, station, campaign and `SessionProgress`. The dormant network Player and HUD stay unloaded. |
| Generated paid game | `tools/mercer/entry.gd.in` | The same local campaign, no World session. Host language selection and the Foundry checkpoint remain active. |
| Session or dedicated server | `scenes/Main.tscn` | Preserve node paths and the same Player scene. Only the server loads the storage adapter and SessionServer. A missing authority component must stop the server before it listens. |

The lightweight router hands `--session`, `--local-direct`, `--server` and the
dedicated-server feature to the World scene. Local-direct is a debug fixture.
The campaign does not join a World during loading. A 2D session can join
directly. In a 3D session the SDK [coordinates preparation and admission](../addons/gamewave_sdk/assets/docs/shader-warmup.md)
using one deferred factory. Keep the join generation check, cancel on leave,
restore the viewport and wait for `on_ready` before accepting input.

On the station camera, the SDK prepares the initial weapon effects. Mobile and
Web chapter loading then draws the authored sky, visible surfaces, HUD,
animation poses, blades and optics under the cover. These draws already cover
the chapter. Scheduling a second SDK scene pass there would duplicate work.
Desktop has its own first-use pass. The plan key includes the camera, stage,
revision and quality. Change the revision when those materials or camera
arrangements change. A plan hit alone does not establish a driver-cache hit.

Native clients can overlap the station with reads of static mesh data and
animation libraries for the free first chapter. Scripts and scenes stay on the
main thread. Serial Web loading yields between steps. Keep locked chapters,
network calls, store requests and gameplay state changes out of prefetch.
On reveal, check that the normal viewport scale, controls and game HUD have
returned. Verify cold startup and repeated chapter changes independently.

## Regular and internal channels

Both campaign and World session entry check the console features before
loading the optional SDK console. Verify the untagged Mac and Web packs on
both routes. The console script should stay absent from the client cache
and there should be no console node. Repeat on a private copy built with
`--internal-test`. Check for a single console on each client and the absence
of the internal tag on the server. Keep the internal packs out of deliveries.
The SDK owns console access and the input block when the console is present.

## Reproduce the SDK state

Use the [root setup and verification commands](../README.md#developer-setup).
Keep a Git copy of the exact inputs and protect local changes. Use an imported
copy with `tmp/.gdignore` in place before adding scratch folders. The existing
project retains its input map, hosting policy, save namespace and build presets.
Use the [installed version's session template](../addons/gamewave_sdk/.templates/godot-session/)
when reviewing updates. New template defaults do not select a new host policy
for an existing game.

The checked-in World and generated client use SDK 1.5.30. They have deliberate
local extensions recorded by the GameWave CLI in their own lock files.
In the unmodified SDK a concrete reader type in `game_config_sync.gd` brought
the server reader into the client parser cache. Both editions loosen only that
boundary to a shared type and retain the authoritative checks. The World also
retains its two local language files. The paid client uses upstream languages.
See [language ownership and checks](../localization/README.md).

Always verify the lock with `gamewave sdk check`. Only when reconstructing
from an untouched official 1.5.30 install, in a disposable copy with the
editor closed, run `python3 tools/sdk_compat.py --project "$WORLD" --edition world`.
It requires the expected input hashes, calls the CLI's local update command,
checks the exact set of changed files and validates the resulting lock.
The paid generator applies its own variant automatically. Never run this
reconstruction step over the already extended checkout.

## Source and session checks

Set `WORLD` to the isolated World root, `GODOT_BIN` to Godot 4.7.2 and
`RENDERED_GODOT` to a rendered binary, or the Studio Godot agent wrapper.
Keep the release profile unmodified. Run the normal native WebRTC installation
before the first import, then the [project checks](../README.md#verify-changes)
and [language suite](../localization/README.md#regression-checks).

```sh
cd "$WORLD"
export GREYLINE_EDITION=seven
python3 tools/test_client_dependencies.py
python3 tools/test_benchmark_entry.py
python3 tests/seven/paid_source_test.py
python3 tests/seven/paid_delivery_test.py
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"
python3 tests/session_smoke.py --godot "$GODOT_BIN"
python3 tests/session_smoke.py --godot "$GODOT_BIN" --storage-fixture --config-fixture
python3 tests/seven/session_warmup_live.py --project "$WORLD" --godot "$GODOT_BIN" --client "$RENDERED_GODOT" --method gl_compatibility
```

On a supported Mac repeat the last command with `--method mobile --driver metal`.
Check the session marker and one join per attempt. The Metal case adds 30
small, distinct test programs to force more than one batch. Require a start
after the first batch and additional draws while that session is alive.
Their compile time is specific to the test scene. Exercise cancellation,
double taps and teardown in `tests/seven/session_warmup.gd`. The loopback tests
cover admission, progress RPCs, store contention and reentry. A production
HTTP 409, platform identity, public WebRTC and real purchases require separate
hosted verification.

### Two clients under packet loss

Use the [multiplayer runner](../addons/gamewave_sdk/docs/multiplayer-testing.md).
The game starts at a short-lived launch scene. Follow the active World scene
after the router hands off. The original launch node may already be gone.
Never load a server implementation to find the public authority child.

The game has SDK extensions, so the catalog alone cannot reproduce the local
lock. Set `SDK_WORKSPACE` to a disposable checkout of the commit in the World
lock. Restore just the three documented extension files from the tested game
revision there. In that disposable SDK workspace only, install the matching
`gamewave_test_tools` through the CLI. Check that the official SDK and tools
originate from the same 1.5.30 release. Verify every game lock hash before
using the checkout as the local source. Keep the test tools out of the game.

```sh
gamewave sdk install gamewave_test_tools --version 1.5.30 --project "$SDK_WORKSPACE"
for profile in clean bad-wifi; do
  gamewave test --project "$WORLD" --sdk-local "$SDK_WORKSPACE" \
    --case tests/seven/route_session.gd --network "$profile" --clients 2 \
    --godot "$GODOT_BIN" --timeout 270 --output "$TEST_RESULTS/$profile"
done
```

Require three independent role reports, no engine errors and an admitted
roster of two on both clients and the server. Check readiness, neutral input,
and the absence of the dedicated configuration reader on both clients. Verify
the bad-Wi-Fi run has active impairment and nonzero packet counters. The clean
run must have no impairment. Do not infer online admission from these runs.

The dependency check scans the project, observes the first eight frames and
loads all five chapter scenes from the active game paths. Keep all watched
scripts present for the server. Require an empty `loaded_server_scripts` list,
a matching shared persistence RPC on World routes and the expected entry
and player nodes. A clean eight-frame observation alone cannot establish
anything about later gameplay. Use the rendered checks as well.

## Exports

Build the World with the existing [release builder](../README.md#build-and-publish).
It inspects the actual Web, macOS and dedicated-server PCKs, including test
isolation, platform configuration and release channels. Repeat the session
checks against the exported server.

```sh
python3 tests/session_smoke.py --godot "$GODOT_BIN" --server-pack "$RELEASE/server/server.pck"
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN" --pack "$RELEASE/client/index.pck"
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN" --pack "$RELEASE/client/native/macos-arm64/game.pck"
```

Generate a separate paid source tree for each target. For the clean source
gate use `prepare_paid.py` without an export target, import the generated project
and run the World checkout's `tools/check_client_dependencies.py --project "$PAID"`.
For direct export, add the matching `--export-target` before the first import.
The optional `--sdk-cache` must point to a verified stock 1.5.30 project.
Never reuse a Web conversion for a native pack.

```sh
python3 tools/mercer/prepare_paid.py --out "$WORLD/tmp/paid-web" --export-target web
python3 tools/mercer/prepare_paid.py --out "$WORLD/tmp/paid-mobile" --export-target native
python3 tools/mercer/prepare_paid.py --out "$WORLD/tmp/paid-mac" --export-target native
gamewave build local --project "$WORLD/tmp/paid-web" --godot "$GODOT_BIN" --targets web --out "$OUT/web"
gamewave build local --project "$WORLD/tmp/paid-mobile" --godot "$GODOT_BIN" --platform mobile --out "$OUT/mobile"
gamewave build local --project "$WORLD/tmp/paid-mac" --godot "$GODOT_BIN" --targets macos-arm64 --out "$OUT/mac"
```

Use the paid delivery check after the CLI build. It checks the inventory
against the files on disk and runs the test-isolation and client dependency
checks on every PCK. Mobile also checks the frozen build plan, game ID, SDK,
default tier and correspondence between packs and per-tier manifests.

```sh
python3 tools/mercer/check_delivery.py --project "$WORLD/tmp/paid-web" --target web --delivery "$OUT/web" --godot "$GODOT_BIN"
python3 tools/mercer/check_delivery.py --project "$WORLD/tmp/paid-mobile" --target mobile --delivery "$OUT/mobile" --godot "$GODOT_BIN"
python3 tools/mercer/check_delivery.py --project "$WORLD/tmp/paid-mac" --target macos-arm64 --delivery "$OUT/mac" --godot "$GODOT_BIN"
```

For diagnosis, rerun an individual check with the matching project and an absolute pack path.

```sh
python3 tools/check_test_isolation.py --project "$PAID" --godot "$GODOT_BIN" "$PACK"
python3 tools/check_client_dependencies.py --project "$PAID" --godot "$GODOT_BIN" --pack "$PACK"
```

Open both real Web exports in a cross-origin isolated browser with WebGL 2.
Click the first chapter and inspect the loading handoff and actual game scene.
A menu alone can hide a missing chapter resource. The old South Passage
doorframe referenced a filtered file. Its replacement points to the
byte-identical hazard texture already used by a packaged barricade.

Test the paid Web build in the GameWave Web host. In a plain browser, the
standard host profile in the 1.5.30 client-only template produced repeated
JavaScript evaluation errors even though the title screen loaded. Keep the
host profile intact and record that case separately. Verify a cancelled
attempt, a retry, a confirmed host receipt and a restore in the test host
before approving payments.

Use the exact source root that produced the pack when repeating the isolation
check. Keep the generated paid exports in distinct private copies. A concurrent
snapshot taken while the generator writes under `tmp/` can carry duplicate
import records for real production resources. Compare those records against
the export source before rerunning the check on the same pack. Preserve both
the check and the pack digest.

## Rendered comparison

Use two immutable imported copies. For PCK runs supply both `--before-pack`
and `--after-pack` with the matching source roots. The harness invokes the
same external probe from the updated checkout for both inputs.

```sh
python3 tools/benchmark_entry.py --before "$BEFORE" --after "$AFTER" \
  --godot "$RENDERED_GODOT" --tier medium --pairs 20 --out "$STUDY"
```

Every pair starts the versions in alternating order. Each version gets a new
private user profile, then a repeat process using that profile. Twenty pairs
produce 80 launches. Use an empty result directory. The optional `--resume`
rechecks experiment identifiers and completed receipts. Keep the window
visible and record any change to its position. Save the manifest, partial
CSV, process log and receipt hashes before resuming. Keep incomplete attempts
outside the completed sample tree. If a fresh run timed out, also archive
that isolated profile and restart it with a fresh one. If a repeat is
interrupted, preserve both runs for that pair and the affected profile.
Avoid treating a partially written profile as the original repeat baseline.
Retain completed slow runs, report attempts separately and compare receipt
hashes after the restart.
Require `ENTRY_COMPARISON_COMPLETE 80`, final `samples.csv`, `summary.json`
and a consistent engine, backend, tier and route. Compare medians and
nearest-rank P95. Record the worst frame and any focus loss.

The rendered debug probe uses a 1280 × 720 viewport, 30 fps cap, dummy audio
and the mobile entry path. It waits for a drawn cover, taps a visible chapter
button, skips the opening, checks movement, finds a visible opponent, fires
and measures an explosion. Times start at the Godot monotonic clock origin.
The first frame excludes blank bootstrap draws. A post-draw timestamp measures
engine submission. Physical display delay, audio output, installation,
download and process creation need separate measurements.

The cold menu target is a median reduction of at least 10%. The repeat menu,
chapter transition, first shot and explosion each have a 5% P95 regression
budget. Report each limit independently. Keep changes to authored content
separate from a comparison using equal content. Do not clear driver caches,
change a real player profile or discard slow samples. Retest on target phones
and in the host before treating desktop observations as mobile release results.

Use `tests/seven/mobile_loading.gd` with `route=12345 verify_detail` and
`android_loading_test android_audio_test` for rendered tier checks.
Repeat with `serial_loading_test`, `route=112`, `route=21` and the separate
`route=1 full_opening` variant. Exercise the two chapter entries, Foundry
checkpoint order, restore, absent Host, quality reentry and settings. Require
the expected result marker, successful JSON receipt and a clean engine log
for each rendered test. Never infer success from exit code alone.

## Regression checks for the first playable frame

Set `CHECK_OUT` to a new absolute directory per run. Use private `HOME` and
`G2_GODOT_HOME` directories. Run one rendered client at a time, with VSync
disabled. Require the JSON receipt, the named marker with zero failures, a
clean engine log and a normal process exit. A successful marker followed by
a shutdown timeout is an incomplete run.

| Script under `tests/seven/` | User arguments | What to inspect |
| --- | --- | --- |
| `campaign_plan.gd` | `tier=medium` | Run uncapped under Compatibility and Mobile/Metal. Nine passes separate camera, chapter and tier changes. A cached plan and an accelerated pass are recorded separately. |
| `startup_comparison.gd` | `android_loading_test android_audio_test tier=medium strict_entry full_story` | Let the opening finish. On the first playable draw, the map must fit the objective and leave the left stick free. Verify movement, a visible enemy, one spent round, a visible muzzle and a damaging blast. |
| `field_handoff.gd` | No overrides, rendered desktop | Require `FIELD_HANDOFF_RESULT checks=51 failures=0`. First touch must keep the pointer free. A real mouse may take control, with no shot on capture. Repeat with a tablet viewport and on chapter reentry. |
| `quest_route.gd` | `order=low_high` and `order=high_low` | Tap the journal as the lift rises and the core cools. The mechanism and its pressure sound must pause and resume together. |
| `score_routes.gd` | `android_loading_test android_audio_test`, then no overrides | Verify all five chapters on the mobile path and the desktop path. The audio-only override deliberately mixes a desktop loader with the mobile audio path. |
| `lesson_check.gd` | See the [touch rehearsal](../tests/seven/lesson.md) | Check reachable enemies, a held scope, each valve, gesture cancellation and actual button rectangles. |

Repeat the first-touch check in a browser with the World Web pack. Start with
a new profile, touch the first level button, then walk and fire simultaneously.
Check the ammunition change, pause, map and resume at 960 × 540 and 844 × 390.
Record pointer lock changes, failed asset requests and page errors. Cover
physical phones and operating-system backgrounding in the host before release.

The shared campaign test helper waits for the configured scene to attach
`GameRoot` after asynchronous reads. It does not decide when input is ready.
Each caller must verify its own loading cover, story and camera state.
