## Reliable presentation baseline, scoped to the MoveSync entity and view.
class_name CharacterState
extends RefCounted
const VERSION := 3
var generation: int
var map_epoch: int
var period: int
var sequence: int
var tick: int
var description: CharacterDescription
var revision: String
var profile_status: String
var grounded: bool
var dead: bool
var life: int
var action: String
var action_instance: int
var action_start: int
var duration: float
var entry_phase: int = CharacterEntry.Phase.LOADING
var entry_fallback := false

## Validates a wire dictionary against [param definition] and returns the state, or null if any field is missing, mistyped or out of range.
static func decode(raw: Dictionary, definition: CharacterDefinition) -> CharacterState:
	var catalog_assets := raw.has("catalog_assets")
	if catalog_assets and (not raw.catalog_assets is bool or not raw.catalog_assets): return null
	if raw.size() != (19 if catalog_assets else 18) or raw.get("version")!=VERSION: return null
	for key in ["generation","map_epoch","period","sequence","tick","life","action_instance","action_start"]:
		if not raw.get(key) is int or raw[key]<0: return null
	if raw.generation<=0 or raw.map_epoch<=0 or raw.action_start>raw.tick: return null
	if not raw.get("grounded") is bool or not raw.get("dead") is bool: return null
	if not raw.get("revision") is String or not GameConfigSnapshot.valid_revision(raw.revision): return null
	if not raw.get("action") is String or not definition.supports(raw.action): return null
	if not (raw.get("duration") is float or raw.get("duration") is int) or not is_finite(float(raw.duration)) or raw.duration<0 or raw.duration>30: return null
	if raw.get("profile_status") not in ["loading","ready","unavailable"]: return null
	if not raw.get("entry_phase") is int or raw.entry_phase not in [0, 1, 2] or not raw.get("entry_fallback") is bool: return null
	var desc:=CharacterDescription.from_wire(raw.get("description"))
	if desc==null: return null
	if catalog_assets: desc._mark_catalog_assets()
	var s:=CharacterState.new()
	s.generation=raw.generation; s.map_epoch=raw.map_epoch; s.period=raw.period; s.sequence=raw.sequence; s.tick=raw.tick
	s.description=desc; s.revision=raw.revision; s.profile_status=raw.profile_status; s.grounded=raw.grounded; s.dead=raw.dead; s.life=raw.life
	s.action=raw.action; s.action_instance=raw.action_instance; s.action_start=raw.action_start; s.duration=float(raw.duration)
	s.entry_phase=raw.entry_phase; s.entry_fallback=raw.entry_fallback
	return s
