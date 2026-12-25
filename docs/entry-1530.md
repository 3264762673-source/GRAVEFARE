# GRAVEFARE entry and regression checks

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
Check the session marker and one join per attempt. Exercise cancellation,
double taps and teardown in `tests/seven/session_warmup.gd`. The loopback tests
cover admission, progress RPCs, store contention and reentry. A production
HTTP 409, platform identity, public WebRTC and real purchases require separate
hosted verification.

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
rechecks experiment identifiers and completed receipts. Preserve failed
attempts for diagnosis. An incomplete observation is never silently replaced.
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
