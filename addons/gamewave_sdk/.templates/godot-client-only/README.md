# Cloudline Courier

Carry a letter across an alpine viaduct to the ridge station. Take the gold
lower bridges for a steady route or jump up to the mint tailwind rails for
extra speed. Three signal lamps mark checkpoints. Falling returns the courier
to the last lamp while the clock keeps running.

| Action | Keyboard | Touch |
| --- | --- | --- |
| Start or run again | Enter | Start delivery / Run again |
| Move | Left / Right or A / D | ◀ / ▶ |
| Jump | Space, Up or Z | Jump |
| Dash in the air | Shift or X | Dash |

Hold jump for a higher arc and release early for a short hop. One dash is
available each time you leave the ground. The timer stops at the post station.
Finishing writes the signed-in player's best time to
`cloudline_personal_best_ms` and submits it to the shared
`cloudline_clear_time_ms` board. Times are positive integer milliseconds.
**Leaderboard** opens the shared ranking from the title screen.
**Next page** shows five more players. **Refresh** returns to the first page.

Create the game with Godot 4.7.2 and the GameWave CLI:

```bash
gamewave init --template godot-client-only /absolute/path/new-solo-game
cd /absolute/path/new-solo-game
gamewave sdk check
```

For SDK development, initialize with
`gamewave init --template godot-client-only --local /absolute/path/godot-sdk /absolute/path/new-solo-game`.
Import the project with Godot 4.7.2
(`godot --headless --path . --editor --import --quit`) and run the main scene
(`res://scenes/Main.tscn`). The route is also playable offline. Cloud
saves and the leaderboard require a signed-in GameWave launch of a published
release with `"runtime_kind": "client_only"` in its manifest.

`scenes/course.gd` contains the route, movement and foreground drawing.
`scenes/main.gd` handles controls, interface and cloud results. The project
includes a Web export preset. Request desktop builds with the same CLI target
options used by multiplayer projects. See the installed
[client API guide](addons/gamewave_sdk/docs/client-only.md).

Use `gamewave build local --targets web --out export/local` for a local Web
build with matching Godot Web templates, or select desktop targets through CLI
help. New projects do not need `gamewave_build` or a recipe. This client-only
template has no Server target. Publish source through the cloud workflow;
local artifacts do not authorize a release.

The root `manifest.json` declares `is_free: true` and `supports_party: false`
for this single-player game. Review both values before publishing; see the
[release declaration requirements](addons/gamewave_sdk/docs/integration.md#5-complete-the-hosted-connection).
