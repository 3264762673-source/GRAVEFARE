extends RefCounted

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## The area-of-interest relation of one map (move_sync/README.md, "Area of interest").
##
## Pure data: no nodes, no network. The runtime owns one per open map on the
## server, feeds it membership, entity presence, sampled positions and game
## overrides, and calls update() at every tick boundary. update() returns the
## pairs whose visibility changed; the runtime projects them onto spawn
## visibility, rollback/snapshot targets and view_begin.
##
## Storage: each member holds a slot in 0..63; one row of the directed matrix is
## one 64-bit int. `views[o]` is what observer o sees, `watchers[e]` who sees
## entity e; they are written together by _set_pair() only, so they stay
## transposes. Distance candidates come from two axis-sorted orders (the two
## lists of an orthogonal list), repaired by neighbour swaps.

const SLOTS := 64
const DISTANCE := 0
const ALWAYS := 1
const NEVER := 2
const PERIOD_LIMIT := 9223372036854775807

## Process-wide like entity generations: a period is never reused, whatever map,
## opening or membership it belongs to (design section 6).
static var _period_counter := 0
## Single-bit mask -> slot index, for walking bits without loops over 64 slots.
static var _BIT_INDEX: Dictionary[int, int] = _bit_index()


static func _bit_index() -> Dictionary[int, int]:
	var table: Dictionary[int, int] = {}
	for slot in SLOTS:
		table[1 << slot] = slot
	return table


## One visibility change of a pair, reported by update() and remove_member().
## Own pairs (an observer and its own entity) are never reported.
class Change extends RefCounted:
	var observer: int
	var entity: int
	var entered: bool
	## The new period when entered; the ended period when left.
	var period: int

	func _init(p_observer: int, p_entity: int, p_entered: bool, p_period: int) -> void:
		observer = p_observer
		entity = p_entity
		entered = p_entered
		period = p_period


## Typed subjects are independent of observer/member slots. Server entities
## never become members; a Character may bind an existing admitted controller.
class Subject extends RefCounted:
	var reference: EntityRef
	var position: Vector2
	var controller_peer := 0
	# Bind the exact registered Character, never the reusable controller id.
	var anchor: WeakRef
	var audience_revision := 0
	var seen_revision := -1
	var periods: Dictionary[int, int] = {}
	var dirty := true


class SubjectChange extends RefCounted:
	var observer: int
	var reference: EntityRef
	var entered: bool
	var period: int

	func _init(p_observer: int, p_reference: EntityRef, p_entered: bool, p_period: int) -> void:
		observer = p_observer
		reference = p_reference.copy()
		entered = p_entered
		period = p_period


var radius := INF
var _entry_margin := 0.0

var _slot_of: Dictionary[int, int] = {}
var _peer_at := PackedInt64Array()
var _member_mask := 0
var _entity_mask := 0
var _position_mask := 0
var _dirty := 0
var _views := PackedInt64Array()
var _watchers := PackedInt64Array()
var _always := PackedInt64Array()
var _never := PackedInt64Array()
var _periods := PackedInt64Array()
var _pos_a := PackedFloat64Array()
var _pos_b := PackedFloat64Array()
var _order_a := PackedInt32Array()
var _order_b := PackedInt32Array()
var _rank_a := PackedInt32Array()
var _rank_b := PackedInt32Array()
var _changes: Array[Change] = []
var _subjects: Dictionary[String, Subject] = {}
var _subject_observers_dirty := false
## Instance tokens distinguish remove/rejoin during a caller-supplied predicate,
## even when the numeric peer and its legacy bitmap slot are immediately reused.
var _subject_memberships: Dictionary[int, RefCounted] = {}
# Revision tokens belong to the relation, and change only with typed pairs.
var _subject_revisions: Dictionary[int, RefCounted] = {}
## Legacy remove_member() keeps its return type. Typed exits are drained by the
## same owner's next typed relation update, including a remove/rejoin boundary.
var _subject_changes: Array[SubjectChange] = []

## Server bodies are observed columns, never observer/member slots.
class ServerColumn extends RefCounted:
	var position := Vector2.ZERO
	var positioned := false
	var periods: Dictionary[int, int] = {}
	var overrides: Dictionary[int, int] = {}

