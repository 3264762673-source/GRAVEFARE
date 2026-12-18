extends WorldStateAdapter

## Game-owned schema and actor behavior; no platform lifecycle code.
const Progress := preload("res://game/player_progress.gd")

func decode(value: Variant) -> RefCounted:
	return Progress.from_wire(value)

func enter(record: SdkStorageRecord) -> Variant:
	var progress := Progress.from_wire(record.value) if record.found else Progress.new()
	if progress == null or progress.visits == 2147483647: return null
	progress.visits += 1
	return progress.to_wire()

func checkpoint(record: SdkStorageRecord, point: Variant) -> Variant:
	var progress := Progress.from_wire(record.value) if record.found else null
	if progress == null: return null
	progress.position = point
	return progress.to_wire()

func snapshot(state: RefCounted) -> Variant:
	return (state as SessionPlayerProgress).position

func capture(actor: Node, state: RefCounted) -> void:
	(state as SessionPlayerProgress).position = actor.position

func restore(actor: Node, state: RefCounted) -> void:
	actor.restore_position((state as SessionPlayerProgress).position if state != null else actor.position)

func ready(actor: Node) -> bool:
	return actor.progress_ready

func display_value(state: RefCounted) -> int:
	return (state as SessionPlayerProgress).visits
