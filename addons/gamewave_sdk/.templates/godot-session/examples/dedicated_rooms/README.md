# Dedicated rooms example

This explicitly selected scene reuses the rooms demo and enables
`RoomRules.Execution.DEDICATED`. The default scaffold and `examples/rooms` remain
local and gameplay-neutral / local-room demonstrations respectively.

Set `run/main_scene` to `res://examples/dedicated_rooms/Main.tscn` and set
`world.supports_transfer=true` in the game's release manifest. Use an MPS version
with the room-run API and enable its rollout gate after every MPS replica is
updated. Both lobby and child use the same release, player scene and `RoomGame`.

The game adds only the `execution` choice. SDK owns private allocation, atomic
roster reservation, all-player start, connection replacement and return. Buttons,
portal areas and chat continue to use the normal public Room interfaces. Each
child runs one game; a returned player forms a new lobby group.

A `--local-direct` server cannot allocate a managed shard. The existing
`tests/rooms_smoke.py` and `tests/rooms_browser_smoke.py` continue testing local
ENet/WebRTC behavior. Managed dedicated integration is exercised by MPS's
`TestRoomRunParallelGodotRuntimes` against this CLI-installed project:

```sh
# In the SDK checkout:
gamewave init --template godot-session --local "$PWD" /tmp/my-room-demo
# In the generated project:
bash tools/prepare_fonts.sh --locales en
godot --headless --editor --path . --import --quit
gamewave sdk check
# In the matching MPS checkout, with an isolated local PostgreSQL database:
ROOM_RUN_E2E_GODOT=/absolute/path/to/godot \
ROOM_RUN_E2E_GAME=/tmp/my-room-demo \
MULTIPLAYER_POSTGRES_TEST_DSN=postgres://user@127.0.0.1:5432/test \
go test ./internal/httpapi -run '^TestRoomRunParallelGodotRuntimes$' -count=1 -v
```

That fixture uses real SDK/HTTP/control WebSockets/ENet and PostgreSQL with
emulated Host allocation. It does not prove Fleet scheduling, deployed Runtime
Host, cross-Pod WebRTC, TURN, crash recovery or production capacity. The
`dedicated_room_driver.gd` identity injection is test infrastructure, not game
integration code.