var _server_columns: Dictionary[int, ServerColumn] = {}
## Transpose index, written only with column periods in _set_server_pair.
var _server_views: Dictionary[int, Dictionary] = {}


func _init(view_radius: float = INF, margin: float = 0.0) -> void:
	radius = view_radius
	_entry_margin = margin
	_peer_at.resize(SLOTS)
	_views.resize(SLOTS)
	_watchers.resize(SLOTS)
	_always.resize(SLOTS)
	_never.resize(SLOTS)
	_periods.resize(SLOTS * SLOTS)
	_pos_a.resize(SLOTS)
	_pos_b.resize(SLOTS)
	_rank_a.resize(SLOTS)
	_rank_b.resize(SLOTS)
	_rank_a.fill(-1)
	_rank_b.fill(-1)


## A valid radius is a positive finite number or INF (AOI off).
static func valid_radius(value: Variant) -> bool:
	if not (value is float or value is int):
		return false
	var number := float(value)
	return not is_nan(number) and number > 0.0


## The margin narrows entry only. No retained pair can exceed the configured radius.
static func valid_view(value: Variant, margin: Variant) -> bool:
	if not valid_radius(value) or not (margin is float or margin is int): return false
	var width := float(margin)
	return width == 0.0 or (is_finite(float(value)) and width > 0.0 and width < float(value))


func _limit_squared(retained: bool) -> float:
	var distance := radius if retained else radius - _entry_margin
	return distance * distance


func has_aoi() -> bool:
	return is_finite(radius)


func is_member(peer: int) -> bool:
	return _slot_of.has(peer)


## Add a member. False when the map already holds SLOTS members or the peer is
## already a member. A new slot is always all-zero.
func add_member(peer: int) -> bool:
	if _slot_of.has(peer) or peer <= 0:
		return false
	for slot in SLOTS:
		if (_member_mask >> slot) & 1 == 0:
			_slot_of[peer] = slot
			_subject_memberships[peer] = RefCounted.new()
			_subject_revisions[peer] = RefCounted.new()
			_peer_at[slot] = peer
			_member_mask |= 1 << slot
			_dirty |= 1 << slot
			_subject_observers_dirty = true
			return true
	return false


## Remove a member: every relation it takes part in ends, and its slot is cleared
## in every bitmap and in the period table before it can be reused. Returns the
## ended relations (own pairs excluded).
func remove_member(peer: int) -> Array[Change]:
	_changes = []
	for id: int in _server_columns:
		_set_server_pair(peer, id, false)
		_server_columns[id].overrides.erase(peer)
	var slot: int = _slot_of.get(peer, -1)
	if slot < 0:
		return _changes
	_retire_subject_member(peer)
	_subject_memberships.erase(peer)
	_subject_revisions.erase(peer)
	var bit := 1 << slot
	_entity_mask &= ~bit
	for entity in _bits(_views[slot]):
		_set_pair(slot, entity, false)
	for observer in _bits(_watchers[slot]):
		_set_pair(observer, slot, false)
	_always[slot] = 0
	_never[slot] = 0
	for other in SLOTS:
		_always[other] &= ~bit
		_never[other] &= ~bit
		_periods[slot * SLOTS + other] = 0
		_periods[other * SLOTS + slot] = 0
	_remove_from_orders(slot)
	_position_mask &= ~bit
	_member_mask &= ~bit
	_dirty &= ~bit
	_peer_at[slot] = 0
	_slot_of.erase(peer)
	return _changes


## Whether the member currently owns a live entity. A member without one (the
## gap of a same-map transfer) still observes from its last position.
func set_entity(peer: int, present: bool) -> void:
	var slot: int = _slot_of.get(peer, -1)
	if slot < 0:
		return
	var bit := 1 << slot
	if present == ((_entity_mask & bit) != 0):
		return
	if present:
		_entity_mask |= bit
	else:
		_entity_mask &= ~bit
	_dirty |= bit
	_subject_observers_dirty = true


