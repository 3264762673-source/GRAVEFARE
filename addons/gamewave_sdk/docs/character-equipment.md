# Equip a Character and keep equipment through appearance changes

Use CharacterEquipment for local equipment presentation. It creates items on
named model sockets and rebuilds them after a successful appearance replacement.
Your game owns inventory, item replication, damage and collision rules.

## Run the sword example

First run [First 3D game](first-3d-game.md) in an initialized `godot-session`
project. Keep its documented import prerequisites and native server/two-client
commands, selecting the copied game-owned `res://game/first_3d/Main.tscn`.
Add `--equipment-demo` after the Godot `--` separator on **all three processes**.
No backend, profile download or external sword asset is required.

Each client equips both local and remote Characters with a code-built sword.
The server changes their shirt color every eight seconds. The camera starts
farther away using the [wide camera preset](character.md#configure-a-wider-camera).
Move and jump, wait for a color change, and check that exactly one sword remains
on each right hand. Leave and Join again to check the newly spawned Character.

| Installed source | Responsibility |
| --- | --- |
| [player.gd](examples/first_3d/player.gd) | Shared Player setup; server publishes appearances, clients attach equipment. |
| [sword.gd](examples/first_3d/sword.gd) | Zero-argument factory; builds a new sword without external assets. |
| [main.gd](examples/first_3d/main.gd) | Existing floor, session/server, controls and Leave/Join lifecycle. |
| [wide_camera.gd](examples/first_3d/wide_camera.gd) | Larger third-person distance and orbit/zoom bounds. |

Read the linked sources: these are the actual runnable caller, not separate
pseudocode. Copy the example directory to your game before adapting it, as
explained in First 3D game; keep installed SDK files unchanged. Remove the
appearance timer in your game. The example's existing coin/save behavior remains
available, but persistence is not required for this equipment check.

## Add equipment to your Player

After adding Player3D to your game-owned Player, execute this on
clients (`not multiplayer.is_server()`). The lifecycle component must already be inside
the scene tree. Supply the included Sword factory or your own trusted factory:

```gdscript
# Fields on your game-owned Player script; copy sword.gd to this path.
const Sword := preload("res://game/sword.gd")
var equipment: CharacterEquipment

func attach_sword() -> void:
    equipment = CharacterEquipment.attach(lifecycle)
    if equipment == null:
        push_error("Equipment could not attach")
        return
    equipment.unavailable.connect(func(slot: String) -> void:
        print("Equipment pending or unsupported: ", slot))
    var error := equipment.set_item("RightHand", Sword.create)
    if error != OK:
        push_error("Sword selection failed: " + error_string(error))
```

Call `attach_sword()` once per client-side Player instance. This equips every
rendered player with the constant demo sword. A real inventory should select a
factory from its replicated item ID. Do not attach only to MoveSync.mine() if
other players' equipment must also be visible.

## Equipment ownership and failures

`CharacterEquipment.attach(character)` requires a live Player3D inside the
scene tree. It returns null for an invalid target; repeated calls return the
same equipment component. Run it on each client that renders the character.

`set_item(slot, factory)` stores a zero-argument Callable. On every build the
factory must return a **new, unparented Node3D**. A PackedScene factory can return
`SWORD_SCENE.instantiate() as Node3D`, provided its root is Node3D. Do not return
a cached instance, add the root to the scene yourself, or perform purchases,
damage, inventory changes or network requests inside the factory.

The component parents the result to the socket and owns its cleanup. On a
successful appearance load it disposes of the previous instance, resolves the
new socket and calls the factory again. No game-side appearance_loaded handler
is needed to reattach the sword. Old socket and item references must not be
retained across appearance changes; query `equipment.item("RightHand")` again
when needed. If querying from an appearance_loaded handler, defer that query
until after signal handlers finish so it observes the rebuild.

`set_item` returning OK means the selection was accepted, not that a sword is
visible. `item(slot)` may be null until a socket exists. `unavailable(slot)` can
mean a pending appearance, an unsupported slot, or an invalid factory result;
it is not a detailed error code. The selection remains registered and is retried
on a later successful appearance load. Observe `appearance_failed(code)` as well.
Neither provisional loading avatar exposes equipment sockets.

Use `equipment.clear_item("RightHand")` to unequip and forget the factory.
If the entire Character is replaced, attach to the new Character and restore the
selection from game-owned state. The linked Player script does this for the
constant demo sword. Equipment is local presentation: item ownership, replicated
item IDs, damage and collision rules remain game responsibilities.

## Supported sockets and local transforms

Names are case-sensitive. The installed Heimdall humanoid supplies these slots:

```text
Root, Torso, Head, Pelvis,
LeftShoulder, RightShoulder, LeftArm, RightArm,
LeftForearm, RightForearm, LeftHand, RightHand,
LeftLeg, RightLeg, LeftShin, RightShin, LeftFoot, RightFoot
```

`RightHand` follows the animated wrist. The equipment root's position,
rotation and scale are relative to that joint; adjust the factory's grip
transform for your weapon. The humanoid socket compensates for the rig's
centimeter scale so item sizing still uses Godot scene units.

Game-owned models can provide these same slots:

| Appearance | How sockets are provided |
| --- | --- |
| Registered scene | Pass a slot-to-NodePath dictionary to `register_scene`; paths are relative to the registered scene root and must resolve to Node3D nodes. |
| Registered GLB | Configure `definition.glb_sockets[model_id][slot]` with the model's exact bone name and an optional Transform3D offset before spawn. |
| Custom provider | Implement `get_socket(slot)` and return its attachment node, or null when unsupported. |

For a scene you ship with a Marker3D at `Rig/RightHandGrip`, the registration is:

```gdscript
var error := definition.register_scene(
    "mygame.robot", preload("res://models/Robot.tscn"), {},
    {"RightHand": NodePath("Rig/RightHandGrip")})
```

This scene/path is a game-supplied asset, not part of the SDK. For an animated
skeleton, put that marker under a BoneAttachment3D bound to the desired bone.
For GLBs, configure the mapping using the actual registered/model ID and bone:

```gdscript
definition.glb_sockets["mygame.robot"] = {
    "RightHand": {"bone": "Hand.R", "transform": Transform3D.IDENTITY}
}
```

`Hand.R` is illustrative, not a universal bone name. Use a valid, registered GLB
with that bone, and provide any needed grip offset. GLB normalization, visual
scale and bone orientation affect the result. Match socket orientation across
your models or choose a per-model factory offset. A model without RightHand
cannot satisfy a right-hand attachment simply because it loaded successfully.
The stock tank provider, for example, supplies no equipment sockets.
