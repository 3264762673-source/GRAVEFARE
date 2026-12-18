# D54-VFX texture sources

All runtime textures in `effects/d54/textures/` are derived from original images generated for
this project by the GameStudio host image tool (`mcp__game_image__image_generate`, model
`gpt-image-2`, transparent background PNG, 1024 x 1024) on 2026-12-11 (UTC 2026-12-10 19:37–19:43).
The full request/response record (prompt, task id, SHA-256, cost) of each source sits next to it
as `effects/d54/source/<name>_src.json`. The `source/` folder has a `.gdignore`: the 1024 px
sheets are edit sources only and are not imported into the game.

Runtime atlases are rebuilt from the sources by
`engine-cli check run --project <game> --script <game>/effects/d54/tools/build_atlases.gd --headless`
(crop to content, fit to cells, soft edge; prints per-cell stats and `D54_ATLAS_RESULT`).
No third-party or stock images are used. Licence: project-original generated content.

| Source (effects/d54/source/) | Task id | Source SHA-256 (prefix) | Prompt (start) | Runtime atlas |
|---|---|---|---|---|
| `blood_splash_seq_src.png` | `9a050daf0775f503227d70f1b539a6e1e1bf59e3a7c9799b` | `68f9b4b10a777371` | 4-frame animation sequence of ONE directional blood spray, 2x2, origin at the left of each cell | `blood_splash_seq.png` (2x2 flipbook, 256 px cells) |
| `blood_splash_src.png` | `02ab29645fa15fb8e35ddb489c772a35398f140cd4e109fb` | `f0927c2744584c4c` | four separate blood splash bursts, dark crimson, wet highlights | `blood_splash_var.png` (2x2); decal cells 4–5 |
| `blood_drops_src.png` | `d6fb4c018103299127347362bbdc6d01333a4a3669653bdd` | `9ed1037554beed69` | four small blood droplets (round, streak, cluster, teardrop) | `blood_drops.png` (2x2, 128 px); decal cell 6 |
| `blood_mist_src.png` | `cf2c36586f0ea74f9080df9f95fd8636d22dc1f70533a744` | `4732481d4efb715f` | four soft blood mist puffs | `blood_mist.png` (2x2) |
| `blood_decals_round_src.png` | `59bb96a47d664dfb4f6fd09f1c45bfe1886f8bde194b656c` | `0e566fcdfe41bd91` | four blood stains seen straight on (splat, spatter, cluster, puddle) | `blood_decals.png` cells 0–3 and 7 (4x2, 256 px) |
| `muzzle_flash_src.png` | `8217c5e3f3c67b215e359784238550613dc5a3e2a6289f29` | `f60129954409d47e` | four side-view muzzle flashes, four different silhouettes | `muzzle_side.png` (2x2, root on the left edge) |
| `muzzle_front_src.png` | `17d7f40b8aca431e12f0c86d866eeca96e5e29200a2b4a0f` | `e7c40e69a960ef69` | four front-view muzzle flash stars | `muzzle_front.png` (2x2) |
| `impact_sparks_src.png` | `72b4a61ba41c4db6840bb526d5a58ae918f6b785c5d99af7` | `149736257b1064b0` | spark burst, single spark streak, stone chip dust, dark dust puff | `impact_fx.png` (2x2) |
| `hazard_chevron_src.png` | `57ce5fb5cacf586079a698b6b8194166024a9e3bceefc9e9` | `db8a3fd24fce875d` | seamless worn white stencil chevrons on transparency | `hazard_chevron.png` (256 px tile, alpha from luminance) |

Runtime atlas SHA-256 prefixes at delivery: blood_decals `99e7a133975b3ba5`, blood_drops
`011a479c730f75ec`, blood_mist `a592f65916c2d663`, blood_splash_seq `79c960aa9bde0b05`,
blood_splash_var `8ceb170e059ee97d`, hazard_chevron `279f7dcb2952f06f`, impact_fx
`d958b188bb285934`, muzzle_front `b41b578280d96892`, muzzle_side `2bfc49315db73f2a`.

Visual review: none of the sources or atlases were opened by the executor (project rule: no
image viewing in sub-agents). Layout was verified numerically (per-cell coverage, mean colour,
centroid, long axis in the `D54_ATLAS_RESULT` log); in-game screenshots for the lead's visual
review are listed in `docs/execution/D54-VFX.md`.