## A sampled position on the two horizontal axes. Marks the member dirty only
## when it changed.
func set_position(peer: int, a: float, b: float) -> void:
	if peer < 0:
		var column: ServerColumn = _server_columns.get(peer)
		if column != null:
			column.position = Vector2(a, b)
			column.positioned = is_finite(a) and is_finite(b)
		return
	var slot: int = _slot_of.get(peer, -1)
	if slot < 0 or not has_aoi():
		return
	var bit := 1 << slot
	if (_position_mask & bit) != 0 and _pos_a[slot] == a and _pos_b[slot] == b:
		return
	_pos_a[slot] = a
	_pos_b[slot] = b
	if (_position_mask & bit) == 0:
		_position_mask |= bit
		_insert_into_orders(slot)
	else:
		_move_in_order(_order_a, _rank_a, _pos_a, slot)
		_move_in_order(_order_b, _rank_b, _pos_b, slot)
	_dirty |= bit
	_subject_observers_dirty = true


## Force a directed pair of members: ALWAYS, NEVER, or DISTANCE to clear. False
## when either peer is not a member, the pair is the observer's own entity, or
## the mode is unknown.
func set_interest(observer: int, entity: int, mode: int) -> bool:
	if entity < 0:
		if not _slot_of.has(observer) or not _server_columns.has(entity) or mode not in [DISTANCE, ALWAYS, NEVER]: return false
		if mode == DISTANCE: _server_columns[entity].overrides.erase(observer)
		else: _server_columns[entity].overrides[observer] = mode
		return true
	var o: int = _slot_of.get(observer, -1)
	var e: int = _slot_of.get(entity, -1)
	if o < 0 or e < 0 or o == e or mode not in [DISTANCE, ALWAYS, NEVER]:
		return false
	var bit := 1 << e
	_always[o] &= ~bit
	_never[o] &= ~bit
	if mode == ALWAYS:
		_always[o] |= bit
	elif mode == NEVER:
		_never[o] |= bit
	_dirty |= (1 << o) | bit
	return true


func interest(observer: int, entity: int) -> int:
	if entity < 0: return _server_columns[entity].overrides.get(observer, DISTANCE) if _server_columns.has(entity) else DISTANCE
	var o: int = _slot_of.get(observer, -1)
	var e: int = _slot_of.get(entity, -1)
	if o < 0 or e < 0:
		return DISTANCE
	if (_always[o] >> e) & 1:
		return ALWAYS
	if (_never[o] >> e) & 1:
		return NEVER
	return DISTANCE


## Recompute the rows and columns of dirty members and return the changed pairs.
##
## Hot path: one pass over each dirty member's candidates evaluates both
## directions of a pair with one distance; bits are walked without allocating.
func update() -> Array[Change]:
	_changes = []
	var dirty := _dirty
	_dirty = 0
	var aoi := has_aoi()
	var limit := radius * radius
	var entry_limit := _limit_squared(false)
	var forced_columns := _forced_columns()
	# Dirty members already processed in this pass: both directions of a pair
	# with one of them were settled then, and are read back instead.
	var done := 0
	while dirty != 0:
		var low := dirty & -dirty
		dirty ^= low
		var slot: int = _BIT_INDEX[low]
		if (_member_mask & low) == 0:
			continue
		var has_entity := (_entity_mask & low) != 0
		var has_position := (_position_mask & low) != 0
		var always_row := _always[slot]
		var never_row := _never[slot]
		var row := low if has_entity else 0
		var column := low if has_entity else 0
		var candidates := _candidates(slot) & ~low
		var a := _pos_a[slot]
		var b := _pos_b[slot]
		while candidates != 0:
			var bit := candidates & -candidates
			candidates ^= bit
			if (done & bit) != 0:
				row |= _views[slot] & bit
				column |= _watchers[slot] & bit
				continue
			var other: int = _BIT_INDEX[bit]
			var near := not aoi
			var retained_only := false
			if aoi and has_position and (_position_mask & bit) != 0:
				var da := _pos_a[other] - a
				var db := _pos_b[other] - b
				var squared := da * da + db * db
				near = squared <= entry_limit
				retained_only = not near and squared <= limit
			# slot sees other
			var sees_other := near or (retained_only and (_views[slot] & bit) != 0)
			if (_entity_mask & bit) != 0 and ((always_row & bit) != 0 or ((never_row & bit) == 0 and sees_other)):
				row |= bit
			# other sees slot
			var sees_slot := near or (retained_only and (_watchers[slot] & bit) != 0)
			if has_entity and ((_always[other] & low) != 0 or ((_never[other] & low) == 0 and sees_slot)):
				column |= bit
		# Forced pairs outside the square.
		var outside := always_row & ~row & _entity_mask & ~low
		row |= outside
		if has_entity:
			column |= forced_columns[slot] & _member_mask & ~low
		_apply_row(slot, row)
		_apply_column(slot, column)
		done |= low
	_update_server_columns()
	return _changes


