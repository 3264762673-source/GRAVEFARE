extends Node3D
## Stand-in map for SQ-RUN until the real maps exist: flat 160 m ground with every marker of the
## plan.md map contract (SquadStart_1..3, TeleporterSite_1..3, ChestSpot_* with meta kind,
## ShrineSpot_*, SupplySpot_*, SpawnZone_*, KillZ). Used as MapSequence.fallback_path.

@export var map_id: StringName = &"test_field"
@export var theme: StringName = &"test"
