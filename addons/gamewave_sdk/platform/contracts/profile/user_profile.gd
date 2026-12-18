class_name UserProfile
extends RefCounted
var revision := "0"
var updated_at := ""
var character: CharacterDescription
static func from_wire(raw: Variant) -> UserProfile:
	if not raw is Dictionary or raw.get("schema_version") != 1 or not raw.get("revision") is String or not raw.get("updated_at") is String: return null
	if not GameConfigSnapshot.valid_revision(raw.revision): return null
	var p := UserProfile.new()
	p.character = CharacterDescription._from_saved_selection(raw.get("character"))
	if p.character == null: return null
	p.revision = raw.revision
	p.updated_at = raw.updated_at
	return p
func copy() -> UserProfile:
	var p := UserProfile.new()
	p.revision = revision
	p.updated_at = updated_at
	p.character = character.copy()
	return p
