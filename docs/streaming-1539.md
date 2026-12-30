# Campaign release preparation with GameWave SDK 1.5.39

Use a separate release copy. Launching the editor or exporting the authoring
project directly keeps the original media and direct resource reads. A streamed
build must use the generated project with its own gamewave-resource-packs.json.

## Reproduce

Run in the checkout based on 1e8b2318 with Python 3.12, fontTools, the Studio
GameWave CLI and the Studio Godot 4.7.2 editor binary. The Godot 4.8 desktop
editor also runs the source QA probes. It cannot replace the pinned mobile builder.

```sh
bash tools/install_webrtc_native.sh
gamewave sdk check
python3 tools/field/stream_release.py --out tmp/stream-source --godot "$GE"
gamewave packs check --project tmp/stream-source --json
gamewave build local --project tmp/stream-source --platform mobile --profiles mobile-high,mobile-mid,mobile-low --godot "$GE" --out "$PWD/tmp/stream-mobile"
python3 tools/field/check_stream_delivery.py tmp/stream-mobile --project tmp/stream-source
PACK="$PWD/tmp/stream-mobile/client/native/mobile-arm64/game.pck"
python3 tools/check_client_dependencies.py --godot "$GE" --project tmp/stream-source --pack "$PACK"
python3 tools/field/test_stream_runtime.py --godot "$GE" --out tmp/entry-test --entry --films "$PACK"
gamewave build local --project tmp/stream-source --targets server --godot "$GE" --out "$PWD/tmp/stream-server"
python3 tools/check_server_pack.py --godot "$GE" tmp/stream-server/server/server.pck
python3 tools/field/stream_release.py --out tmp/stream-web-source --godot "$GE" --local-web
gamewave build local --project tmp/stream-web-source --targets web --godot "$GE" --out "$PWD/tmp/stream-web"
```

The local WebFixed diagnostic disables the mobile texture variant of the
Web preset in its own copy. This matches the existing desktop-only Web
import and avoids changing the shared ETC2 setting used by the Android
builder. Keep the default release source for hosted builds. See
[the prior publishing notes](launch-release-20261228.md) for the failed
Android import when that setting was enabled. The Studio editor requires
a configured Web template directory even for a local release-only build.

The generator refuses to overwrite an existing output folder. Use fresh paths
for each run. Keep the original checkout and its unrestricted font sources.
The script copies the official SDK with its templates and lock. The project
compatibility step in tools/sdk_compat.py keeps the GameConfigReader type
outside the client parse tree. Both editions use Host localization. No game
code implements a second telemetry timer, upload destination or pack cache.

## Boundaries

* Boot contains the entry scripts, SDK, localization, ICU, small font subsets,
  shaders and a local tap/click target exercise. Transfer progress counts
  verified compressed bytes. The exercise never signals a campaign attempt.
* Station dependencies include computed resource paths. The list in
  tools/field/station_assets.txt records the cold station trace. Recheck it
  after changing menu art, shaders or equipment. Inspect the output log of
  tests/seven/mobile_loading.gd with verbose resource logging up to LOAD_SAMPLE menu.
* The shared field set and the selected map are required before reading level
  resources. Only the first two free chapters are eligible for map prefetch.
  Ticket approval precedes any paid chapter request. The client never uses
  downloaded data to authorize a purchase. A failed transfer leaves the
  campaign behind the loading cover with retry or back.
* Original Theora media is stored losslessly in Resource data parts for the
  supported Schema v2 formats. Playback uses the verified reconstructed stream.
  The film for the next transition is optional. If it misses its deadline the
  existing regular loading cover handles the transition. The report movie
  begins downloading in chapter five. Each active game keeps mounted PCKs
  until process exit. The extracted files reuse fixed names in user storage.
* The SDK selects the current Host catalog and cache. For local inspection
  only, serve the matching profile's resource-packs directory on loopback.
  Never mix mobile profiles. Preserve the boot manifest and the downloadable
  files from the same build. The client gate checks the server dependencies
  during mount and again on every actual chapter load.
