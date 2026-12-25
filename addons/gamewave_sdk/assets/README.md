# GameWave optional resource packs

Load distant game content when it is needed so the initial download can stay
small. This optional module downloads, verifies, caches and mounts independent
Godot resource packs. It is included in the unified GameWave SDK; using its loader is optional.

Start with [Download content on demand](docs/resource-packs.md): prepare the packs,
connect a loader and verify that the next area is ready before allowing travel.
Games that ship all content in one pack do not need this module.

The guide ships with the main SDK version in `../package.json` and the project lock.
Keep the manifest and downloadable files from the same release together.

Runtime Host capability builds use authorized cache leases and retain verified
mounted PCKs for the launch. See [Runtime Host capabilities](docs/resource-packs.md#runtime-host-capabilities)
for persistence results and cache limits. [Earlier managed Web adapters](docs/resource-packs.md#earlier-managed-web-adapters)
document the historical scoped-cache APIs. Explicit-directory calls retain their
existing behavior.

Optional [cooperative preparation and content readiness](docs/startup.md) share
a frame budget and expose game-declared readiness without changing admission.
For 3D scenes, optional [shader warmup and anti-409 entry coordination](docs/shader-warmup.md)
adapts to Vulkan/Metal and GLES3/WebGL2, caches versioned warmup plans and schedules
session startup safely alongside warmup.
