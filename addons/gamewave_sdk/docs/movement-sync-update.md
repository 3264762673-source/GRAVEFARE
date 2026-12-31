# Update movement synchronization

Choose the migration by the integration your game currently uses. Updating the
SDK does not migrate game-owned scenes, scripts, controls or saved schemas.

## Games using the removed Character API

**Breaking migration:** the former GWCharacter, GWCharacterBody,
GWTypedCharacter and CharacterControls are removed, with no compatibility wrapper.
The 0.19.9 copy of this page incorrectly said that a GWCharacter subclass needed
no motor rewrite. Do not follow that advice or retain references to those scripts.

Follow [Migrate a legacy Character game](character.md#migrate-a-legacy-character-game)
for the authoritative migration checklist and the maintained runnable example.
Migrate the Player scene, model and controls together. Changing the movement mode
or renaming the base class alone does not migrate the game. Do not add legacy
`_move_*` callbacks to an EntitySync Player.

For a new or already composed Player, use [the Player guide](character.md) and
[First 3D game](first-3d-game.md). The current setup tool selects typed rollback;
it does not accept a `--mode` argument. Use the setup command from the guide shipped
with the installed SDK, not one copied from an older release.

## Independent legacy MoveSync integrations

A game-owned node that implements the legacy `_move_*` callbacks without
inheriting the removed Character classes is a different integration. The Character
removal does not by itself require that node to become a composed Player.

Use the [MoveSync reference](../move_sync/README.md) for its mode settings,
snapshot-prediction deprecation, state/input declarations and
[replay checks](../move_sync/README.md#replay-checks). Those checks inspect legacy
callbacks; passing them does not validate a composed Player's typed model or
repair missing Character scripts. Keep one movement owner for each entity.

In legacy rollback mode, the server keeps a Character's predicted movement
when another Player's late input rewinds a step the Character skips. A late
turn or release for the Character itself can still correct its trajectory.
No game callback changes are needed. Test both Players moving and reversing
under packet loss, then check the motion during recovery as well as the final
positions. Inputs that never reach the server can still cause corrections.

On clients with a native ENet link, legacy rollback groups acknowledgements
for successive full states of each Character. It can carry more recent inputs
in the same packet when authoritative updates fall behind or local sends
are throttled. During prolonged state lag the client spaces out larger
history packets to leave room for new input. It still sends the latest
input every tick and protects turns and releases after local throttling.
If packet loss follows congestion, the client prioritizes input changes
and can retry skipped history even after a newer server update arrives.
An input arriving after the server confirms a later state may be too late
to correct a position, even if the input still fits in the history.
Rebuild the client with the updated SDK and keep using the same callbacks. The SDK
can recover a turn or release only if a packet containing that input reaches
the server while the tick is still eligible for rollback. WebRTC and hosts
that hide the native ENet link keep the usual input history.

Native World UDP clients also use this repair after negotiation. If server
state stops advancing for eight input ticks, the client can request a fresh
state early and carry recent inputs on that reliable request. Repeated
copies of the same state cannot trigger another early request. The usual
request rate limit still applies. During route repair the client skips extended history. After
handoff, the first full state on the replacement link gets an immediate
acknowledgement. The client builds a fresh input window on that link.

## Update both endpoints

Keep the previous SDK lock and game revision together until the migration is
verified. Build client and server from the same updated project and SDK; mixing
synchronization schemas can fail with `SYNC_SCHEMA_MISMATCH`.

Review the project's copied `AGENTS.md` against the installed
`addons/gamewave_sdk/.templates/godot-session/AGENTS.md`. SDK updates do not
replace the game's copy. Apply relevant integration changes without overwriting
game-specific rules. Follow the migration checklist's import, movement and export
checks before publishing both endpoints together.