* Mobile boot PCK bytes, compressed bytes, follow-up downloads and first-control
  latency are separate measurements. The data packs do not include the Host
  executable or the Web assembly runtime. A desktop GPU does not establish
  phone timings, memory pressure or thermal performance.

## Hosted verification

The target is the existing World manifest. The separate historical client-only
recipe has a duplicate game ID in this revision. Do not generate a second
binding or replace the World with that client. The optional server bots module
is absent from the isolated build. The campaign and World scene do not call it.
A Studio user with Bot borrowing must update the companion to the same revision
before using it for an unrelated server bot workflow.

For a signed testing launch, verify field_ready_v1, field_gate_v1 and
field_outcome_v1 against the client event source for the actual release.
Local acceptance is not collector delivery. Inspect first_playable_frame and
playtime on an eligible public launch. Keep publication and promotion separate.
Use the Studio release manager for production promotion.

## Local measurements on 2026-12-29

The previous mobile-mid delivery from 1e8b2318 contained 301,649,572
boot bytes and 243,161,672 gzip bytes. In a fresh local build with the
1.5.39 SDK the three profiles returned the following byte counts. The last
column sums compressed boot, station, shared field and map 1. It excludes
the Host executable, optional films, full World fonts and protocol overhead.

| Profile | Boot | Boot gzip | Through map 1 |
| --- | ---: | ---: | ---: |
| mobile-low | 26,092,264 | 11,910,006 | 70,690,075 |
| mobile-mid | 26,261,112 | 12,079,241 | 83,324,205 |
| mobile-high | 28,456,520 | 14,275,475 | 142,636,845 |

Each profile had 89 groups of files with 2,371 distinct deferred paths and
zero boot overlap. All 290 delivery files passed the verifier. Both client
routes passed on all tiers. The mobile-mid cold campaign probe fetched 82
packs including all nine film streams. The reconstructed streams matched
the source hashes. A second run after stopping the local server transferred
zero bytes. An empty offline cache could not advance into a missing map.

Two independent mobile-mid runs reached the menu in 9.30 and 9.43 seconds
and showed the first chapter in 27.63 and 28.33 seconds from the launch
scene. These measurements used a loopback server, cold app directories
and an M2 Mac with ETC2 software conversion. The chapter marker occurs
during the opening film. It cannot serve as a first-control or phone metric.

For a rendered shader probe, use the test script from the checkout and
run from an empty host project with WebRTC installed. Use a fresh app data
directory. Never clear another player's saves or the OS driver cache.

```sh
"$GE" --path "$HOST_DIR" --main-pack "$PACK" --rendering-method gl_compatibility --audio-driver Dummy --script "$PWD/tests/seven/shader_warm.gd" -- --all-layers
```

Check WARM_RESULT and the engine error stream. In this run 246 source
shaders on Godot 4.8 and 214 delivered shaders on Studio 4.7.2 each drew
twice without an error. Per-shader isolated draws include submission,
viewport and scheduling costs. Adding them does not measure launch time.
No browser, physical Android device or hosted collector is covered by this test.

The local server PCK passed startup and listener shutdown with 1,805
inventory entries. The standalone desktop WebFixed diagnostic exported
a 28,372,388 byte PCK and a 14,252,795 byte gzip file. All 100 artifacts
passed the inventory check, including 89 packs. The separate WebAssembly
runtime is 37,713,190 bytes before compression. A loopback browser test
must supply the public resource pack base URL, for example by passing
--resource-packs-url=http://127.0.0.1:PORT/resource-packs in its disposable
shell. Keep that argument out of the hosted source. The browser downloaded
all 26 station packs. WebGL reported long entry_frame_gap warnings during
warmup. Profile real devices before changing the warmup budget. Do not
use the pack byte reduction to predict a frame time improvement.

The mobile PCKs have the same SHA-256 per shader across all three tiers.
A separate recovery probe restored the loopback endpoint after the retry
control appeared. Pressing it brought up the menu without restarting.
