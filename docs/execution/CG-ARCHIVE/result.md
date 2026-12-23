# D04 and D06 • Central Dispatch studies

Independent local insert studies at ed25e3ab. Production renders, audio, bilingual lettering and any public use are outside this card. No executable game, mission, journal, platform or player data is changed. This setup must never be described as gameplay footage.

## D04 • load path

- D03 establishes a sightline through the upper grille. Use this proposal only if descent really reaches the lower deck. D05 owns the actionable pickup. No extraction, hand on the spanner or motor restart is present here.
- The real ArchiveDrive, ArchiveReader, VoiceCylinder and FieldReliquary are distinct sources. The drive and protruding drum are 12.681 m apart in the original. The local close-up uses an original 1× ArchiveDrive without its motor script and one original 1× VoiceCylinder. A new short linkage and a pinned open wrench bridge these in an independent study. No claim that the wrench was present in the game.
- The frozen 0.45 m pitch-radius wheel has a 30 × 50 × 26 mm tooth at index 24. OffsetJaw is an open, bevelled 30.20 mm die with a 0.10 mm allowance at each side and the closed face. At the heel, a 15.50 mm radius fixed pin takes the load with 0.10 mm clearance. The forward socket sits on the actual crown key. Six static curls sit on the catch. The tooth carries a shallow oil bead and three short drag marks.
- New geometry is deterministic offline Python, following the project's Foundry conventions. Rebuild only local mesh resources with `python3 -B tests/cinematics/dispatch/forge.py`. Add `--check` for a byte check. Material families and wear use UV2. The same exposure controls cover, metallic, roughness and height. Metric texture islands, pixel-filtered grain and view-space slope use the existing iron texture on the new metal. No time source or post effect moves the residue.
- Frame zero is the loaded heel and Ward’s hovering glove. Approach from outside the handle and stop by frame 16. Trace the jam at 37–43, the clevis by 56, forward stem by 69, and one crown at 79. Fingers advance only towards the rim from stage left. Keep the source room low and leave a single leather rub near the reach. No added voice.
- 36 × 20.25 mm gate, 70 mm, 99 frames. Position is solved at the original brass rim's left tangent. Per-vertex checks use the four original skin influences, 16 original bones and bind poses of the Spanwatch glove. Tool clearance is a conservative depth over its projected bounding strip. Drum clearance uses the radial/axial envelope. Checks cover all vertices at 60 Hz. No cloth or physics simulation. Reach gap is 5.56 mm at f95, 2.66 mm at f96, 0.83 mm at f97 and 0.22 mm at f98, via Index3 vertex 1432. Minimum projected hand-to-tool clearance is 26.61 mm. Gear, support, wrench and drum stayed fixed.

## D06 • held and deliberately read

- D05 owns retrieval. D06 can be skipped entirely before D07. The real quest binding in `game/seven/quest/quest_log.gd` connects the HUD tab to `_open_from_hud` and the log entry to `_show_page`. The fourth-chapter branch of `_mail_run` selects `quest.dispatch` only when `mission.core_taken` is true. The source strings below were compared directly to the supplied D06 brief and `localization/messages.json`. No words, actor, caption, UI, sound, prompt or timestamp are drawn into the study.
  - EN “Lowbank pickup and garrison recovery canceled. An hour later, they told us to hold ten more minutes.”
  - ZH “调度单上，低岸接运和守军接回都早已取消。那道多守十分钟的命令，是一小时后才来的。”
