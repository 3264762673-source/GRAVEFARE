extends RefCounted

# Game-owned example, not a generic reward service. The authoritative producer
# supplies durable, never-reused, per-account sequence numbers for these streams.
const SOURCES := ["combat", "quests", "deliveries"]
const MAX_GAPS := 64
const MAX_INTEGER := 9007199254740991

# Called inside player.get_store("progress").update(). Currency and the receipt
# change in one CAS. A null return cancels duplicates, invalid input, corrupt
# records or a full gap window; the caller must distinguish these in its game UI.
static func credit(record: SdkStorageRecord, source: String, sequence: int, amount: int) -> Variant:
	if source not in SOURCES or sequence < 1 or sequence > MAX_INTEGER or amount < 1:
		return null
	var value: Dictionary
	if not record.found:
		if record.deleted: return null # Never resurrect a deleted ledger automatically.
		value = {"schema": 1, "coins": 0, "rewards": {}}
	elif not _valid(record.value):
		return null
	else:
		value = record.value.duplicate(true)
	if amount > MAX_INTEGER - int(value.coins): return null
	var stream: Dictionary = value.rewards.get(source, {"through": 0, "gaps": []}).duplicate(true)
	var through := int(stream.through)
	var gaps: Array = stream.gaps
	if sequence <= through or sequence in gaps: return null
	if sequence == through + 1:
		through = sequence
		while not gaps.is_empty() and int(gaps[0]) == through + 1:
			through = int(gaps.pop_front())
	else:
		if gaps.size() >= MAX_GAPS: return null # Backpressure; never evict evidence.
		gaps.append(sequence)
		gaps.sort()
	value.coins += amount
	value.rewards[source] = {"through": through, "gaps": gaps}
	return value

static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and value >= 0 and value <= MAX_INTEGER and floor(float(value)) == float(value)

static func _valid(raw: Variant) -> bool:
	if not raw is Dictionary or raw.get("schema") != 1 or not _integer(raw.get("coins")) or not raw.get("rewards") is Dictionary:
		return false
	if raw.rewards.size() > SOURCES.size(): return false
	for source: Variant in raw.rewards:
		var stream: Variant = raw.rewards[source]
		if source not in SOURCES or not stream is Dictionary or not _integer(stream.get("through")) or not stream.get("gaps") is Array:
			return false
		if stream.gaps.size() > MAX_GAPS: return false
		var previous := int(stream.through) + 1
		for sequence: Variant in stream.gaps:
			if not _integer(sequence) or int(sequence) <= previous: return false
			previous = int(sequence)
	return true
