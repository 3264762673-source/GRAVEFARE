# V2-MARINE defence clips — machine/technical review (D44-ANIMREC)

Scope: the Meshy block/parry artifact and its 24-bone binding only. This is not a
semantic/visual acting review of the third-person motion.

## Artifact identity

- Source GLB: `assets/models/V2-MARINE/source/V2-MARINE-defence.glb`
  - SHA-256 `3628e22f6f86ea381b6be5d3fdc49e522a10f50b984f0b455c47c2b1cda06656`
  - bytes 587700
- Validated imported copy: `assets/asset_candidates/V2-MARINE/out_block_parry2/V2-MARINE--5952c2a2/V2-MARINE--5952c2a2.glb`
  - identical SHA-256 to the source GLB
- Meshy task: `01a242b8-ee2f-7137-b1b7-580c319dc99f`, rig task `01a22db1-809e-722e-93a7-2187cc2519f0`,
  requested action ids 138 (Block1) and 147 (Sword Parry).
- Original producer receipt (verbatim): `defence/meshy-receipt.json`.
- CLI validation receipt (verbatim): `defence/validation.json`.

## GameStudio CLI validation (engine-cli route)

Command:

```
asset_cli.py validate --file assets/asset_candidates/V2-MARINE/out_block_parry2/V2-MARINE--5952c2a2/V2-MARINE--5952c2a2.glb \
  --project . --engine-cli engine-cli --godot-timeout 240
```

Result: `machine_validation=passed`, `status=pending_review` (visual review separate).

- import: `status=ok`, duration 32.63 s, queued 67.39 s,
  log `.godot/checks/20261207-122537-import-11e6/log.txt`
- inspect run: `status=passed`, exit 0, duration 1.76 s, queued 445.7 s,
  run id `20261207-123338-asset-f83c`,
  log `.godot/checks/20261207-123338-asset-f83c/log.txt`
- Godot report: status `ok`, 1 skinned mesh, 1 surface, root Node3D
- Delivery measurement: AABB 2.201 x 1.700 x 0.889 m, status `measured`

Import and run pass. The large `queued_s` values are the shared editor-host
queue from parallel cards, not asset errors; this replaces the D43
`godot_import_timeout` (`waited 120 s`) producer failure.

## Container/import facts

- skin `Armature`, 24 joints, inverse bind accessor 6, one skinned node
- animations: `Block1` (72 channels, imported length 3.4667 s) and
  `Sword_Parry` (72 channels, imported length 1.8333 s)
- import reports both clips with `loop_mode=none`; the loop semantics are set
  by the project AnimationLibrary aliases, not by the source GLB.

## Library/bone probe (Godot 4.7.2, rendered project import)

- `v2_marine_anims.tres` loads; `block` 3.4666667 s, LOOP_LINEAR,
  31 tracks over 23/24 bones (Spine has no track)
- `parry` 1.8333334 s, LOOP_NONE, 30 tracks over 22/24 bones
  (Spine and head_end have no track)
- every checked track path is `Armature/Skeleton3D:<bone>`
- instantiated `V2-MARINE.tscn` Skeleton3D bone count: 24
- untouched bones are non-deforming end/duplicate joints; `RightArm` is
  animated by both clips (the `d43_anim_check` pose-delta assertions use it).

## Limits (open)

- `action_correspondence` remains provider-`unverified`; no third-person
  rendered review of the block/parry acting, guard silhouette or weapon contact
  was performed in this card.
- provider preview CDN is unreachable from this host (D43 finding).
- no adoption/close: per-action animation (semantic) reviews and visual review
  are still required by the asset ledger contract.
