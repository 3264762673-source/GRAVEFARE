## Where a player enters the world: a map and the initial state of its entity
## (session/README.md, "Maps"). The server's `entry` hook
## receives the saved entry, or null, and returns the entry to use.
##
## The `entry` option enables map persistence: the SDK keeps each player's map
## and initial state in the Storage store `world.gamewave.map_checkpoint` of its World
## (an in-memory store outside a managed World). A result naming a map that is
## not open refuses the admission. Without `entry`, every entry goes to `main`
## and nothing is stored. Checkpoints keep the state properties only, not
## `_move_data()` fields. Do not combine `entry` with the typed `world_entry`
## hook; the server fails with WORLD_TRANSFER_CONFIG_INVALID.
class_name MapEntry
extends RefCounted

## Name of the map the player enters.
var map_name: String
## Initial state of the player's entity: declared state property name to value (see the character's `_move_state()`); copied on construction.
var state: Dictionary


## Creates an entry for [param map] with a copy of [param initial_state].
func _init(map: String = "", initial_state: Dictionary = {}) -> void:
	map_name = map
	state = initial_state.duplicate(true)
