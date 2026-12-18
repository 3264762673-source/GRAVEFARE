# Seven's limb fittings

Attach `res://game/seven/harness/Harness.tscn` directly under the existing
`Marine/Model/Armature/Skeleton3D` with the gloved `performer.res` body. The
fittings share the old 24 joint bind and do not change the suit or the original
attachments. The raised numeral, brass piping, receiver, glove shells, knee and
ankle pivots and toe guards share one opaque surface with shadows disabled.
The hand caps on this version follow their respective wrist bones.

After the project's normal import, use Godot 4.7 and Python with NumPy.
The committed meshes need no build step to play. Run the first command only
to rebuild from the original gloved performer. All temporary files go in
`tmp/seven/harness/`.

```sh
python3 tools/seven/harness.py "$GODOT_BIN"
export CHECK_OUT="$PWD/tmp/seven/harness/proof"
mkdir -p "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy --disable-vsync \
  --resolution 1024x640 --fixed-fps 60 --script res://tests/seven/harness_check.gd -- contacts
python3 tests/seven/harness_contacts.py "$CHECK_OUT/contacts.bin"
```

Use a rendered window. Require both `HARNESS_RESULT` and `HARNESS_CONTACT_RESULT`
with zero failures and check for engine errors. Without the `contacts` argument
the renderer only runs the visual, bind, stretch and draw checks. All quality
presets keep the hero detail constant. The measured draw increment in this
isolated scene excludes the rest of the level.

The contact check reads the actual Godot meshes and skin matrices after acting
modifiers. It tests the left receiver against the shoulder shell and fittings
at 21 samples of every planted line. Its regions are defined in bind-space
metres for this actor. Coplanar contact, motion between samples, carried props
and other body parts are outside this test. Use the saved close and wide views
to inspect seam quality and the hand silhouette.

## Dialogue glove

Place `res://game/seven/harness/HandAct.tscn` beside `Harness` under the same
actor skeleton. Call `frame(id, t)` with normalized line time on every seek.
`promise`, `window`, `late`, `here`, `ticket` and `home` enable an independent
palm and fifteen finger joints attached to the live `LeftHand`. The two
offline mesh variants omit the fixed left fist and join the new palm to the
old cuff. Other lines, `reset()`, disabling the component and leaving the tree
restore the original mesh references. Keep the field close-up on `Harness`
alone.

Rebuild the glove after changing the performer or fittings. The generated
`HandRig.tscn` and three `.res` files are included for normal play. The test
uses the story clock, acting modifier, seated pose, breastplate and collar.

```sh
python3 tools/seven/harness_hand.py "$GODOT_BIN"
export CHECK_OUT="$PWD/tmp/seven/harness/hand-proof"
mkdir -p "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy --disable-vsync \
  --resolution 896x560 --fixed-fps 60 --script res://tests/seven/harness_hand_check.gd -- dense
python3 tests/seven/harness_hand_contacts.py "$CHECK_OUT/hand.bin"
```

Require `HAND_RESULT` and `HAND_CONTACT_RESULT` with zero failures. The dense
pass samples 161 poses per line, including both endpoints. Omit `dense` for
21 poses per line. The first check compares every retained vertex attribute,
triangle and material, checks the handoff across cuts, and measures the wrist
transform and draw increment. The second requires an overlapping cuff seal
and tests proper triangle crossings against the suit, armour, collar, helmet,
breastplate and other digits. The finger roots and wrist overlap intentionally.
The contact check excludes coplanar faces, props and motion between samples.
