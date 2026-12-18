class_name SquadSpawnTable
extends Resource
## Enemy scenes the spawn director buys from, plus the guardian, final boss and intro pack.
## Live table: game/squad/data/run/spawn_table.tres.

@export var entries: Array[SquadSpawnEntry] = []
## Teleporter guardian (热搜巨兽).
@export var guardian_scene: PackedScene
## Final boss (算法).
@export var final_boss_scene: PackedScene
## Fixed tutorial pack near the first landing (刷屏小鬼).
@export var intro_scene: PackedScene