## Column view of `_always`: for each entity slot, the observers forcing it.
func _forced_columns() -> PackedInt64Array:
	var out := PackedInt64Array()
	out.resize(SLOTS)
	var members := _member_mask
	while members != 0:
		var low := members & -members
		members ^= low
		var observer: int = _BIT_INDEX[low]
		var forced := _always[observer]
		while forced != 0:
			var bit := forced & -forced
			forced ^= bit
			out[_BIT_INDEX[bit]] |= low
	return out


func sees(observer: int, entity: int) -> bool:
	if entity < 0: return _server_columns.has(entity) and _server_columns[entity].periods.has(observer)
	var o: int = _slot_of.get(observer, -1)
	var e: int = _slot_of.get(entity, -1)
	return o >= 0 and e >= 0 and (_views[o] >> e) & 1 == 1


## The current period of a pair: 0 for the own pair, -1 when not visible.
func period(observer: int, entity: int) -> int:
	if not sees(observer, entity):
		return -1
	if observer == entity:
		return 0
	if entity < 0: return _server_columns[entity].periods[observer]
	return _periods[_slot_of[observer] * SLOTS + _slot_of[entity]]


func observers_of(entity: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if entity < 0:
		if _server_columns.has(entity): out = PackedInt32Array(_server_columns[entity].periods.keys())
		return out
	var e: int = _slot_of.get(entity, -1)
	if e >= 0:
		for observer in _bits(_watchers[e]):
			out.append(int(_peer_at[observer]))
	return out


func visible_to(observer: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for id: int in _server_views.get(observer, {}): out.append(id)
	var o: int = _slot_of.get(observer, -1)
	if o >= 0:
		for entity in _bits(_views[o]):
			out.append(int(_peer_at[entity]))
	return out


func members() -> PackedInt32Array:
	var out := PackedInt32Array()
	for slot in _bits(_member_mask):
		out.append(int(_peer_at[slot]))
	return out


## Register one immutable scoped subject. Its controller, when present, must
## already be a member. Replacing an incarnation requires remove/add, not a
## mutation of a live subject's identity or controller.
func add_subject(reference: EntityRef, position: Vector2, controller_peer: int = 0, visible_with: EntityRef = null) -> bool:
	if reference == null or not reference._valid() or not position.is_finite() \
			or controller_peer < 0 or (controller_peer > 0 and not is_member(controller_peer)):
		return false
	var key := reference._key()
	if _subjects.has(key):
		return false
	var subject := Subject.new()
	if visible_with != null:
		var anchor := _subject(visible_with)
		if controller_peer != 0 or anchor == null or anchor.controller_peer <= 0 or not is_member(anchor.controller_peer):
			return false
		subject.anchor = weakref(anchor)
	subject.reference = reference.copy()
	subject.position = position
	subject.controller_peer = controller_peer
	_subjects[key] = subject
	return true


# Snapshot only this map's registrations. A visibility callback on an earlier
# map may have spawned or retired subjects before we visit this one.
func _registered_subject_keys() -> Array[String]:
	return _subjects.keys()


func move_subject(reference: EntityRef, position: Vector2) -> bool:
	return move_subject_key(reference._key(), position) if reference != null and reference._valid() else false


# Internal canonical-key projection. Public reference operations retain full
# value validation; this caller already owns the registered scoped identity.
func move_subject_key(key: String, position: Vector2) -> bool:
	var subject: Subject = _subjects.get(key)
	if subject == null or not position.is_finite(): return false
	if subject.position != position:
		subject.position = position
		# With distance filtering disabled, motion cannot change a pair. Keep
		# the position current; registration, membership and overrides still
		# invalidate through their existing owners.
		if has_aoi() and subject.anchor == null: subject.dirty = true
	return true


## Retire every view before releasing the subject. Returned changes contain
## detached identity values and can safely outlive the removed registry entry.
func remove_subject(reference: EntityRef) -> Array[SubjectChange]:
	var changes: Array[SubjectChange] = []
	var subject := _subject(reference)
	if subject == null:
		return changes
	_subjects.erase(subject.reference._key())
	var observers := subject.periods.keys()
	observers.sort()
	for observer: int in observers:
		_subject_revisions[observer] = RefCounted.new()
		changes.append(SubjectChange.new(observer, subject.reference, false, subject.periods[observer]))
	subject.periods.clear()
	subject.audience_revision += 1
	return changes


## Run after update(). Characters project the committed member pairs into
## independent periods. Unbound server entities use their own positions.
func update_subjects() -> Array[SubjectChange]:
	var changes := _subject_changes
	_subject_changes = []
	var observers := members()
	observers.sort()
	var keys := _subjects.keys()
	keys.sort()
	var followers: Array[Subject] = []
	for key: String in keys:
		var subject := _subjects[key]
		if subject.anchor != null:
			followers.append(subject)
			continue
		if not subject.dirty and not _subject_observers_dirty:
			continue
		subject.dirty = false
		_update_audience(subject, observers, changes)
	# Resolve one level after all Characters, even when a follower sorts first.
	for subject: Subject in followers:
		var anchor := subject.anchor.get_ref() as Subject
		var revision := anchor.audience_revision if anchor != null else -2
		if revision == subject.seen_revision and not _subject_observers_dirty: continue
		subject.seen_revision = revision
		_update_audience(subject, observers, changes, anchor)
	_subject_observers_dirty = false
	return changes


func _update_audience(subject: Subject, observers: PackedInt32Array, changes: Array[SubjectChange], anchor: Subject = null) -> void:
	for observer: int in observers:
		var visible := (anchor != null and anchor.periods.has(observer)) if subject.anchor != null else _subject_rule(observer, subject)
		if visible == subject.periods.has(observer): continue
		if visible:
			var period := 0 if observer == subject.controller_peer else _next_period()
			if period < 0: continue
			subject.periods[observer] = period
			changes.append(SubjectChange.new(observer, subject.reference, true, period))
		else:
			var previous := subject.periods[observer]
			subject.periods.erase(observer)
			changes.append(SubjectChange.new(observer, subject.reference, false, previous))
		subject.audience_revision += 1
		_subject_revisions[observer] = RefCounted.new()


func sees_subject(observer: int, reference: EntityRef) -> bool:
	var subject := _subject(reference)
	return is_member(observer) and subject != null and subject.periods.has(observer)


func subject_period(observer: int, reference: EntityRef) -> int:
	var subject := _subject(reference)
	return subject.periods.get(observer, -1) if subject != null and is_member(observer) else -1


func subject_observers(reference: EntityRef) -> PackedInt32Array:
	var out := PackedInt32Array()
	var subject := _subject(reference)
	if subject == null:
		return out
	for observer: int in subject.periods:
		if is_member(observer):
			out.append(observer)
	out.sort()
	return out


func visible_subjects(observer: int) -> Array[EntityRef]:
	var out: Array[EntityRef] = []
	if not is_member(observer):
		return out
	var keys := _subjects.keys()
	keys.sort()
	for key: String in keys:
		var subject := _subjects[key]
		if subject.periods.has(observer):
			out.append(subject.reference.copy())
	return out


## SDK-only projection; immutable scoped keys avoid detached reference objects
## when the caller already resolves them through the canonical registry.
func visible_subject_keys(observer: int) -> Array[String]:
	var out: Array[String] = []
	if not is_member(observer): return out
	for key: String in _subjects:
		if _subjects[key].periods.has(observer): out.append(key)
	out.sort()
	return out


func subject_revision(observer: int) -> RefCounted:
	return _subject_revisions.get(observer)


func subject_key_period(observer: int, key: String) -> int:
	var subject: Subject = _subjects.get(key)
	return subject.periods.get(observer, -1) if subject != null and is_member(observer) else -1


## Events route from a frozen canonical anchor, not from a source Node or its
## continued view existence. Eligibility is supplied by the session's existing
## admitted/ready gate; pair overrides do not relocate a spatial event.
func audience_for_anchor(position: Vector2, eligible: Callable = Callable()) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not position.is_finite():
		return out
	var observers := members()
	observers.sort()
	for observer: int in observers:
		if not _near_subject(observer, position):
			continue
		var membership: RefCounted = _subject_memberships.get(observer)
		if eligible.is_valid() and not eligible.call(observer):
			continue
		# A callback may retire or replace a member while checking its ready gate.
		if membership != null and _subject_memberships.get(observer) == membership:
			out.append(observer)
	return out


## Explicit disposal for the same map relation owner; no subject or old
## recipient period may survive a stopped runtime or removed map.
func clear_subjects() -> Array[SubjectChange]:
	var changes := _subject_changes
	_subject_changes = []
	var keys := _subjects.keys()
	keys.sort()
	for key: String in keys:
		changes.append_array(remove_subject(_subjects[key].reference))
	_subject_observers_dirty = false
	return changes


## The simulation snapshot can outlive membership until the end of a tick.
func has_character(reference: EntityRef, peer: int) -> bool:
	var subject := _subject(reference)
	return peer > 0 and is_member(peer) and subject != null and subject.controller_peer == peer


func _subject(reference: EntityRef) -> Subject:
	return _subjects.get(reference._key()) if reference != null and reference._valid() else null


func _subject_rule(observer: int, subject: Subject) -> bool:
	if subject.controller_peer > 0:
		# The member pass already settled distance, retention and overrides.
		# A callback may have queued different interest for the next boundary.
		return sees(observer, subject.controller_peer)
	return _near_subject(observer, subject.position, subject.periods.has(observer))


func _near_subject(observer: int, position: Vector2, retained: bool = true) -> bool:
	var slot: int = _slot_of.get(observer, -1)
	if slot < 0:
		return false
	if not has_aoi():
		return true
	if (_position_mask >> slot) & 1 == 0:
		return false
	var origin := Vector2(_pos_a[slot], _pos_b[slot])
	return origin.is_finite() and origin.distance_squared_to(position) <= _limit_squared(retained)


func _retire_subject_member(peer: int) -> void:
	var keys := _subjects.keys()
	keys.sort()
	for key: String in keys:
		var subject := _subjects[key]
		if subject.controller_peer == peer:
			_subject_changes.append_array(remove_subject(subject.reference))
		elif subject.periods.has(peer):
			_subject_changes.append(SubjectChange.new(peer, subject.reference, false, subject.periods[peer]))
			subject.periods.erase(peer)
	_subject_observers_dirty = true


## Brute-force rule for one pair, used by tests as the reference.
func reference_sees(observer: int, entity: int) -> bool:
	if entity < 0: return _server_columns.has(entity) and _server_rule(observer, entity)
	var o: int = _slot_of.get(observer, -1)
	var e: int = _slot_of.get(entity, -1)
	return o >= 0 and e >= 0 and _rule(o, e)


## Invariant check for tests: views and watchers are transposes, and only
## members appear in either.
func check_transposed() -> bool:
	for o in SLOTS:
		for e in SLOTS:
			var row := (_views[o] >> e) & 1
			var column := (_watchers[e] >> o) & 1
			if row != column:
				return false
			if row == 1 and ((_member_mask >> o) & 1 == 0 or (_member_mask >> e) & 1 == 0):
				return false
	return true


## Test support: whether a free slot is all-zero in every bitmap and the period
## table.
func slot_is_clear(slot: int) -> bool:
	if _views[slot] != 0 or _watchers[slot] != 0 or _always[slot] != 0 or _never[slot] != 0:
		return false
	for other in SLOTS:
		if _periods[slot * SLOTS + other] != 0 or _periods[other * SLOTS + slot] != 0:
			return false
		if (_views[other] >> slot) & 1 or (_watchers[other] >> slot) & 1 \
				or (_always[other] >> slot) & 1 or (_never[other] >> slot) & 1:
			return false
	return true


func slot_of(peer: int) -> int:
	return _slot_of.get(peer, -1)


# ── Internal ────────────────────────────────────────────────────────────────

## The pair rule (design sections 3 and 5): the entity must be live; the own
## pair is always visible; ALWAYS and NEVER override distance; otherwise the
## horizontal distance decides. A member without a sampled position sees only
## its own entity and forced pairs.
func _rule(observer: int, entity: int) -> bool:
	if (_entity_mask >> entity) & 1 == 0:
		return false
	if observer == entity:
		return true
	if (_always[observer] >> entity) & 1:
		return true
	if (_never[observer] >> entity) & 1:
		return false
	if not has_aoi():
		return true
	if (_position_mask >> observer) & 1 == 0 or (_position_mask >> entity) & 1 == 0:
		return false
	var da := _pos_a[entity] - _pos_a[observer]
	var db := _pos_b[entity] - _pos_b[observer]
	return da * da + db * db <= _limit_squared((_views[observer] >> entity) & 1 == 1)


## Members inside the square of side 2*radius around `slot`, from the two orders.
func _candidates(slot: int) -> int:
	if not has_aoi():
		return _member_mask
	if (_position_mask >> slot) & 1 == 0:
		return 0
	return _strip(_order_a, _rank_a, _pos_a, slot) & _strip(_order_b, _rank_b, _pos_b, slot)


func _strip(order: PackedInt32Array, rank: PackedInt32Array, pos: PackedFloat64Array, slot: int) -> int:
	var mask := 1 << slot
	var centre := pos[slot]
	var index := rank[slot] - 1
	while index >= 0 and centre - pos[order[index]] <= radius:
		mask |= 1 << order[index]
		index -= 1
	index = rank[slot] + 1
	while index < order.size() and pos[order[index]] - centre <= radius:
		mask |= 1 << order[index]
		index += 1
	return mask


func _apply_row(observer: int, row: int) -> void:
	var changed := _views[observer] ^ row
	while changed != 0:
		var bit := changed & -changed
		changed ^= bit
		_set_pair(observer, _BIT_INDEX[bit], (row & bit) != 0)


func _apply_column(entity: int, column: int) -> void:
	var changed := _watchers[entity] ^ column
	while changed != 0:
		var bit := changed & -changed
		changed ^= bit
		_set_pair(_BIT_INDEX[bit], entity, (column & bit) != 0)


## The only writer of views and watchers.
func _set_pair(observer: int, entity: int, visible: bool) -> void:
	var current := (_views[observer] >> entity) & 1 == 1
	if current == visible:
		return
	# A callback can queue an override after update() and before update_subjects().
	# Invalidate on the actual transition, not when the rule is requested.
	_subject_observers_dirty = true
	var index := observer * SLOTS + entity
	if visible:
		var value := 0
		if observer != entity:
			value = _next_period()
			if value < 0:
				return
		_views[observer] |= 1 << entity
		_watchers[entity] |= 1 << observer
		_periods[index] = value
		if observer != entity:
			_changes.append(Change.new(int(_peer_at[observer]), int(_peer_at[entity]), true, value))
	else:
		var ended := _periods[index]
		_views[observer] &= ~(1 << entity)
		_watchers[entity] &= ~(1 << observer)
		_periods[index] = 0
		if observer != entity:
			_changes.append(Change.new(int(_peer_at[observer]), int(_peer_at[entity]), false, ended))


## Never wraps: at the limit no further period is allocated and the pair stays
## invisible, with an explicit error (design section 6).
static func _next_period() -> int:
	if _period_counter >= PERIOD_LIMIT:
		SdkLog.error("sync", "[move_sync] AOI view period counter exhausted; no further view can begin")
		return -1
	_period_counter += 1
	return _period_counter


func _insert_into_orders(slot: int) -> void:
	_insert(_order_a, _rank_a, _pos_a, slot)
	_insert(_order_b, _rank_b, _pos_b, slot)


func _insert(order: PackedInt32Array, rank: PackedInt32Array, pos: PackedFloat64Array, slot: int) -> void:
	var low := 0
	var high := order.size()
	while low < high:
		var middle := (low + high) >> 1
		if pos[order[middle]] < pos[slot]:
			low = middle + 1
		else:
			high = middle
	order.insert(low, slot)
	for index in range(low, order.size()):
		rank[order[index]] = index


func _remove_from_orders(slot: int) -> void:
	_remove(_order_a, _rank_a, slot)
	_remove(_order_b, _rank_b, slot)


func _remove(order: PackedInt32Array, rank: PackedInt32Array, slot: int) -> void:
	var index := rank[slot]
	if index < 0:
		return
	order.remove_at(index)
	for after in range(index, order.size()):
		rank[order[after]] = after
	rank[slot] = -1


## Neighbour swaps after one member's coordinate changed (insertion step).
func _move_in_order(order: PackedInt32Array, rank: PackedInt32Array, pos: PackedFloat64Array, slot: int) -> void:
	var index := rank[slot]
	while index > 0 and pos[order[index - 1]] > pos[slot]:
		order[index] = order[index - 1]
		rank[order[index]] = index
		index -= 1
	while index < order.size() - 1 and pos[order[index + 1]] < pos[slot]:
		order[index] = order[index + 1]
		rank[order[index]] = index
		index += 1
	order[index] = slot
	rank[slot] = index


static func _bits(mask: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var slot := 0
	while mask != 0 and slot < SLOTS:
		if mask & 1:
			out.append(slot)
		mask = (mask >> 1) & 0x7FFFFFFFFFFFFFFF
		slot += 1
	return out


func add_server_entity(id: int) -> bool:
	if id >= 0 or _server_columns.has(id): return false
	_server_columns[id] = ServerColumn.new()
	return true


func remove_server_entity(id: int) -> Array[Change]:
	_changes = []
	if not _server_columns.has(id): return _changes
	for observer: int in _server_columns[id].periods.keys():
		_set_server_pair(observer, id, false)
	_server_columns.erase(id)
	return _changes


func _server_rule(observer: int, id: int) -> bool:
	var slot: int = _slot_of.get(observer, -1)
	if slot < 0: return false
	var column: ServerColumn = _server_columns[id]
	var forced: int = column.overrides.get(observer, DISTANCE)
	if forced != DISTANCE: return forced == ALWAYS
	if not has_aoi(): return true
	return column.positioned and (_position_mask >> slot) & 1 == 1 and column.position.distance_squared_to(Vector2(_pos_a[slot], _pos_b[slot])) <= _limit_squared(column.periods.has(observer))


func _set_server_pair(observer: int, id: int, visible: bool) -> void:
	var column: ServerColumn = _server_columns[id]
	if visible == column.periods.has(observer): return
	if visible:
		var next := _next_period()
		if next < 0: return
		column.periods[observer] = next
		if not _server_views.has(observer): _server_views[observer] = {}
		_server_views[observer][id] = true
		_changes.append(Change.new(observer, id, true, next))
	else:
		var ended := column.periods[observer]
		column.periods.erase(observer)
		_server_views[observer].erase(id)
		if _server_views[observer].is_empty(): _server_views.erase(observer)
		_changes.append(Change.new(observer, id, false, ended))


## Rebuild a horizontal grid once at the boundary, not once per recipient.
## Existing views and forced pairs are also candidates, so distant departures
## and ALWAYS/NEVER changes cannot be lost by the spatial query.
func _update_server_columns() -> void:
	if _server_columns.is_empty(): return
	var grid: Dictionary[Vector2i, Array] = {}
	var retained: Dictionary[int, Dictionary] = {}
	for id: int in _server_columns:
		var column: ServerColumn = _server_columns[id]
		if has_aoi() and column.positioned:
			var cell := Vector2i(floori(column.position.x / radius), floori(column.position.y / radius))
			if not grid.has(cell): grid[cell] = []
			grid[cell].append(id)
		for observer: int in column.periods:
			if not retained.has(observer): retained[observer] = {}
			retained[observer][id] = true
		for observer: int in column.overrides:
			if not retained.has(observer): retained[observer] = {}
			retained[observer][id] = true
	for observer: int in members():
		var candidates: Dictionary = retained.get(observer, {})
		var slot: int = _slot_of[observer]
		if not has_aoi():
			for id: int in _server_columns: candidates[id] = true
		elif (_position_mask >> slot) & 1 == 1:
			var cell := Vector2i(floori(_pos_a[slot] / radius), floori(_pos_b[slot] / radius))
			for x in range(-1, 2):
				for y in range(-1, 2):
					for id: int in grid.get(cell + Vector2i(x, y), []): candidates[id] = true
		for id: int in candidates:
			_set_server_pair(observer, id, _server_rule(observer, id))
