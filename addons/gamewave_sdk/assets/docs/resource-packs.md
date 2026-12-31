# Download content on demand

Use `gamewave_sdk/assets` when the first playable area should load before distant
maps or large optional content. It downloads independent Godot PCKs and makes
their resources available to `load()`. Your game still chooses areas, builds
scenes and decides when terrain/collision is ready for the player.

## Prepare a small first area

1. Install `gamewave_sdk` with the CLI (or initialize a current template).
   Its `assets/` module is included; there is no separate assets package.
2. Keep scripts, shared dependencies, routing information and the first playable
   area in the initial game pack. Export deferred areas as **independent PCKs**
   with unique `res://` resource paths. Do not `preload` deferred scenes from the
   initial game. Splitting one compressed PCK into byte chunks does not do this.
3. *(Manual / Schema v1 workflow only; skip steps 3–4 when using Schema v2 below.)*
   Prepare those PCKs with the installed CLI:

   ```bash
   gamewave web packs ./raw-region-pcks --out ./release/client/resource-packs
   ```

   Use `gamewave web packs --help` for command options. A source named
   `region_0_0.pck` produces the pack ID `region_0_0`. Let the CLI generate the
   manifest and hashes; do not hand-build them.
4. *(Manual / Schema v1 workflow only.)* Include the generated `manifest.json`
   in the initial game, for example at `res://resource-packs/manifest.json`.
   Ensure JSON is included by your export preset. Deliver the generated
   `.pck.gz` files at one public HTTPS directory; Web downloads need CORS
   permission for the game's origin.

Keep one manifest and content directory per release. The loader verifies them
before mounting. The initial pack must be playable without distant downloads.

## Declare packs (Schema v2, recommended)

Ordinary single-PCK games do not need `gamewave-resource-packs.json`.

For games with deferred resource packs, prefer **Schema v2** declarative rules in
`gamewave-resource-packs.json` at the project root (regular non-symlink file,
`<= 2 MiB`). You do not need to run `PCKPacker` locally, commit
`resource-packs/*.pck.gz` binaries, or maintain manual pack exclusions in
`export_presets.cfg`:

```json
{
  "schema_version": 2,
  "base_url_argument": "--resource-packs-url",
  "exclude": [
    "**/source/**",
    "**/tools/**",
    "**/*.blend",
    "**/*.uid"
  ],
  "packs": [
    {
      "id": "region_cosmic",
      "include": [
        "res://systems/pets/common/models/pet_cosmic_*.tscn",
        "res://assets/pets/pet_cosmic_*/**"
      ],
      "exclude": [
        "res://assets/pets/**/preview/**"
      ]
    },
    {
      "id": "guardians_far",
      "retention": "core",
      "include": [
        "res://systems/guardians/client/models/npc_*.tscn",
        "res://assets/guardians/npc_*/**"
      ]
    }
  ]
}
```

Schema v2 field constraints and restricted glob rules:

- **Top-level fields**: `schema_version` (required integer `2`), `packs`
  (required array of `1`–`128` entries), optional `base_url_argument`
  (matching `^--[a-z][a-z0-9-]{0,62}$`, non-null and non-empty), and optional
  `exclude` (array of up to `128` glob patterns). Unknown fields and Schema v1
  artifact fields (`codec`, `files`, `file`, `sha256`, `compressed_sha256`,
  `bytes`, `compressed_bytes`) are strictly rejected.
- **Pack fields**: `id` (required, matching `^[A-Za-z0-9_.:-]{1,128}$`, unique
  case-insensitively across `packs`), `include` (required non-empty array of
  globs), optional `exclude` (pack-level globs applied after `include`, unioned
  with top-level `exclude`), and optional `retention` (`"core"` or
  `"standard"`, default `"standard"`).
