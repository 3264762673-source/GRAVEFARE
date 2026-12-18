## Game-owned base class for the player-state schema persisted by [WorldPersistence].
## Extend it on the server and assign an instance to [member WorldPersistence.adapter].
## The SDK owns account/Visit lifetimes, receipts and drain; the adapter only defines
## the game's data and how an actor (the player's Character) is captured and restored.
## [method enter] and [method checkpoint] are pure update transforms that may be
## called again after a CAS conflict, so they must not have side effects.
## All base implementations are inert defaults. Store a map or world identity in the value
## when the game has several maps: saved coordinates are valid only for a compatible map.
## Restoration applies the captured material in [code]_move_tick()[/code] at or after its
## captured tick, outside rollback, so replaying that tick applies it again; a server-local
## readiness gate for [method ready] is not a replicated movement property.
class_name WorldStateAdapter
extends RefCounted

## Convert a stored JSON value into the game's typed state, or return null if it is invalid.
## Records written by earlier releases reach this method too: migrate older schemas here. A null
## result makes the player's progress unavailable for this visit and stops its checkpoints; the
## stored data is kept (World persistence guide, "Saved values outlive releases").
func decode(_value: Variant) -> RefCounted: return null
## Pure transform run when a player joins: given the stored [param _record], return
## the JSON value to store (for example with a visit counter incremented). Returning
## null marks the record invalid and disables checkpoint writes for that player.
func enter(_record: SdkStorageRecord) -> Variant: return null
## Pure transform run for each checkpoint: merge the captured [param _snapshot] into the
## latest stored [param _record] and return the JSON value to store, or null to cancel the update.
func checkpoint(_record: SdkStorageRecord, _snapshot: Variant) -> Variant: return null
## Extract the JSON-serializable checkpoint value from the typed [param _state]; it is
## later passed to [method checkpoint]. Return plain values (numbers, strings, arrays,
## dictionaries): a periodic checkpoint is skipped when this value equals the last saved
## one, while an object snapshot cannot be compared and is always written.
func snapshot(_state: RefCounted) -> Variant: return null
## Copy the live data of [param _actor] into [param _state]. Called periodically and
## before a save, only while [method ready] returns true for the actor.
func capture(_actor: Node, _state: RefCounted) -> void: pass
## Apply the loaded [param _state] to [param _actor] once the actor exists and the
## state has been read. Called once per loaded player.
func restore(_actor: Node, _state: RefCounted) -> void: pass
## Return true when [param _actor] is initialized enough to be captured and checkpointed.
func ready(_actor: Node) -> bool: return false
## Optional integer for the sanitized progress channel that
## [signal WorldPersistence.progress_changed] reports to the client (for example a visit count).
func display_value(_state: RefCounted) -> int: return 0
