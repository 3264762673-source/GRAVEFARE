# Compose a game-owned Player and optional Character

For the complete runnable caller, start with [First 3D game](first-3d-game.md).
The game owns `Player.tscn` and `player_model.gd`. The SDK owns typed synchronization,
prediction, reconciliation/replay and display smoothing. Character is optional
appearance and animation; it neither owns a body nor advances movement.
`GamePlayer` remains a server-only verified identity/profile/storage handle.
It is not the game Player node and does not inherit a Character. See the shipped
[synchronized-object vocabulary](../move_sync/README.md#synchronized-objects).

## Choose synchronization

### Shared synchronization, game-specific players

There is no required SDK Player base class or universal Player state schema.
`EntitySync` binds game-owned models for 2D, 3D and custom state. The game chooses
its entity node, State, Controls and simulation rules. A 2D player can use
MotionState2D; a 3D player can use MotionState3D. Neither needs the avatar
components described below.

`PlayerMotion3D` is an optional 3D walking/jumping implementation.
Extend `Player3D` for a networked 3D player. Its `character_scene` is a
PackedScene resource; `character` is the current Character instance created from it.
The default body uses the SDK avatar and plays replicated actions. The player owns
entry, movement gates, death, and respawn. Game code decides when to respawn.
Each new life binds a fresh network generation. Use the current player returned by
the session when acting after a respawn.

In a GameSession, clients automatically show each visible Player3D's public roster
name above its character, including the local player. No game-side roster listener
is needed. Set `show_nameplate = false` on the player scene to hide it or supply
your own presentation. Adjust `nameplate_offset` on a custom Character scene
to place it above the head. An empty name leaves the label hidden. Standalone
Character previews and NPCs do not display player names.

To start with default movement, copy `res://addons/gamewave_sdk/player/default_player.tscn`
into the game's simulation source directory. Attach a script extending `Player3D` to its
root to add game rules. The scene already binds walking, jumping and collision. To add
predicted abilities, replace the binding's model with the game's extended Typed model.
Set the player's `character_scene` only when supplying a custom Character scene.

New 3D Player integrations use **Typed + rollback prediction**: one direct
`EntitySync` child binds the game model, and both builds select
`platform_sdk/move_sync/mode="rollback"`. The owner predicts immediately;
authoritative checkpoints restore State and replay retained intent. Other players
use interpolation. The SDK projects the detached displayed pose onto the Player
node; Character and camera consume that pose without another correction cache.

The former `GWCharacter`, `GWCharacterBody`, `GWTypedCharacter` inheritance scenes
and CharacterControls are removed. There is no compatibility wrapper. Existing
unrelated game-owned `_move_*` callers remain a separate MoveSync integration;
never add those callbacks to an EntitySync Player. This is a source-breaking
Character migration, so update the SDK, scene/model and both endpoint builds together.

## Migrate a legacy Character game

This is the authoritative migration path for games using the removed
GWCharacter, GWCharacterBody, GWTypedCharacter or CharacterControls, including
an older 0.18.2 game upgrading to 0.19.9. The 0.19.9 movement-update page's claim
that a GWCharacter subclass needs no motor rewrite is incorrect. The replacement
is a game-owned Player scene and typed model, not a rename of the old base class.
Use this guide and examples from the **installed SDK version**; do not copy a
newer package's scripts into an older SDK.

Before updating, commit or back up the game's scenes, scripts, settings, SDK lock
and saves together. SDK installation/integrity success does not mean an old game
can import against the new interfaces.

| Old integration | Replacement in the game |
| --- | --- |
| Scene/script inheriting a removed Character base | A game-owned Player scene with a Player3D root script, one EntitySync child, a typed model and serialized collision configuration |
| `_move_state()` / `_move_data()` on that old Character | Explicit fields on the model's State; do not copy dictionaries or assume an old save schema matches |
| `_move_input()` and `_move_tick()` on that old Character | Typed Controls and the model's `simulate(state, controls, step)`; use PlayerMotion3D for default walking/jumping, port custom rules explicitly |
| CharacterControls or a second movement/input loop | PlayerControls attached once on the client, or the game's input owner writing the model's Controls |
| Old Character visuals and action calls | The Player's optional Character presentation; keep sounds, UI and other one-shot effects outside replay |
| Server entities registered with `entity_scenes` and `spawn_entity`/`despawn_entity` | EntitySync scenes in the generated catalog, created with `SessionServer.spawn`/`despawn`; an EntitySync Player refuses to start with a non-empty `entity_scenes` |

1. **Copy a complete reference before adapting it.** In an existing initialized
   World project with this SDK installed, run from the project root:

   ```bash
   python3 addons/gamewave_sdk/tools/setup_first_3d.py --project . --copy-only
   ```

   This copies the maintained [First 3D example](first-3d-game.md) to
   `game/first_3d/` without changing startup or project settings. It refuses an
   existing destination. Inspect it or choose a fresh initialized project if that
   directory is already in use; do not overwrite existing game work.
2. **Migrate the scene and model together.** Adapt the linked
   [Player scene](examples/first_3d/Player.tscn),
   [Player script](examples/first_3d/player.gd) and
   [model](examples/first_3d/player_model.gd). Port game-specific movement, entry,
   death and respawn rules; do not retain the old motor alongside EntitySync.
   This is not an automatic conversion of arbitrary old Character subclasses.
3. **Reconnect startup and controls.** Pass the same Player scene to
   GameSession.start on the client and SessionServer.start on the server. Attach
   PlayerControls once on the client, as shown below and in the example's
   [entry script](examples/first_3d/main.gd). Keep one startup owner. Select
   `platform_sdk/move_sync/mode="rollback"` on both builds, enable
   `res://addons/gamewave_sdk/simulation/plugin.cfg`, and generate the catalog
   using the [example's import instructions](first-3d-game.md#run-the-example).
   The copy-only command does not perform these configuration changes.
4. **Remove obsolete references.** Search game scripts and scenes for the removed
   class names and their old script paths, including inherited scenes, preloads
   and control setup. Remove old `_move_*` callbacks from the migrated Player;
   unrelated game-owned legacy MoveSync nodes follow the
   [separate legacy path](movement-sync-update.md#independent-legacy-movesync-integrations).
   Migrate server entities in the same change. Typed `spawn` needs an EntitySync
   Player, and that Player rejects legacy `entity_scenes`, so neither kind can
   stay on the old registry. Give each NPC/drop scene an EntitySync binding
   ([bot recipe](simulation-recipes.md#a-bot-without-a-fake-player)), replace its
   `spawn_entity` calls with `SessionServer.spawn`, and remove `entity_scenes`
   from both startup options. See [server entities](server-entities.md).
5. **Validate before publishing.** Import the full project with no missing-script
   or parse errors, generate the catalog, then run one server and two clients.
   Verify both players move, jump, see each other, leave/rejoin, and exercise the
   game's death/respawn rules. If the game has server entities, verify that they
   spawn and that both clients see them. Review save capture/restore against
   canonical typed State; preserve or explicitly migrate the game's save schema.
   Export both endpoints with the template's build tools and check diagnostics.
   Publish them together only after those checks pass.

The original SDK archive and versioned documentation remain immutable. Corrections
to already published documentation belong in that version's errata; new SDK
packages carry this corrected guide.

## Replace the placeholder player

Use [the editable 3D setup](first-3d-game.md#create-an-editable-3d-starting-point),
or copy the maintained [Player scene](examples/first_3d/Player.tscn),
[game Player script](examples/first_3d/player.gd) and
[game model](examples/first_3d/player_model.gd) into your own game directory.
Enable the simulation editor plugin and import the complete project before export.
Keep the serialized collision transform in the Player scene so both endpoints import the same catalog.

```text
BattlePlayer extends Player3D
├── EntitySync → game model and collision shape
└── character → default humanoid or configured Character scene
```

The player binds profile and entry, stops motion on death, and coordinates entity replacement on respawn.
The character presents the current appearance and actions. The game chooses which action succeeds.
Use `player.character.play_action(action)` on the server after accepting an attack.
`game/player.gd`, on both endpoints:

```gdscript
extends Player3D

func _ready() -> void:
    definition = CharacterDefinition.new()
    if definition.use_fixed_appearance() != OK:
        push_error("Invalid appearance configuration")
        return
    super()
```

This snippet supplies appearance only; the Player scene still needs EntitySync,
a game model and collision configuration as in the linked runnable caller.
Pass the same Player scene to `GameSession.start()` and `SessionServer.start()`.
Keep one startup owner. If enabling saves, adapt the save schema to typed canonical
State; a rendered node position is not the authoritative persistence source.

## Default movement and animation tuning

The optional `PlayerMotion3D` helper supplies replayable equations. Game models own
its State: default walk/run speeds are 12/18 units/s, jump speed 15.1 units/s,
rising/falling gravity 64/100 units/s². Configure model defaults or server commands,
not CharacterDefinition or the user's profile. Use `step.delta`; never a renderer
delta, wall clock, Node transform or a second movement loop inside simulation.
All replay-relevant values belong to State. A game may replace these equations
entirely while keeping EntitySync and presentation.

For player-to-player contact, keep the desired collision masks enabled. Continuous
Typed callbacks query the same immutable projection, so `move_3d` conservatively
reserves half the available clearance to other moving Typed bodies. This avoids
both players consuming the same gap during opposing movement. Asymmetric movement,
late historical projection and native contact precision can still require separation.
`EntitySync.entity_recovery_distance` bounds this additional moving-entity recovery;
the default is 0.05 units. Battle World's 18-unit/s run speed at 30 Hz uses 1.25
units (two opposing 0.6-unit steps plus contact margin). Author this on both builds;
it is part of the generated catalog. Static map geometry keeps the 0.05 limit,
and an invalid or unresolved overlap still fails explicitly. This is a conservative
kinematic policy, not a rigid-body solver or proof of general crowd packing.

The helper stores floor contact, jump edge and movement permission. Its default
idle slope stop prevents the contact probe from turning into downhill movement.
Death queues Stop; respawn replaces the generation. A rejected entry command
fails with `PLAYER_ENTRY_COMMAND_REJECTED`; check that both builds register the
shared commands and extend PlayerMotion3D.State. Rewards, IO and one-shot visual
effects run outside replay. External moving physics bodies do not acquire historical
state automatically; use the [typed collision contract](simulation-collision.md).

CharacterDefinition contains appearance policy, assets, clips and presentation
settings only. Its `run_animation_threshold` selects walk/run animation without
changing simulation speed. Presentation settings do not change Player simulation,
root interpolation, collisions or local controls.

For optional gamepad/touch input, action bindings and FPS/shoulder presets, see
[Cross-platform Character controls](character-controls.md). Existing defaults remain unchanged.

## Attach default controls on the client

In `client/session_root.gd`, immediately after checking that
`GameSession.start()` returned a session, attach controls once:

```gdscript
var controls := PlayerControls.attach(session)
if controls == null:
    push_error("Character controls could not attach")
```

Controls wait for the local Character and readiness. Omit this call if your game
already owns input and camera; use `PlayerControlsConfig` when deliberately
customizing the defaults. Keep only one input/camera owner. The default third-person camera uses a
sphere-swept SpringArm3D to retract before
obstacles on physics layer 1, excluding its current Character collider. It restores
the requested zoom distance after the path clears. First-person view does not use
the arm. Configure `camera_collision_mask` for your environment layers,
`camera_collision_radius` (default 0.2) and `camera_collision_margin` (default 0.05);
set `avoid_obstacles = false` to retain unobstructed orbit behavior. The radius
protects a small camera volume, not every possible near-plane/FOV configuration.
Authored maps must keep the camera target outside solid geometry.

The defaults are camera-relative WASD/arrows, Shift run, Space jump, right-drag
orbit and wheel/trackpad zoom. Set `allow_first_person = true` before attaching
to let V switch between first and third person. Explicit ORBIT/ZOOM modes support two-axis pan look and continuous wheel
magnitude with standard Godot events. EVENTS retains the selected input profile;
SDK updates preserve the legacy defaults. See the
[controls guide](character-controls.md#trackpad-pan-and-pinch) for the explicit
Web/embedded Native scroll mode. For a cross-platform game with A/D turning,
use the [keyboard turning example](character-controls.md#turn-with-ad-and-walk-with-ws).

W/S then move along the camera's forward/backward direction. The standard motor
turns the body toward its movement direction, including when moving backward.
This is not a backpedal animation mode. Options are copied on attach; repeated
attach returns the existing controller. Detach before replacing its configuration.

For a game-owned menu, keep `controls` as a field in the client entry script and
connect both menu transitions:

```gdscript
func on_menu_opened() -> void:
    if is_instance_valid(controls):
        controls.set_suspended(true)

func on_menu_closed() -> void:
    if is_instance_valid(controls):
        controls.set_suspended(false)
```

Window or application focus loss and text input already stop movement. On Web,
losing focus on the game canvas clears held keys and camera dragging immediately;
returning requires a fresh press and never resumes the previous held movement.
Games do not need their own focus callback. Suspension keeps networking
running and clears held keys; closing a menu does not replay an old jump.

### Use the game's rebindable keyboard actions

Register actions in `project.godot` before attaching controls. For example,
`move_forward` can contain one physical W key and a logical Up-arrow secondary
key. Then replace the default attach call with:

```gdscript
var options := PlayerControlsConfig.new()
options.forward_action = &"move_forward"
options.backward_action = &"move_back"
options.left_action = &"move_left"
options.right_action = &"move_right"
options.jump_action = &"jump"
options.run_action = &"run"
var controls := PlayerControls.attach(session, options)
if controls == null:
    push_error("Check the registered action names and control options")
```

The optional `view_action` replaces the V view-toggle key. A nonempty action name
replaces that control's `*_keys` array; empty names retain existing defaults.
Unknown names reject attachment. Removing an action later disables that control
without silently restoring a hard-coded key. Only keyboard bindings are consumed;
this option does not add gamepad sticks or touch controls.

Use the existing [PlayerPreferences and SettingsPanel](../preferences/README.md)
to edit these same actions. Controls read their current bindings, so games need
no preferences-change subscription, per-frame key translation or controller
reattachment. Rebinding a held key retires its old intent on the next sample.
Other held secondary bindings continue to work. Presses consumed by UI do not
enter gameplay; releases still clear intent. Required modifiers are honored,
and releasing one requires a fresh action press. Continue suspending controls
while `SettingsPanel.blocks_gameplay_input` or a game-owned menu blocks input.
Games retain ownership of InputMap, action labels and optional settings UI.

Expected result: after readiness, the local player can move on your floor, the
camera follows it, and the second client sees synchronized movement. Check
jumping, leaving and rejoining before adding appearance downloads or combat.

Snapshot automatically realigns its simulation clock and tick schedule after
large time corrections or detected stalls. Accepted current-map snapshots also
prevent the local clock from remaining behind server state already received.
This applies with and without owner prediction; games need no clock wiring.

When a paused or stalled client falls more than 500 ms behind the normal buffered
server target (latest accepted snapshot minus interpolation delay), the SDK advances interpolated movement and Character state to the same
buffered server time. Obsolete action intervals may be skipped so landing and
current actions catch up together. Ordinary jitter still uses smooth rate
correction. Games need no focus callback or separate animation clock; recovery
requires fresh server state and cannot restore a disconnected session. With the
deprecated Snapshot owner prediction enabled, your own Character retains its predicted
movement.

## Configure a wider camera

In the existing client entry script, retain `controls: PlayerControls` as a field.
Replace its existing default attach call with `configure_camera(session)` after a successful
GameSession.start(). Add the function below; do not create a second session or
another camera owner. The values give a wider starting view for large encounters.
Run them with the
[equipment demo](character-equipment.md#run-the-sword-example); its
[wide_camera.gd](examples/first_3d/wide_camera.gd) supplies this same preset.

```gdscript
# Call from the existing client entry after GameSession.start() succeeds.
func configure_camera(session: GameSession) -> void:
    var options := PlayerControlsConfig.new()
    options.distance = 16.0
    options.min_distance = 6.0
    options.max_distance = 28.0
    options.target_height = 3.5
    options.pitch_degrees = 25.0
    options.min_pitch_degrees = -15.0
    options.max_pitch_degrees = 70.0
    options.allow_first_person = false
    if not options.is_valid():
        push_error("Invalid camera configuration")
        return
    if is_instance_valid(controls):
        controls.detach()
    controls = PlayerControls.attach(session, options)
    if controls == null:
        push_error("Character controls could not attach")
```

| Field | Default | Meaning and units |
| --- | --- | --- |
| distance | 8.5 | Third-person straight-line distance from the follow target, in scene units; not horizontal distance. |
| min_distance / max_distance | 2.0 / 18.0 | Wheel/pinch zoom bounds in scene units. Raise max_distance when using a larger initial distance. |
| target_height | 2.6 | World +Y offset from the local Character's origin to the third-person follow target, in scene units; not an absolute altitude or model-height multiplier. |
| pitch_degrees | 16.0 | Initial angle in degrees: positive places the third-person camera above the target looking down, zero is level, negative looks up. |
| min_pitch_degrees / max_pitch_degrees | -35 / 75 | Bounds for interactive orbit pitch, in degrees. |
| initial_yaw_degrees | 0 | At zero yaw the camera is on the target's +Z side; positive yaw moves it toward +X. This is a world heading, not a body-relative offset. |
| eye_height | 3.0 | First-person world +Y offset from the Character origin; target_height and distance do not position the first-person camera. |
| third_person_fov | 70 | Camera3D field of view in degrees; wider values include more of the scene. |

In third person, the desired target is `character.global_position +
Vector3.UP * target_height`. Vertical following is smoothed by default. The
camera's vertical offset from that target is `sin(pitch) * distance`; its
horizontal radius is `cos(pitch) * distance`. The runtime `controls.pitch` and
`controls.yaw` values use radians, unlike the configuration fields ending in
`_degrees`. The camera continues to follow the local Character; this is not a
Boss target-lock or automatic framing feature. It has no obstacle avoidance.

All numeric settings must be finite. The runtime validator requires:

- `0 < min_distance <= distance <= max_distance`.
- `-90 < min_pitch_degrees <= pitch_degrees <= max_pitch_degrees < 90`.
- Nonnegative target_height and eye_height, and `0 < third_person_fov < 180`.

Other configuration fields also have constraints; use `options.is_valid()` and
check attach's result. Inspector export ranges are not the complete runtime
validation contract. Invalid initial settings are rejected, not silently clamped.
Interactive zoom/orbit is clamped to the configured limits.

Options are copied on attach. Mutating the original Resource has no effect;
repeated attach returns the existing controller. To apply another complete preset,
validate it, detach the old controller and attach with the new options as above.
This resets the controller's orbit/zoom and input state. On leave/rejoin, call the
setup for the new GameSession using the entry script's normal lifecycle.

## Select the appearance source

| Source | Use when |
| --- | --- |
| `FIXED` | The game selects the model with `use_fixed_appearance()` or a valid explicit `appearance_override` |
| `USER_PROFILE` | The SDK displays the verified player's selected account appearance. This is the default. |
| `GAME` | Authoritative game code supplies appearance through `set_appearance` |

`FIXED` describes the appearance source, not camera behavior or movement. The
selected model appears after the server baseline and asset load, without an
initial default avatar; see [Loading and scene changes](#loading-and-scene-changes).

Ship the same CharacterDefinition on both endpoints. Movement speeds, collision
and jump permission come from game rules, never from the user's profile. Register
your providers, scenes or GLBs on that definition before calling the base player’s `_ready()`.
Scripts/scenes must already ship with the game; appearance descriptions cannot
introduce downloaded executable code.

New integrations should use `register_scene`, `register_provider` or
`register_glb`, then select the registered ID. For example, replace the body of
the Player's `_ready()` above with:

```gdscript
definition = CharacterDefinition.new()
var error := definition.register_scene(
    "mygame.robot", preload("res://models/Robot.tscn"),
    {"gw:idle": "Idle", "gw:wave_forward": "Wave"})
if error == OK:
    error = definition.use_fixed_appearance("mygame.robot")
if error != OK:
    push_error("Robot setup failed: " + error_string(error))
    return
super()
```

Supply your own `models/Robot.tscn`: its root must be Node3D, with an
AnimationPlayer containing the named clips. Omit mappings for motions it does
not have. A custom scene keeps its authored scale/orientation; fit it to the
Character's collider and camera. Registered GLBs retain the loader's normalization,
trusted-host and integrity checks. A code-built model extends CharacterProvider
and registers through `register_provider`. Model-specific parameter validation
and asset loading can still fail when the visual is constructed; observe the
appearance failure signal.

The legacy `providers` dictionary and raw `appearance_override` remain
compatible. Do not register the same ID in both registries. Setting an override
alone while leaving `USER_PROFILE` shows the override but still reads Profile;
choose FIXED explicitly. For per-player looks such as team colours, keep the source
GAME and call `set_appearance` on the server when your game has selected a valid
CharacterDescription (on a client it returns `ERR_INVALID_PARAMETER`). The fixed-selection helper is
for configuring a definition before spawn, not changing a live actor.

### Use the player account appearance

Use the standard Player scene, or extend `Player3D` and keep
`CharacterDefinition.appearance_source` at `USER_PROFILE`. This path requires
no asset registration or lookup code in the game.

The server SDK selects the appearance source using the verified game player ID.
For accounts with opaque IDs, including temporary test accounts, it reads the
saved Character from the multiplayer profile service. New accounts and accounts with a saved block avatar use the
bundled default Character. Reading the profile leaves the stored record intact. Refreshing the profile reads that source again.

For canonical positive integer account IDs, the server SDK reads the selected official appearance
from MPS using its runtime assignment. MPS checks the player belongs to this session before and after reading Heimdall. Local signed-in reads are scoped to the current account; local fixture profiles stay offline. The SDK resolves material IDs against an in-memory index of the matching catalog. Concurrent requests share
a refresh. The server gives each selection or catalog request six seconds. A temporary
connection failure (including at request startup) or transient HTTP response
gets one more attempt with an eight-second timeout. Games do not need a retry timer for this read. The index is refreshed after five minutes, on a catalog version
change, or if a required entry is missing. The SDK can use its local entry
placeholder when a catalog version cannot be resolved. On reconnect, the server reads the account
selection again. The SDK never sends account credentials to observing clients.

The reliable Character channel publishes a `glb` description for a complete
outfit and a `parts` description for separate wardrobe pieces. Clients download
the verified assets directly. For official Heimdall files the catalog may
provide an optional `s3_url` on the original and the Brotli transport. The SDK
prefers the verified S3 addresses when the complete file pair uses that origin.
If either address of a compressed pair is unavailable or invalid in the
catalog, the SDK uses the original addresses. A file without a Brotli transport
may use an S3 address independently. The verified account selection authorizes its exact HTTPS assets, including alternate CDN hosts. Hosted Web games still require platform network-policy grants.
During native gameplay, a desktop host exposing `get_avatar_asset` downloads official avatar references and returns a temporary file scoped to the launch. The SDK verifies and caches its contents through the same loader used by Web. This capability is shared by macOS and Windows. The Web client uses the browser HTTP transport. Older hosts continue using their existing transport and can report a download failure when direct network access is restricted.

A model with a Brotli reference always uses that compressed file. The loader
verifies both the compressed and decoded digests. Each attempt has a 60-second
limit. On Web, a browser connection error without an HTTP status triggers one
conditional GET to the same asset URL within the remaining attempt time.
Any later scheduled retries for that asset load also use conditional GETs.
Cross-origin asset servers must allow the game origin and the `If-None-Match`
request header on the GET preflight for this recovery to work. Native
downloads also stop after 45 seconds without progress. A reference
without a compressed version uses its original representation with a 45-second limit and the same Web conditional retry.
Version 3 adds wardrobe parts to the Character
protocol; update the client and server together when moving from version 2.
Separate wardrobe pieces use a single skeleton. Color and expression values affect only the visual.
The client shares verified asset preparation across Characters. It prepares
official model data and fitted motions in the background when threads are
available, and schedules GPU uploads, scene generation and packing across
main-thread frames. Each Character has its own skeleton pose and animation
playback. For managed account appearances, the body and selected top and bottom
form the base model. The first time a client shows a player's selected appearance,
it waits up to 15 seconds after assembling the base for the selected hair and
its color. This applies independently to your own character and each player
you see. A character with no selected hair skips this wait. If hair is still
pending at the deadline, the base can appear and the hair attaches when ready.
Footwear and accessories also attach as they become ready. Each missing asset gets up to seven retries after
the initial attempt for a network interruption, an HTTP content-encoding decode
failure, or HTTP 408, 429, 500, 502, 503 or 504. Each retry waits 5, 10, 20,
40, 80, 160 or 300 seconds of real time, with up to 15% jitter below each
value. These timers run during slow motion and paused gameplay. Redirects, oversized bodies
and invalid asset data end the request immediately. After a permanent failure or
the eighth failed attempt, the current appearance stays in place until a new
appearance request. A new selection or departure cancels obsolete work.
Standalone previews report errors to their caller. A download that fails to start
reports `ASSET_REQUEST_FAILED`. A rejected HTTP response or failed transfer
reports `ASSET_DOWNLOAD_FAILED`.

A profile without a saved avatar uses the bundled rigged default as its final appearance. During Web session
startup with a Player3D scene, the SDK can draw this shared avatar and
representative wardrobe materials once in an offscreen viewport. Small samples also warm the
skinning and blend-shape variants. When available, the warmup uses the current
viewport environment and a nearby directional light's shadow configuration.
This runs during the existing entry flow using local resources. Entry proceeds even when the renderer cannot prewarm. After the appearance
deadline, an active profile player can use the bundled model while loading continues. The stock rigged default includes its motions and renders locally. Downloaded humanoids can use the shared SDK action set.
Models with a different rig can use their embedded animations. A stale network response cannot replace
the appearance of a different player or connection. A usable static GLB moves
with its Character and supports no skeleton-dependent actions.

Use `definition.use_fixed_appearance()` before spawn to select the bundled
rigged appearance for every Character using that definition. Use
`register_scene`, `register_glb` or `register_provider` for a different fixed
model. The installed tank `gw.tank.v1` accepts an optional six-digit
`body_color`.

### Light the default avatar in a 3D game

Start with a soft, near-white light from the camera side. The bundled white
outfit makes a useful reference: the face should have a visible nose and cheek
shadow, and the white sleeves should retain their folds. Also check a dark
outfit and a light-colored or silver outfit at normal gameplay distance.

Set up lighting in the **client's 3D scene**. The game owns the environment.
For a fixed camera looking toward -Z, this indoor setup is a starting point
tested with the Compatibility renderer:

| Scene light | Rotation in degrees (X, Y, Z) | Color (sRGB) | Energy | Specular |
| --- | --- | --- | ---: | ---: |
| Directional key, above and to one side | (-26, -32, 0) | #FFF6F0 | 0.85 | 0.29 |
| Directional fill, from the opposite side | (-12, 54, 0) | #DEE8FA | 0.20 | 0.05 |

Start with **Color** ambient light around #E8E3E0 at energy 0.44 and linear
tonemapping. Tune in the actual renderer and exposure. In a lantern-lit room,
keep the amber lights on the furnishings. To isolate the two portrait lights,
reserve a free 3D render layer for avatar meshes (for example, move them from layer 1 to layer 2).
Set the portrait lights' cull masks to that layer and exclude it from the room
lights. Keep it visible in each gameplay camera. Assign newly attached outfit
meshes to the layer as they enter the client scene, including late wardrobe
parts or replacements. Leave handheld props on the scenery layer if they should
receive room lighting. One pair of unshadowed portrait lights can serve the
whole room; the main room light can provide contact shadows.

Compare the same pose from both the standing and seated cameras before and
after changing the light. If the room looks gloomy once the face is readable,
try a brighter, low-saturation floor or wall and compare again with the
portrait lights held constant. Choose background colors to suit the game.

### Add optional animation libraries

The SDK fits the same idle, walk, run, jump, fall and land motions to the
compatible humanoid skeleton on the client when the visual loads. It reads
limb lengths and samples the shoe soles from the installed or downloaded
model. SDK-generated gaits set ankle spacing from the hips and turn the toes
slightly outward. Shorter legs take shorter, more frequent steps at the same
travel speed. During a walk both feet briefly support the body as weight
passes to the front foot. During a run the body passes through a flight phase
between contacts. Knee recovery, heel roll and opposite arm swing follow the
same gait phases across models. The SDK includes the shared walk and run cycles. Games can use them
without providing animation files. The default avatar ships with the fitted
cycles, and compatible downloaded characters fit the same cycles to their own
bones. During each stride the clavicles follow the turning chest with a small
amount of independent swing. The arms retain clearance beside the torso. Full-body SDK gestures begin at the fitted standing pose and
preserve the authored movement. The same motions work for the default outfit, full official outfits
and assembled wardrobe parts. Movement and jump height come from the Player
simulation. Clients can check `available_actions()` and `appearance_socket()`
after the visual loads.

A registered or downloaded humanoid with the platform Mixamo skeleton can also use the shared punch, forward wave,
dance and death clips. The SDK maps the hip, neck and limb chains by
their platform names (for example, glTF `mixamorig:RightHand` imports as
`mixamorig_RightHand` in Godot) and checks their parent joints. The fitted standing pose levels the neck from the front and uses weighted
lower-leg and shoe vertices to leave room between the feet. It converts the
reference rotations into the model’s rest pose and preserves its limb lengths.
Register the GLB as usual. No outfit ID mapping or character-specific motion file
is needed. The GLB needs a single compatible skeleton. An incompatible rig keeps
its embedded clips, and a static model remains usable. Explicit clip bindings
continue to select the named embedded action.

### Full-body clip names for avatar exports

Use short lowercase names for animation clips in a GLB. Game code uses the
public action ID. Export the clips the model actually contains. Omit a missing
action so it can be identified as missing.

| Game action ID | Recommended GLB clip name |
| --- | --- |
| `gw:idle` | `idle` |
| `gw:walk` | `walk` |
| `gw:run` | `run` |
| `gw:jump` | `jump` |
| `gw:fall` | `fall` |
| `gw:land` | `land` |
| `gw:wave_forward` | `wave_forward` |
| `gw:dance` | `dance` |
| `gw:punch` | `punch` for the SDK punch |
| `gw:death` | `death` |

The game action suffix matches the full-body clip name. A GLB containing both
`wave` and `wave_forward` uses `wave_forward` for the standard greeting.
Explicit game bindings take priority, followed by the model's own clip and
then the SDK motion for a compatible skeleton. For example,
`definition.motion_bindings["gw:wave_forward"] = "Salute"` selects the authored
`Salute` clip. For a new game action use a game-owned ID such as
`mygame:celebrate`. When upgrading an existing game, replace `gw:wave` with
`gw:wave_forward` and `gw:attack` with `gw:punch` in calls and bindings.

### Add a custom full-body action

Place any additional bone tracks in a game-owned Godot AnimationLibrary.
Set `definition.motion_library` and add the action ID and duration before
calling the base Player's `_ready()` on both endpoints. Use
`definition.motion_bindings` to map the game action to the animation clip.

```gdscript
extends Player3D

func _ready() -> void:
    definition = CharacterDefinition.new()
    definition.motion_library = preload("res://game/character_actions.res")
    definition.motion_bindings["mygame:celebrate"] = "celebrate"
    definition.action_durations["mygame:celebrate"] = 1.4
    super._ready()
```

The server calls `play_action("mygame:celebrate")` after checking game rules.
A clip targeting missing bones is skipped. Imported scenes can also supply their
own animation mappings through `register_scene`. Import original files directly.

## Use a remote GLB

Game-provided remote model downloads require `allowed_asset_hosts` on the **actual player's
CharacterDefinition**. The platform avatar CDN is allowed by default. Add the exact trusted hosts
from your environment's asset catalog; do not automatically trust any host found
in a profile. For example, the current test catalog uses:

```gdscript
definition.allowed_asset_hosts.append_array(PackedStringArray([
    "skyagent-artifacts-test.tiangong.cn",
    "skyagent-artifacts-test.skywork.ai",
]))
```

These test hosts are not a universal production list. Entries are host names
(with a port if used), without scheme, path or wildcards. Use direct HTTPS URLs;
redirects are disabled. Web downloads also need CDN CORS permission. Models must
be self-contained GLBs without external resources.

Observe `appearance_loaded`, `appearance_failed(code)` and `profile_unavailable`
on the Character. `ASSET_HOST_REJECTED` means the actual definition does not allow
the host. If the host is allowed, check network/CORS and the asset's validity.
An editor/profile preview working does not configure your game's allowlist.
A failed replacement keeps the previous appearance. Only a successfully loaded
selected model emits `appearance_loaded`.

For download failures, `ASSET_INVALID` indicates a digest, size or file-format
failure, `ASSET_CACHE_UNAVAILABLE` indicates a cache write failure, and
`ASSET_IMPORT_FAILED` indicates a Godot import failure.
`PARTS_LOAD_FAILED` indicates that at least one part or its rig could not be
loaded. Server-side `APPEARANCE_LOOKUP_FAILED`,
`APPEARANCE_CATALOG_VERSION_UNAVAILABLE` and `APPEARANCE_MATERIAL_UNAVAILABLE`
report an unreadable selection, unknown catalog version or missing material.
`APPEARANCE_UNSUPPORTED` identifies a selection the SDK cannot render.
`APPEARANCE_ACCOUNT_INVALID` and `APPEARANCE_BUSY` cover an invalid account and a saturated resolver. Each failure keeps the local default or previous visual.

## Attach weapons and other equipment

Follow [Character equipment](character-equipment.md) for a runnable right-hand
sword, factory ownership, socket names and model mappings. CharacterEquipment
rebuilds equipment on successful appearance changes; games do not need to retain
old sockets or write a second reattachment handler.

## Add custom motions and emotes

Use the default human appearance for standard movement and action clips. To add a
game-specific action such as mining, import the corresponding animation with
the model, map its name with `register_scene` or `glb_bindings`, and set
`definition.action_durations["mygame:dig"]` on both client and server before
spawn. The duration must be greater than zero and at most 30 seconds.

After checking game rules, the server calls `play_action("mygame:dig")`.
Health, hit timing, action cooldowns and equipment still come from game rules.
The appearance supplies the pose. Use the same public equipment sockets for
both the default model and any installed outfits.

## Show only actions supported by the model

On the **client**, use `character.available_actions()` and
`appearance_actions_changed(actions)` for model-dependent UI. They describe the
current visual, not what the server permits. Query once when attaching UI,
then listen for changes; the visual may have finished loading before you connect.
An empty result means no visual yet (or server-side code with no renderer).

```gdscript
# In your client UI script; bind whenever the current actor changes.
var observed_character: Player3D
@export var wave_button: Button

func observe_character(character: Player3D) -> void:
    if is_instance_valid(observed_character):
        observed_character.appearance_actions_changed.disconnect(_show_actions)
    observed_character = character
    if is_instance_valid(character):
        character.appearance_actions_changed.connect(_show_actions)
        _show_actions(character.available_actions())
    else:
        _show_actions(PackedStringArray())

func _show_actions(actions: PackedStringArray) -> void:
    wave_button.disabled = not ("gw:wave_forward" in actions)
```

Pass null when the old actor departs; reacquire after respawn/transfer. For the
local player, `(MoveSync.mine() as Player3D)` returns the current actor; do not
keep a retired body. A failed replacement that retains the old visual retains
its capabilities. An unsupported factory configuration may fall back to the local placeholder;
the action list then describes that fallback, while `appearance_failed` still
reports the requested model's failure. Do not use a nonempty list as proof that
the requested appearance loaded.

`action_unsupported(action)` reports a requested motion absent from the visual.
`play_action()` returning OK means the **server** accepted the action, not that
every imported model has its clip. `CharacterDefinition.supports()` describes
configured action IDs, not model capabilities. For a custom action, register both
its motion and its authoritative duration; a duration alone creates no animation.
Never use client visual support as permission to deal damage or grant rewards.

## Add game actions safely

In a server action handler, resolve the actual sender with
`server.player_for_peer(...)`, then obtain `(server.character(player) as Player3D)` and validate
your game rules before calling `play_action`, `die` or `respawn(position)`.
The Character may be absent during transfer. Re-resolve it after respawn or travel;
do not retain an old body as the player's permanent identity.

For remote appearances, verify an uncached approved model in the actual game,
wait for `appearance_loaded`, and inspect it visually on each supported platform.
Verify cached and uncached downloads separately, and verify the bundled default offline.

## Loading and scene changes

Players using the optional lifecycle wait for entry by default (`Player3D.wait_for_entry = true`).
During entry the server freezes Character movement and disables its collision;
PlayerControls sends neutral input. The owning client keeps the model hidden
while entry is pending. The selected visual is
revealed after the server confirms entry; downloading a model does not by itself
permit combat.

Games **must** use `character.is_gameplay_ready()` in enemy targeting, every damage
path, pickups/triggers and round participation rules. The SDK cannot infer custom
health or enemy AI. Pending players are waiting, not dead: an all-loading roster
must not cause an all-players-dead defeat. Online population remains distinct from
the number of active fighters. Existing games that use only `dead`/health checks
must add this eligibility guard when upgrading.

### Timeouts, fallback and failure

The authoritative server starts a bounded entry attempt for each current Character
incarnation. Configure identical Player3D values before calling the base player’s `_ready()`:

| Option | Default | Meaning |
| --- | --- | --- |
| `wait_for_entry` | `true` | SDK coordinates the owning client's visual/content readiness with server activation |
| `appearance_timeout_seconds` | `40.0` | Server elapsed time before a missing appearance can stop gating entry |
| `entry_timeout_seconds` | `60.0` | Maximum server wait for complete entry, including scene readiness and fallback |
| `entry_requires_scene_ready` | `false` | Set true when game content/controls need an explicit local completion step |

The appearance timeout is bounded to 0.1..120 seconds; the entry timeout is bounded
to at least one second longer and at most 180 seconds. Non-finite values use the
defaults. The appearance deadline includes Profile resolution and model loading,
not just the HTTP download. Early Profile or asset failures are reported
immediately. The owning client still waits for the appearance deadline.

At the appearance timeout, entry can proceed once required scene content and
server confirmation are ready. An active account Character waiting for its first
usable appearance displays the bundled default. The first failed base download also
prepares this default immediately; an already active Character can display it
while the missing resource retries in the background. A later selected model replaces
that view. The placeholder plays stock motions and has no equipment sockets.
`CharacterEquipment` rebuilds on fallback and selected-appearance completion.

When the server accepts a background notification, it pauses the complete entry
timer for that Player even when Delivery is disabled. Returning to the game
continues the remaining time. Each Character counts only its own loading period.
The appearance fallback and the 20-minute inactivity timer keep running.
A silent connection or a client without background reporting gets the normal
entry deadline. Games need no extra calls or timer changes.

If complete entry never becomes ready, the server removes that Player with
`CHARACTER_ENTRY_TIMEOUT`. The normal session failure/disconnect handling applies.
Do not turn this into a hidden reconnect loop. An expired entry never activates
an invisible combatant. Retry uses a fresh session/Character incarnation.

### Content readiness and the smallest caller

For ordinary synchronously built maps with SDK PlayerControls, no extra client
call is needed. The SDK waits for session readiness and the selected appearance
(or timeout fallback), reports readiness for the owning Character and activates
once its authoritative motion permission commits. It does not change
`GameSession.on_ready` into an asset-loading signal.

For a game with a separate map/scene loading step, set the following in its Player
script **on both client and server**, before calling the base player’s `_ready()`:

```gdscript
# game/player.gd, inside the existing _ready() after creating definition:
entry_requires_scene_ready = true
```

After the current destination's collision/content and controls are usable, call
this in the **client entry script**, for the current local body:

```gdscript
var character := (MoveSync.mine() as Player3D)
if character != null and session.is_ready():
    character.set_entry_scene_ready()
```

Call it after your actual scene completion, not simply after a timer. It is
idempotent and applies only to this local Character incarnation; after transfer
or respawn finish the new destination's preparation before calling again. A cached
model may load synchronously, so connect appearance signals before calling the base player’s `_ready()`
if observing them. Do not send custom readiness RPCs or select an account/peer:
the SDK binds its report to the current owner, generation, map and view.

On the **server**, use the same eligibility check in targeting and damage. For
example, in the game node that already holds its SessionServer:

```gdscript
func can_participate(player: GamePlayer) -> bool:
    var character := (server.character(player) as Player3D)
    return character != null and character.is_gameplay_ready() and not character.dead
```

Apply your own health/team/range rules as well. A check when selecting an enemy
is not enough: recheck before applying delayed melee, projectile and area damage.
Keep pending players out of both active and defeated counts until entry completes.
`entry_state_changed(phase)` observes the replicated phase; use
`is_gameplay_ready()` for permission. Presentation visibility is never authority.

### Appearance readiness and gameplay entry

| Milestone | What it establishes |
| --- | --- |
| `GameSession.on_ready` / `session.is_ready()` | Session readiness, not completion of Character assets or game-specific content |
| Server Character `profile_status == "ready"` | The appearance description was resolved; clients may still be loading assets |
| Client `appearance_loaded` | The selected visual and sockets are usable on that client; not server combat permission |
| Client `appearance_fallback` | The deadline allows entry with a missing appearance |
| `character.is_gameplay_ready()` | Server entry activation; custom combat must also enforce health and game rules |

Only the joining Player's own readiness gates its entry. A slow remote observer
may still be loading that Player's visual; its download does not pause the room or
hold other Players out of gameplay. A client report is not a grant: the server
checks the current owner and Character incarnation, the selected description or
fallback deadline, and the committed motion transition. Stale and duplicate reports
cannot activate a replacement or extend the deadline. Clients cannot prove GPU
readiness to the server; the timeout bounds waiting even if a client never reports.

Mid-game appearance changes keep the existing visual until replacement is usable.
They do not restart entry, reset health or grant renewed protection. A real
Character replacement (including transfer/respawn) creates a fresh attempt. The
same ready body is retained after late selected-appearance success over fallback.

`wait_for_entry = false` opts out of SDK gameplay gating for a game that already
owns an equivalent authoritative policy. This also opts out of its entry deadline
and timeout fallback coordination; it is not a way to obtain a fallback sooner.
Never use visibility alone to implement that policy.

### Reusing a confirmed appearance

For the local player's `USER_PROFILE` appearance (without an override), the SDK
also keeps the last successfully rendered, server-confirmed description for the
current connection. A new body after a local map transfer or respawn starts
restoring it immediately, including a GLB through the file and prepared-model
caches. The model is displayed once its new view is ready. A
matching server baseline retains that view instead of rebuilding it; a changed
baseline replaces it normally. No game-side cache or extra setup is needed.
`appearance_loaded` may therefore fire for the carried visual before the new
body's baseline; it means local visual/socket readiness, not Profile, admission,
combat, action or death-state readiness. Those states still come from the server.

This one-entry visual cache ends with the MoveSync session/connection and is
cleared on disconnect. It is not a persistent account cache and is not reused
for other players or `FIXED`, `GAME` or overridden sources. An absent asset may
still require loading; a new remote player's shape still requires its own valid
baseline. Existing authority, generation and view checks remain unchanged.

Within the same online Player lifetime, automatic Character binding reuses the
last successful Profile. Local map changes therefore do not require another
Profile HTTP round trip. `player.get_profile(true)` explicitly refreshes the
snapshot; `character.refresh_profile()` refreshes and applies it to that Character.
Concurrent requests share one read. Disconnect/retirement invalidates the cache;
failed refreshes report failure while preserving the last successful snapshot for
later reads. Profile edits outside the session require explicit refresh or rejoin.

GLB file and decoded-model caches remain independent of gameplay entry eligibility.

Custom test/adaptor subclasses overriding `GamePlayer.get_profile` must accept the
new optional `refresh: bool = false` argument. Existing calls with no argument
remain source-compatible; Profile and Character network payloads are unchanged.

## Typed presentation and network timing

The SDK typed adapter owns prediction replay, owner correction smoothing and remote
interpolation. `EntitySync.presented_state()` returns a detached display view;
`SessionServer.entity_state(reference)` returns a detached committed State.
Character reads the former for animation. Damage, collision and persistence use the
latter. Never feed smoothed Node transforms back into the model.

No game-owned visual offset, correction timer or extra TickInterpolator is required.
The camera follows the same displayed Player position as the appearance. Entry,
respawn, transfer and explicit discontinuity retire the old display interval.
See [prediction timing and limits](simulation-advanced.md#clock-and-checkpoint-ordering)
and its owner-motion telemetry section. Keep graphics FPS, network RTT, simulation
steps and state publication frequency distinct when measuring the game.

### Root orientation vs. Character local transform

`EntitySync` projects replicated 3D state orientation onto the root
`Player3D` node's `quaternion`; during movement, `PlayerMotion3D.face_motion()`
turns `state.orientation` toward horizontal velocity. `Player3D` instantiates
`character_scene` as a child while preserving the scene's authored local
transform (identity for the default humanoid scene, or any baseline rotation,
offset, or scale authored on a custom `Character` scene). `Player3D._process()`
reads presented motion state to drive presentation (animation, timers, and
action audio) and never resets `character.rotation` or `character.transform`.

- **Prefer simulation `state.orientation` for shared facing.** When a player or
  bot turns toward a stationary target (building, talking, mining, or emoting)
  and all observers should agree on the heading, update `state.orientation` in
  simulation via a game command or controls. Once locomotion resumes,
  `PlayerMotion3D.face_motion()` naturally realigns the root with travel
  velocity.
- **Explicitly undo any client-only `character` transform offset.** If
  presentation temporarily rotates or offsets the child `character` locally (for
  example aiming the visual mesh at a nearby block or seating it inside a
  vehicle), game code owns that temporary offset and must restore `character` to
  its normal baseline local transform (identity for the default scene, or the
  custom scene's authored baseline rotation, offset, and scale) when the
  interaction ends, another pose takes over, or travel resumes. Leaving a stale
  yaw offset on `character` stacks on top of `Player3D.quaternion` and makes the
  character walk sideways or backwards relative to its motion.

## Measure appearance loading in the game

Measure time until the first playable Character and time until the requested
look is ready. Test uncached and cached downloads separately. A bundled model
avoids a second request during entry, while its bytes still count toward the
initial game package. Check rendering cost with the expected number of
characters and equipment items on screen.

### Existing unified Web projects

Certified platform Web builds can retain `gamewave/input/profile="unified-v1"`
with this SDK. The build-owned standard input adapter preserves continuous wheel
magnitude and the EVENTS Pan mapping without installing a legacy host singleton.
Do not add the internal adapter marker to game configuration: ordinary stock Web
exports without the adapter retain their existing standard-host behavior. Fixed
hosts keep their existing profile behavior. Upgrading the SDK does not certify a
game that calls private engine input APIs; those projects retain their fixed path.