- `field_reliquary.gd` and the measured `Machines/CarriedCore/Cylinder` use the same VoiceCylinder asset as the static prop, at the original carried scale of 0.64. The hand study reuses one node and aligns its crown to Held, independent of the physical carrying pose in the campaign. It does not claim the game has this hand insert.
- 36 × 20.25 mm gate, 65 mm, 126 editorial frames. The localized journal belongs on its own layer to camera right. Carrying supplies a stable neutral grip between palm, little finger and thumb around the twelve-sided key. Only a new explicit read can begin the single asymmetric squeeze. Index, middle and ring finger approach the seal with separate delays, reach near f80, then ease slightly without letting go. The camera and drum stay fixed. Leaving or closing cancels immediately, with possession retained on close. Waiting after 4.2 s has no timer consequence. Reopening requires a new action.
- Six skin probes are measured against the actual indexed triangles in the crown frame at 60 Hz. The three held contacts, in order, are 231, 3454 and 4444. Three finger landings are 1773, 2433 and 3101. Bounds use a dodecagonal frustum and conservative circular envelopes of the torus, cap and hub, swept across all 4,485 skin vertices. This tests vertices, not continuous triangle–triangle collision. Measured maximum sustained gap 2.00 mm, maximum sustained drift 2.10 mm, peak finger travel 20.11 mm, minimum simultaneous maximum landing gap 1.51 mm, minimum envelope clearance 0.59 mm. The original rig and bind poses are unchanged.

## Reproduce

Use the isolated worktree or an approved integration tree with all project inputs. The renderer is the existing compatibility backend. Use Studio's selected engine. Keep a dedicated GPU slot for rendered checks and Studio's existing display preference. The checker does not launch gameplay or read a game save.

```sh
W="$PWD"
D=/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.55.9
bash tools/install_webrtc_native.sh
python3 -B tests/cinematics/dispatch/forge.py --check
engine-cli check import --project "$W" --timeout 240
engine-cli check scripts --project "$W" --timeout 240
check_archive() {
  engine-cli check run --project "$W" --label cg-archive-v001 --timeout 180 "$@"
}
check_archive --headless --script "$D/scripts/check_procedural_asset.gd" -- --require-markers=Grip,WorkTip,Bearing res://tests/cinematics/dispatch/Spanner.tscn
check_archive --headless --script "$D/scripts/check_procedural_asset.gd" -- --require-markers=Spindle res://tests/cinematics/dispatch/Coupling.tscn
check_archive --script "$D/scripts/check_scene_surfaces.gd" -- --enclosed-interior --no-ground res://tests/cinematics/dispatch/Archive.tscn
check_archive --script "$D/scripts/check_lookdev_baseline.gd" -- res://tests/cinematics/dispatch/Archive.tscn
plate() {
  check_archive --script "$W/tests/induction/cg_archive_check.gd" --fps 30 --resolution 800x450 -- --language=en "$@"
}
plate shot=D04 width=2560 view=beauty frames=0,16,55,98
plate shot=D06 reading=on width=2560 view=beauty frames=0,45,78,79,80,81,82,125
plate shot=D06 width=960 view=beauty frames=0,80
plate shot=D06 held=off reading=on width=960 view=beauty frames=0,80
```

- Omit frames for the full local sequence. For editorial handles use explicit frame numbers, -8 through shot length +7. Each requested output is a 16:9 native RGB image from a 4× MSAA private SubViewport at 1.0 scale. The small outer window is independent of capture dimensions. Sample phase is (n + 0.5) / 30. The marker `CG_ARCHIVE_RESULT` and isolated `result.json` are both required. Each view writes to `CHECK_OUT/<view>/<six-digit frame>.png`. A refused reading must report rendered false and write no stills.
- Shared views include beauty, clay, front, side, wide, contact, no_rim, hand, body and cylinder. D04 also includes jaw, tool, rear, edge, no_fx, fx and tool_layer. D06 also includes reverse. Body, hand, cylinder, fx and tool_layer are switchable same-camera RGB review passes, not transparent mattes. Material, light and mesh sources remain independently editable. Isolated turnarounds have a rear inspection light.

## Recovery

D04 original assembly commit 1266d4c0 followed by first reviewed close-ups at 17338025. Headless checks for the reframed opening and D06 passed with 1,844 scripts compiled. Re-run both rendered selections after any change. D04 lower-deck opening and D06 held-hand framing are pending visual recheck. No release approval or game wiring is implied.
