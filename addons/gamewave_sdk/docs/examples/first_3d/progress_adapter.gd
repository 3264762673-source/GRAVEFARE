extends WorldStateAdapter

const Progress := preload("progress.gd")

func decode(value: Variant) -> RefCounted:
	return Progress.decode(value)

func enter(record: SdkStorageRecord) -> Variant:
	var state: RefCounted = decode(record.value) if record.found else Progress.Value.new()
	return state.to_wire() if state != null else null

func checkpoint(record: SdkStorageRecord, point: Variant) -> Variant:
	# Never replace an unknown schema with defaults. These pure transforms may repeat.
	if not record.found or decode(record.value) == null: return null
	var next := decode(point)
	return next.to_wire() if next != null else null

func snapshot(state: RefCounted) -> Variant:
	return state.to_wire()

func capture(actor: Node, state: RefCounted) -> void:
	var current: SimState = actor.canonical_state()
	if current == null: return
	state.position = current.position

func restore(actor: Node, state: RefCounted) -> void:
	actor.restore_progress(state)

func ready(actor: Node) -> bool:
	return actor.progress_ready
