# GameWave SDK

Connect a Godot game to GameWave with a client session, an authoritative server
and verified players. Add persistent data, rooms, chat and other capabilities
when your game needs them. New composed 3D Players use
[Typed simulation with rollback prediction](docs/simulation.md). The neutral 2D
World template retains its minimal MoveSync callbacks. The Typed API remains
experimental and requires explicit setup; SDK updates do not migrate existing
scenes. See [synchronization choices](docs/character.md#choose-synchronization).

**Start with [Connect your game to GameWave](docs/integration.md).** It covers
new projects, existing games, local verification and the requirements for a
hosted game. Humans and coding agents use the same public integration path.
Then use the [capability index](docs/README.md) for individual features.
For release packaging, follow [Client and server resources](docs/server-resources.md).

## The public entries

| Entry | Used by | Responsibility |
| --- | --- | --- |
| `GameSession` | Client | Join, wait for gameplay readiness, submit input and leave |
| `SessionServer` | Server | Start the authoritative runtime and expose game capabilities |
| `GamePlayer` | Server | Identify a verified player and access their data |

The GameServer class is named `SessionServer`; there is no second wrapper.
World is the continuous game model, not another required object. The SDK owns
platform authentication, connection setup and player admission. Games own their
rules, scenes, presentation and data schemas. Ordinary game code does not call
`Platform` or manage credentials and heartbeats.

## Synchronized objects

A **Player** is an account identity; its visible body is a **Character**.
NPCs, monsters and moving drops are **server entities**; use the
[server entity capability](docs/server-entities.md) for their lifecycle, snapshots
and map/AOI visibility. Doors and health are **world state**, hits are **events**, and
saved inventory is **player data**. "Actor" in existing APIs means a Character.
See the [movement vocabulary and API](move_sync/README.md#synchronized-objects)
when implementing your own synchronized body.

Consider [optional SDK widgets](docs/integration.md#optional-sdk-widgets) for
player settings, multiplayer chat and assigned-Match waiting UI, including custom clients.

## Installed version

This README and its guides ship with the code. `package.json` identifies the
package version; the project's `gamewave.lock.json` records installed packages.
Use matching client/server protocols and read the docs in your installed package.
[Version handling](docs/README.md#versions-and-ownership) explains updates and
older packages. Detailed session contracts remain in the [session reference](session/README.md).

## Distribution

One package, one version, one `addons/gamewave_sdk/` directory (Godot 4.7+).
Platform, assets and Netfox are internal modules. See [migration from separate
packages](docs/package-migration.md), [resource packs](assets/docs/resource-packs.md)
and [third-party provenance](third_party/README.md).