- **Restricted POSIX glob syntax**: optional `res://` prefix, `/` separators
  only, no leading/trailing `/`, no `//`, `.`, `..`, `\`, or ASCII control
  characters; supports `*` (within one segment), `?` (single Unicode character
  within one segment), and `**` only as a standalone path segment (`a/**/b`
  matches `a/b` as well as nested paths). Character classes (`[...]`) and brace
  expansion (`{a,b}`) are rejected with `PACK_RULE_INVALID`, as are `include`
  patterns whose literal prefix targets reserved directories (`addons/`,
  `resource-packs/`, `native/`) or dot-prefixed segments (`.godot/`, `.git/`).
- **Matching & exclusions**: rule matching is case-sensitive while cross-pack
  overlap detection is case-insensitive (`PACK_RULE_OVERLAP`). Excluding a
  source path (such as `**/*.png`) automatically excludes its `.import` sidecar.
  Reserved directories, `.gdignore` trees, `tests/`, and `importer="keep"`
  sidecars are skipped automatically.

How Schema v2 builds work:

- **Deterministic post-import resolution**: after `godot --editor --import`
  completes, the builder expands each pack's `include` / `exclude` globs,
  automatically maps importable source assets (`.glb`, `.png`, `.jpg`, `.webp`,
  `.wav`, `.ogg`, `.ttf`, etc.) to their `<file>.import` sidecars and
  `.godot/imported/*` outputs, and never moves scripts or non-asset files
  (`.gd`, `.gdshader`, `.json`, `.uid`, `.md`) into deferred packs (they follow
  normal boot export rules).
- **Automatic boot exclusion on every platform**: Web, macOS, Windows, and
  Mobile builds all rebuild deferred packs from Schema v2, write the compiled
  runtime Schema v1 catalog into `res://gamewave-resource-packs.json` and
  `res://resource-packs/manifest.json`, and automatically add deferred pack
  files to each target preset's `exclude_filter` so the boot PCK never overlaps
  with deferred packs.
- **Decoupled from texture format rewriting**: when `gamewave-build-profiles.json`
  (`schema_version: 2`) is **not** present, Web and desktop targets keep the
  project's original texture compression settings while still rebuilding
  deferred packs and excluding them from the boot PCK. Add a `schema_version: 2`
  `gamewave-build-profiles.json` only when you also want per-target texture
  format rewriting and custom mobile texture caps.
- **Zero runtime SDK changes**: `GameWaveResourcePacks` always consumes the
  standard runtime Schema v1 catalog produced by the builder.
- **Offline and local validation**: validate rules locally before uploading with
  `gamewave packs check` (or `gamewave packs check --json`), and verify full
  local exports with `gamewave build local --platform mobile` or
  `gamewave build local --targets web`. Invalid globs fail with
  `PACK_RULE_INVALID`, cross-pack overlaps with `PACK_RULE_OVERLAP`, and empty
  packs with `PACK_RULE_EMPTY`.

## Legacy Schema v1 declarations and boot exclusion ownership

Existing projects using Schema v1 (`gamewave web packs ... --plan-out ./gamewave-resource-packs.json`)
remain supported with two distinct boot `exclude_filter` ownership modes:

1. **Mode A — explicit `gamewave-build-profiles.json` (`schema_version: 2`)**:
   - Cloud builds rebuild deferred packs for **Web, macOS, Windows, and Mobile**,
     rewrite target texture formats, and automatically inject deferred pack files
     into every target preset's `exclude_filter` (removing the need for manual
     pack exclusions in `export_presets.cfg`).

     ```json
     {
       "schema_version": 2,
       "texture_roots": ["assets"],
       "profiles": {
         "mobile-high": 0,
         "mobile-mid": 512,
         "mobile-low": 256
       },
       "target_profiles": {
         "mobile-arm64": {
           "profiles": ["mobile-high", "mobile-mid", "mobile-low"],
           "default_profile": "mobile-mid"
         }
       }
     }
     ```

   - See `gamewave build local --help` for local multi-target verification
     options (`--platform mobile` and `--targets`).

2. **Mode B — default mobile profile builds (without `gamewave-build-profiles.json`)**:
   - Eligible Godot projects automatically build default mobile quality tiers
     (`mobile-high`, `mobile-mid`, `mobile-low`) when supported by the server.
   - Commit a full schema-1 `gamewave-resource-packs.json` at the project root
     so mobile tiers can re-import textures, rebuild deferred packs, and
     automatically exclude them from the mobile boot PCK.
   - **Boot exclusion boundary**: in Schema v1 Mode B, Web and desktop primary
     builds still reuse the uploaded static `resource-packs/*.pck.gz` payloads,
     so the project **must** maintain matching `exclude_filter` entries in
     `export_presets.cfg` for Web/desktop presets to prevent boot/pack overlap.
     Upgrade to Schema v2 to let the builder own boot exclusion across all
     platforms automatically.
   - Verify default mobile profiles locally before publishing with:
     `gamewave build local --platform mobile`.

Generate and pre-validate a Schema v1 `gamewave-resource-packs.json` alongside
local packs with the CLI:

```bash
gamewave web packs ./raw-region-pcks --out ./resource-packs --plan-out ./gamewave-resource-packs.json
```

`--plan-out` writes the full schema-1 SDK gzip catalog (identical to
`resource-packs/manifest.json`, including `generator`, `codec`, and per-pack
`file`, `sha256`, `compressed_sha256`, `bytes`, `compressed_bytes`, and
`files`). Keeping the full catalog at `res://gamewave-resource-packs.json` is
required in Schema v1 Mode B so Desktop Player 2 can validate and launch the
sealed desktop main PCK, while mobile profile rebuilds read `id` and `files`
from the same file and rewrite it with each profile's rebuilt catalog. Do not
replace `res://gamewave-resource-packs.json` with a stripped `{id, files}` file
in Schema v1 Mode B.

Shared limits enforced for both Schema v1 and Schema v2:

- Stable source paths (`res://...` ending in `.tscn`, `.scn`, `.tres`, `.res`,
  or `.import`) must lie outside reserved directories (`addons/`,
  `resource-packs/`, `native/`, and dot-prefixed directories). For Schema v1,
  keep each `.import` sidecar in the same pack as its `res://.godot/imported/*`
  outputs; Schema v2 performs this association automatically after import.
- Paths must be unique across packs (case-insensitive), with at most 128 packs,
  20,000 files total, and 2 MiB serialized catalog size (matching Desktop
  Player 2's ceiling and within the Worker's 4 MiB limit). Each built pack must
  stay within 32 MiB raw and 8 MiB gzip.

## Load an area on the client

Attach the following script to a Node in the initial client scene. Set `base_url`
in the Inspector to the HTTPS directory containing the generated pack files.
Set the pack ID and scene path to match your exported area. In this example
the player needs the area before the first playable frame. Pass `true` on
the initial request and every retry. For an optional prefetch or a later
area change, use `await packs.ensure(pack_id)` instead.

```gdscript
extends Node

signal area_loaded(area: Node)
signal area_failed(code: String)

const Packs = preload("res://addons/gamewave_sdk/assets/resource_packs.gd")
@export var base_url: String
@export var manifest_path := "res://resource-packs/manifest.json"
@export var pack_id := "region_0_0"
@export var scene_path := "res://regions/0_0.scn"
var packs: GameWaveResourcePacks

func _ready() -> void:
    var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
    if not parsed is Dictionary:
        _fail("Invalid or missing pack manifest")
        return
    packs = Packs.new()
    add_child(packs)
    var error := packs.configure(parsed, base_url)
    if error != OK:
        _fail("Pack configuration failed: " + error_string(error))
        return
    await load_start_area()

func load_start_area() -> void:
    var result := await packs.ensure(pack_id, true)
    if not result.ok:
        _fail(result.code)
        return
    var scene := load(scene_path) as PackedScene
    if scene == null:
        _fail("Mounted pack does not contain the expected scene")
        return
    var area := scene.instantiate()
    add_child(area)
    area_loaded.emit(area)

func _fail(code: String) -> void:
    push_error(code)
    area_failed.emit(code)
```

Expected result: the selected pack downloads (or is reused from the verified
cache), its scene loads, and `area_loaded` fires. In your game's travel handler,
wait for both this result and any game-owned scene/collision setup before allowing
movement. A mounted pack alone does not guarantee terrain is playable.

Always bind this script with `const Packs = preload("res://addons/gamewave_sdk/assets/resource_packs.gd")`
and instantiate it via `var packs := Packs.new()` rather than calling `GameWaveResourcePacks.new()`
or reading static constants through the global class name. Type annotations such
as `var packs: GameWaveResourcePacks` remain safe, while bare runtime lookups on
`GameWaveResourcePacks` can be shadowed by a same-named native plugin singleton
on Android hosts.

Connect the retry button for a failed download to `load_start_area()` on the
same node. For multiple packs, call `await packs.ensure(id, true)` for each
pack that blocks the first playable frame. Keep the same loader, ID and flag
on retry. Use `await packs.ensure(id)` for later travel, even if the next
area requires that pack. Wait for successful loading before allowing movement.
See [failure telemetry](#failure-telemetry) for how the SDK records the outcome.

If separate download directories require multiple loaders, configure each with
the same complete release manifest and its own `base_url`. The SDK reuses the
most recently validated matching catalog across loaders; download options,
pending work and cancellation remain independent. Parse the JSON once in the
game and pass the resulting Dictionary to each loader to avoid repeated JSON
parsing. The SDK does not modify that Dictionary. Changing catalog fields or
paths triggers validation again and does not alter an already configured loader.
Repeated configuration still compares the catalog content synchronously; reuse
does not skip download hash checks or process-wide mount conflict checks.

## Local development fallback (Godot editor and direct local runs)

When using Schema v2, the source tree has no prebuilt
`res://resource-packs/manifest.json` and `res://gamewave-resource-packs.json`
holds `schema_version: 2` build rules until cloud or `gamewave build local`
export compiles the runtime Schema v1 catalog into the exported PCK. During
local Godot editor or direct `godot --path` runs, initialize the loader once and
fall back directly to `load()` when no runtime Schema v1 catalog is present:

```gdscript
extends Node

const Packs = preload("res://addons/gamewave_sdk/assets/resource_packs.gd")
@export var base_url: String
@export var manifest_path := "res://resource-packs/manifest.json"

var _packs: GameWaveResourcePacks
var _loader_initialized := false
var _use_direct_load := false

func _ensure_loader_initialized() -> bool:
    if _loader_initialized:
        return _use_direct_load or _packs != null
    _loader_initialized = true
    if not FileAccess.file_exists(manifest_path):
        _use_direct_load = true
        return true
    var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
    if not parsed is Dictionary or parsed.get("schema_version") != 1 or parsed.get("codec") != "gzip" or not parsed.get("packs") is Array:
        _use_direct_load = true
        return true
    var candidate := Packs.new()
    add_child(candidate)
    if candidate.configure(parsed, base_url) != OK:
        candidate.queue_free()
        return false
    _packs = candidate
    return true

func load_area_scene(pack_id: String, scene_path: String, required_for_startup := false) -> PackedScene:
    if not _ensure_loader_initialized():
        return null
    if _use_direct_load:
        return load(scene_path) as PackedScene
    var result := await _packs.ensure(pack_id, required_for_startup)
    if not result.ok:
        return null
    return load(scene_path) as PackedScene

# First playable area and retries:
# var spawn := await load_area_scene("region_0_0", "res://regions/0_0.scn", true)
# Later travel:
# var next := await load_area_scene("region_1_0", "res://regions/1_0.scn")
```

Note: if a leftover local Schema v1 `res://resource-packs/manifest.json` still
exists in your working tree while running unpacked in the editor without a
configured `base_url`, remove the stale local `resource-packs/` directory after
migrating to Schema v2 so local runs cleanly take the direct `load()` path.

## Limits that affect game design

- Each raw PCK is at most 32 MiB and each compressed download at most 8 MiB.
  Split larger content at build time; smaller packs also reduce decode/mount stalls.
  A catalog entry above either limit makes `configure()` return `ERR_INVALID_DATA`
  and install nothing (an earlier catalog stays installed); `ensure()` of an id that
  is not in the installed catalog returns `PACK_UNKNOWN`.
- A pack is written to the cache and mounted only after its full length and SHA-256
  checks pass, so a failed download mounts nothing and caches nothing. A file in the
  `user://` cache (native builds, and Web builds without the platform bridge or
  `cache_game_id`) that fails the check is deleted and downloaded again. Other Web
  builds keep no `user://` copy: with the platform's browser cache, a bad cached copy
  makes `ensure()` fail (for example `PACK_DOWNLOAD_HASH` or `PACK_HASH`), the SDK
  does not delete it, and whether a later `ensure()` downloads it again depends on
  that cache; without it, every page load downloads again. A verified pack that then fails with
  `PACK_MOUNT` or `PACK_FILE_CONFLICT` can remain in the `user://` cache.
- Downloads are serial by default. Optional `configure` settings allow bounded
  overlap, but a first integration can keep the defaults.
- A failed request does not retry forever. `cancel_pending()` or removing the
  loader cancels pending work; already mounted content remains available.
- Ordinary HTTP uses a 120-second total deadline and a separate 15-second
  no-byte-progress deadline, including the initial response wait. Web cache
  downloads use the host default of 120 seconds per attempt (up to three
  attempts) for these pack sizes: current hosted Web runtimes apply a
  30-second no-progress deadline across both response headers and body reads
  with jittered retry backoff, whereas standalone CLI-prepared Web caches use
  a 15-second no-progress deadline and earlier immutable hosted releases retain
  their published limits (including 15-second header / 30-second body waits).
  Controlled Native hosts own their download deadlines (120 seconds total,
  15 seconds no-progress). Separate from a host's per-attempt download budget,
  the SDK waits at most 130 seconds for a terminal reply on capability-host
  pack requests (both Web and Native). Older hosts retain their existing
  shorter limits. `PackResult.timeout_kind` and `download_attempt` add optional
  diagnostics on ordinary HTTP and the earlier managed Web cache adapter;
  capability-host pack requests return the failure code without populating
  those two fields (hosted Web failure logs record the timeout phase). Existing
  failure codes, `configure` options and `ensure` calls are unchanged, and
  hosts that do not report those fields remain supported.
- Godot cannot unmount a PCK. Changing scenes does not free all mounted pack data;
  measure memory on long journeys. Use a fresh page/process to change the catalog.
- This changes client content delivery, not server maps, multiplayer entry or
  the amount of engine code downloaded at startup.

## Verify the player experience

Block distant downloads and confirm the first area still works. Then travel to
another area, repeat with slow/offline/corrupt downloads, and confirm the game
waits safely and offers retry. Revisit an area to check cache reuse. Test the
actual Web export as well as native when both are supported, and measure initial
download size, time to play and memory during long travel.

On controlled Web, `packs.configure(manifest)` resolves packs beneath the bound
client root at `resource-packs/` and obtains the current game identity from the
standard host adapter. Native callers still pass an explicit pack directory. Explicit Web
directories keep their existing meaning; the host client root is unchanged.

## Runtime Host capabilities

A controlled Native or Web build using the current Runtime Host can call
`packs.configure(manifest)` and then `await packs.ensure(pack_id)`. The SDK
requests the pack by catalog ID. The Runtime Host resolves it against the
bound release and owns downloads and cache reads. The SDK still checks the
catalog hash, writes the verified PCK to runtime storage, checks for file
conflicts and mounts it. The mounted PCK remains readable after the cache
lease is released and after the loader exits. Controlled Native uses the
Host-selected virtual directory `user://gamewave-resource-packs` on isolated
clients; earlier Hosts retain the launcher's private scratch directory. Games
keep the same calls and do not select a mount directory. Images remain available
through scene exit callbacks and are removed at launch teardown. A Host policy
denial returns `resource_pack_policy` (or `RESOURCE_REJECTED` on Android
Runtime Hosts when a pack request or delivery is rejected by host policy);
transport failures retain `PACK_HOST_DOWNLOAD`. Both `resource_pack_policy`
and `RESOURCE_REJECTED` are preserved in failure telemetry rather than folded
into `PACK_HOST_ERROR`. Treat a policy denial as terminal for that release,
rather than retrying another download route. The Native
runtime admits at most 4096 catalog entries and 2 GiB of mounted pack bytes,
matching the controlled package size ceiling.

A Web pack may return a confirmed persistence result in the same `PackResult`
that reports the mount. Keep the `pack_cache_settled` handler if the game
displays cache status. It also receives a detached terminal result when a
receipt is available. The SDK reads shared-cache statistics from the Runtime
Host snapshot. Unknown numbers remain `-1`. `await packs.clear_cache()` keeps
the same scoped persistent-cache behavior on earlier and capability Web Hosts.
Its `CacheClearResult` retains the request ID, storage instance, new epoch and
deleted byte count. Clearing does not delete saves or unmount content already
loaded by this process. A cancelled or replaced caller cannot confirm deletion;
an unconfirmed result remains `UNKNOWN` and is never automatically replayed.

## Earlier managed Web adapters

From 0.3.0, Web clients can opt in with the loader-bound platform game ID. Existing
two-argument calls in ordinary Web exports and native raw cache behavior are
unchanged. An ordinary Web export has neither the fixed platform bridge nor a
Builder-selected standard host profile; with an explicit URL, it downloads and
verifies packs through the raw cache. An explicit `cache_game_id` requests managed
caching and returns `ERR_UNAVAILABLE` when no host is selected; it never enables
unauthenticated managed storage or silently falls back.

On fixed or standard platform hosts, the SDK resolves the host identity even for
two-argument calls. A missing/failed identity or a mismatch with the explicit cache
game ID or configured project game ID rejects configuration before downloading.
A failed host snapshot never reclassifies that host as an ordinary Web export.
The Builder and CLI select the existing host profile during preparation; games
need no additional setting or setup call.


```gdscript
packs.pack_cache_settled.connect(on_pack_cache_settled)
var error = packs.configure(catalog, base_url, {"cache_game_id": published_game_id})
if error != OK:
    return
var result = await packs.ensure("region_0_0")
if result.ok: # The raw pack is verified, written and mounted now.
    enqueue_region_scene("region_0_0")
# result.persistence may still be PENDING. The signal reports a detached
# terminal result; it never mutates the already returned runtime result.
```

The publisher/CLI supplies `GameWaveResourceCacheV1`. SDK retains download
credits through asynchronous persistence settlement, serializes writes/mounts,
then authorizes the browser commit. When the host advertises
`sdk_pack_raw_v1`, both network and persistent-cache reads verify compressed
bytes, decompress and verify the raw PCK asynchronously in the browser, using a
Dedicated Worker where available. The
host hands the verified raw bytes to the SDK and persists the same gzip
representation. Earlier hosts use the SDK verification path. Games use the
same manifest, `configure()` and `ensure()` calls. On this host path,
`verify_decode_ms` reports the elapsed host decode and raw verification stage. Browser
storage failure cannot turn a successful mount into a load failure or trigger
another download. A different loader-bound game ID rejects configuration. Missing
or incompatible cache ABI keeps verified network loading and reports persistence
`UNAVAILABLE`; it never falls back to writing raw Web packs in `user://`.

Raw Web packs live in `/gamewave-runtime/<Module UUID>/packs/<raw SHA>.pck` on
the probed MEMFS mount. Neither IDBFS nor OPFS is accepted. Mounted files remain
until Module teardown, including after Node exit, cancellation or browser cache
clear. This runtime directory is separate from the game's `user://` save root;
opting into resource caching does not itself enforce save isolation or remove
stock JavaScriptBridge capabilities.

`PackResult.ok` and `runtime_status: MOUNTED` mean usable this run. `cached` keeps
its reuse meaning. `cache_source` distinguishes `network`, `browser`, `native_raw`
and `mounted`; none promises offline availability. Persistence is separately
`NOT_REQUESTED`, `PENDING`, `STORED`, `ALREADY_STORED`, `SKIPPED_BUDGET`,
`UNAVAILABLE`, `REVOKED` or `FAILED`, with `persistence_error`, task and epoch
diagnostics. Query, network, decode/verify, file write, mount and persistence
timings are distinct. Warm native validation is now timed too. Network bytes
exclude raw decoded bytes and browser hit bytes.

`await packs.get_cache_stats()` returns `CacheStats`: managed logical bytes,
known historical native cache bytes, runtime mounted bytes, budget status and
separate origin-wide usage/quota estimates. `-1` denotes an unknown byte count,
never zero. Native statistics have `LEGACY_ONLY` status and no managed budget.
Unknown historical browser caches and IDBFS are not scanned.

`await packs.clear_cache()` returns `CacheClearResult` and only clears the new
game namespace through its captured incarnation/epoch. It does not remove saves,
legacy caches or mounted raw files. `UNKNOWN` means no confirmed terminal receipt;
the platform manager uses the returned original request ID for receipt recovery,
not an automatic new clear. Native automatic clear is explicitly `UNSUPPORTED`.
Callers need no custom JS, HTTP nodes, FS cleanup or cache error retry loops.

The stock engine/SDK/production manager integration runner is
`examples/godot/tests/assets/run_resource_pack_web_test.py`; pass `--godot`,
`--cli-source`, `--browser chrome|firefox` and `--report`. It exports the actual
scripts and tests runtime storage, cold/warm/clear, quota injection, old/mismatched
ABI, wrong game identity, cancellation, Node exit and concurrency. It does not
certify a standard host adapter, save-file guard, Safari or hosted storage partitions.
Its real Godot PCK v4 inputs pass through `gamewave web packs` into
`client/resource-packs/`. Cold requests must use that exact directory when the
base URL is omitted; explicit custom directories and client-root directories
remain covered separately. The companion CLI fixed-template runner exercises
the same producer layout with the exact `packs.configure(catalog)` call.

## Earlier controlled Native host

The resource-capable Player 2 uses the same catalog and `ensure(id)` calls as
Web. `configure(manifest)` needs no URL in this environment: the standard host
resolves catalog IDs below the trusted Native descriptor's sibling
`resource-packs/` directory. The game's initial PCK embeds the game-owned routing
catalog and a copy of its SDK catalog at `res://gamewave-resource-packs.json` for
host validation. Keep these catalogs identical. Pack bytes, imported remaps and
hashes can be shared when the export targets use compatible texture formats.

Only the host performs HTTP. Requests carry an ID and a fresh response identity;
they never carry a URL, bearer, headers or a filesystem destination. Separate
resource signals preserve the existing serial platform RPC. The host validates
compressed bytes before writing a bounded, launch-scoped inbox file. The SDK
reads and removes that file on a worker thread, verifies and decompresses the
pack into a private temporary file, then commits at most one prepared pack per
frame on the main thread. The same worker path serves native HTTP packs. A
later launch checks cached file lengths and rehashes them on a worker thread
before mounting. Saves and foreign game/account paths
do not become resource sources.

The controlled Android host may register a plugin named `GameWaveResourcePacks`.
SDK verification and late-inbox cleanup use local helper references, so that
plugin cannot shadow their script calls. Existing game calls and host protocol
remain unchanged; compressed and decoded SHA-256 checks are both required.

An SDK owner cancellation resolves its observers and fences late replies. An
already dispatched host GET may finish within its bounded deadline; its late
inbox is removed without mounting. Each loader tracks its own dispatched request
IDs and ignores other loaders' broadcast replies. Cancellation or timeout does
not discard cleanup ownership. When the loader leaves the scene tree, an SDK
cleanup node retains only its outstanding IDs until their terminal replies are
removed, then releases its signal connection and itself. Games do not need to
retain destroyed loaders or add cleanup callbacks. Launch revocation cancels host network work
immediately. A changed binding, missing host capability, wrong body or timeout
fails explicitly; controlled Native never falls back to direct `HTTPRequest`.
The older complete Native package and uncontrolled Native HTTP paths remain
available. No SDK call signature or Web cache behavior changes.

This requires a separately approved resource-capable Player and matching SDK
release. Existing published Player 2 runtime descriptors must retain their
original executable and contract bytes. Do not export a thin Native package
against the older runtime pin. Private asset bootstrap, direct CDN negotiation,
and a published release are not established by the local host fixture.

Run `examples/godot/tests/assets/run_resource_packs_native_host_test.py --godot
GODOT` for actual gzip/PCK/cache operations with a delayed typed-host fixture.
It covers cold/warm, cancellation/retry, corruption, timeout, replaced binding,
multiple listeners and late replies after loader destruction.
The ordinary HTTP/concurrency and exported Web fixtures remain compatibility
checks. The Desktop repository's opt-in actual Player fixture additionally runs
the companion SDK in the unchanged macOS sandbox across cold and warm launches.

## Optional download tuning

Existing two-argument calls keep 64 KiB reads and one request. A content-heavy
client can opt in without owning HTTP nodes or callback/cancellation state:

```gdscript
var error = packs.configure(catalog, base_url, {
    "download_chunk_size": 256 * 1024,
    "max_concurrent_downloads": 2,
})
# Issue independent ensure calls before awaiting all results to overlap downloads.
# Sequential `await packs.ensure(id)` calls remain sequential with any limit.
```

For example, this handler prefetches neighboring regions after startup:

```gdscript
func prepare_region(id: String) -> void:
    var result = await packs.ensure(id)
    if not result.ok:
        show_region_retry(id, result.code)
        return
    enqueue_region_scene(id) # The game still owns scene/collision readiness.

func prepare_neighbors() -> void:
    prepare_region("region_0_0")
    prepare_region("region_1_0")
```

Unknown options, non-integer values or out-of-range limits return
`ERR_INVALID_PARAMETER` without canceling an existing configuration. Completed
bodies and cache hits are verified and mounted one at a time, at most one per
frame. This bounds commits per frame, not the duration of an indivisible PCK
decode or mount. Split large content at build time to control that cost.
The upper bound is four compressed bodies of at most 8 MiB each plus one raw
decode of at most 32 MiB, excluding engine/cache overhead and mounted resources.
Godot's non-threaded HTTP polling remains in use, including Web builds.

Cancellation/reconfiguration retires all active requests, queued responses and
waiting callers. Failure of one download does not cancel unrelated packs. Each
pack still requires both hashes and lengths before the serialized commit.
Run `python3 examples/godot/tests/assets/run_resource_packs_parallel_test.py --godot GODOT`
for bounded overlap, cancellation, exit, reconfiguration and a native comparison.

## Prepare scenes after mounting

Mounting does not finish scene or collision preparation. Use
[cooperative loading and content readiness](startup.md) when several producers
need to share a frame budget and a first-playable gate.

### Native host metadata

Controlled native downloads keep the same account/game/release/client identity
through pending work and retries. Host language or diagnostic metadata changes
do not cancel a valid pack request. A required identity change still retires it;
a different host object cannot take over an existing loader's requests. Keep the
same `ensure()` and cancellation calls; no new game setting or lifecycle hook is
required. Web and Player 1 download paths keep their existing behavior.

## Standard Web host adapter

SDK 1.3 uses the data-only standard Web host port for context, cache tickets and
binary results. It neither obtains a browser object nor requires a custom engine
singleton. Each owner keeps at most 64 pending tickets; one process stage polls
only those tickets. Identity/generation/nonce/epoch validation and detached replies
remain required. Host retirement or pump teardown settles pending callers once
and rejects reentry. Native pack inbox ownership is unchanged.

## Failure telemetry

On the client, mark each pack that must mount before the first playable frame
with `var result := await packs.ensure("spawn", true)`. Use the same loader,
ID and flag on every retry. Check `result.ok` before enabling play. Offer
retry or exit if it fails. The default `ensure(id)` is appropriate for optional
prefetches. Concurrent callers share one download, including when a required
caller joins a prefetch. If the account changes during a download, the new
account must also request the pack with `true` to count it toward startup.
Joining as an optional caller never transfers the previous account's failure.

A final required download, verification or mount failure can supply the
[game-load outcome](../../docs/playtime.md) on exit. Retrying that pack clears
its previous reason. A successful fallback, cancellation, retired host or
optional prefetch cannot produce a new load failure. Keep using the normal
pack result for UI and recovery. No custom telemetry call is needed.

Non-cancelled pack failures (including `configure()` catalog or option
rejections before `ensure()`) emit a structured `WARN`-level
`gamewave.client_error` telemetry record (`origin: "sdk"`,
`error_type: "resource_pack"`, `component: "assets"`) over the existing
independent telemetry route, alongside the existing local
`GAMEWAVE_RESOURCE_PACK` stdout event. Normal active cancellations
(`PACK_CANCELLED`) are not reported as failures.

Each failure record carries low-cardinality, redacted fields without local paths
or credentials: `pack_id` (validated catalog ID, `"unknown_pack"` for
unregistered IDs, or empty for catalog-level configuration failures), `stage`
(`config`, `cache_read`, `download`, `verify_decode`, `cache_write`, `mount`,
`host`), `code`, `reason`, `timeout_kind`, `attempt`, `retry_count`,
`cache_source`, `elapsed_ms`, `network_ms`, `network_bytes`, optional
`http_status`, `play_session_id` (when a play session is active), and a compact
`message` summary visible in `gamewave games logs`. Launch `game_id` and
`release_id` are attached so Host proxies and the telemetry collector correlate
failures with `launch_id` and `app_context.play_attempt_id`. Delivery uses a
dedicated bounded diagnostic window (independent of `ERROR`-level error capture)
and the SDK's telemetry queue, work, allowlist and upload budgets so retry
storms cannot starve lifecycle, playtime or `ERROR` events, or trigger
rejections on older collectors.

## Show resumable download progress

On a client, connect once before calling `ensure()`. For a group of startup
packs, fill `sizes` from the selected rows of the configured manifest using
each row's `id` and `compressed_bytes`. Set the ProgressBar maximum to their sum.

```gdscript
var sizes: Dictionary[String, int] = {}
var received: Dictionary[String, int] = {}

func connect_progress(packs: GameWaveResourcePacks) -> void:
    packs.pack_progress.connect(_on_pack_progress)

func _on_pack_progress(id: String, downloaded_bytes: int, total_bytes: int) -> void:
    if sizes.get(id, -1) != total_bytes:
        return
    received[id] = downloaded_bytes
    var sum_bytes := 0
    for value: int in received.values():
        sum_bytes += value
    $ProgressBar.value = sum_bytes
```

Each sample replaces that pack's previous value. This includes any accepted
resume prefix. A discarded prefix can lower the value. Never add the prefix or
count a retry twice. Clear the map when changing catalogs. Queued packs have
no initial estimate. Reuse depends on the host cache and server response.
An older App may lack the optional progress method. The same fallback applies
when the App returns no usable samples. The SDK keeps the original host request,
timeout and verification path. It emits one final sample per successful pack,
including a cache hit. Once the host binding changes, the previous loader
stops reporting progress even for packs that remain mounted in the process.
A failed or cancelled request gets no synthetic completion.
With two packs of 3 and 7 MiB, finishing the smaller pack first moves the bar
from 0% to 30%, then to 100% once the other pack mounts. For a single pack,
show a waiting indicator until the first sample. Do not start a second download.
Games that also run with an older SDK can check `has_signal("pack_progress")`
before connecting and count each successfully mounted pack once.

A full byte count does not prove that a pack passed verification. Wait for every required
`ensure()` result to be successful before entering the scene. On failure use
the usual retry path. Reading progress requires no filesystem or HTTP access.
