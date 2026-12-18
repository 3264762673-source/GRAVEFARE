## Versioned, non-executable appearance content. Physics and game rules are excluded.
class_name CharacterDescription
extends RefCounted

const Parts := preload("./avatar_parts.gd")
## Model ID of the free default appearance.
const DEFAULT_MODEL_ID := "gw.avatar.default.v1"
## Action names a GLB may bind in [member animation_bindings].
const ACTIONS := ["gw:idle", "gw:walk", "gw:run", "gw:jump", "gw:fall", "gw:land", "gw:wave_forward", "gw:dance", "gw:punch", "gw:death"]
## [code]factory[/code] for an installed model, [code]glb[/code] for one model file, or [code]parts[/code] for a shared-rig appearance.
var kind := ""
## Model identifier, for example [code]gw.avatar.default.v1[/code] or [code]gw.tank.v1[/code].
var model_id := ""
## Model parameters for an installed [code]factory[/code] appearance.
var parameters: Dictionary = {}
## HTTPS URL of a [code]glb[/code] model (or a loopback HTTP URL in development).
var asset_url := ""
## Lowercase SHA-256 of the [code]glb[/code] file.
var asset_sha256 := ""
var _asset_brotli: Dictionary = {}
# Bound to the exact server-resolved descriptor. Plain profile JSON cannot grant network access.
var _catalog_fingerprint := ""

func _mark_catalog_assets() -> void:
	_catalog_fingerprint = JSON.stringify(to_wire()).sha256_text()

func _has_catalog_assets() -> bool:
	return not _catalog_fingerprint.is_empty() and _catalog_fingerprint == JSON.stringify(to_wire()).sha256_text()

## [code]glb[/code] only: action name from [constant ACTIONS] to clip name.
var animation_bindings: Dictionary = {}
## [code]glb[/code] only: uniform scale, 0.01 to 10.
var visual_scale := 1.0
## [code]glb[/code] only: rotation in degrees per axis, -360 to 360.
var visual_rotation := Vector3.ZERO
## [code]glb[/code] only: offset per axis, -10 to 10.
var visual_offset := Vector3.ZERO

## Verified GLB references and selected mesh names by slot for [code]parts[/code].
var parts: Dictionary = {}
## Verified mask references, colors and expression weights for [code]parts[/code].
var style: Dictionary = {}

## The free default appearance, bundled with the SDK for local rendering.
static func default_avatar() -> CharacterDescription:
	return from_wire({"kind": "factory", "model_id": DEFAULT_MODEL_ID, "parameters": {}})

## Reads a stored selection. Retired block outfits use the bundled default on upgrade.
static func _from_saved_selection(raw: Variant) -> CharacterDescription:
	if raw is Dictionary and raw.get("model_id") == "gw.block.v1":
		if raw.get("kind") == "builtin":
			if raw.size() != 3 or not raw.get("parameters") is Dictionary: return null
			raw = raw.duplicate()
			raw.kind = "factory"
		if raw.get("kind") == "factory":
			return default_avatar() if from_wire(raw) != null else null
	return from_wire(raw)

## Validates and parses a wire value (at most 32 KiB of JSON). Returns [code]null[/code] if it is malformed.
static func from_wire(raw: Variant) -> CharacterDescription:
	if not raw is Dictionary or JSON.stringify(raw).to_utf8_buffer().size() > 32768: return null
	if not raw.get("kind") is String or not raw.get("model_id") is String or not _identifier(raw.model_id): return null
	for key: Variant in raw:
		if key not in ["kind", "model_id", "parameters", "asset", "animation_bindings", "visual_transform", "parts", "style"]: return null
	var d := CharacterDescription.new()
	d.kind = raw.kind
	d.model_id = raw.model_id
	if d.kind != "parts" and (raw.has("parts") or raw.has("style")): return null
	match d.kind:
		"factory":
			if raw.has("asset") or raw.has("animation_bindings") or raw.has("visual_transform") or not raw.get("parameters", {}) is Dictionary: return null
			d.parameters = raw.get("parameters", {}).duplicate(true)
			if not _bounded(d.parameters, 0): return null
		"glb":
			if raw.has("parameters") or not raw.get("asset") is Dictionary: return null
			var a: Dictionary = raw.asset
			if not Parts.valid_asset(a, "glb"): return null
			d.asset_url = a.url
			d.asset_sha256 = a.sha256
			d._asset_brotli = a.get("brotli", {}).duplicate(true)
			if not raw.get("animation_bindings", {}) is Dictionary: return null
			d.animation_bindings = raw.get("animation_bindings", {}).duplicate(true)
			for key: Variant in d.animation_bindings:
				var clip: Variant = d.animation_bindings[key]
				if key not in ACTIONS or not clip is String or clip.is_empty() or clip.to_utf8_buffer().size() > 128 or _has_control(clip): return null
			if raw.has("visual_transform"):
				var v: Variant = raw.visual_transform
				if not v is Dictionary or v.size() != 3 or not (v.get("scale") is float or v.get("scale") is int): return null
				d.visual_scale = float(v.scale)
				if not is_finite(d.visual_scale) or d.visual_scale < .01 or d.visual_scale > 10: return null
				if not _vector(v.get("rotation_degrees"), 360) or not _vector(v.get("offset"), 10): return null
				d.visual_rotation = Vector3(v.rotation_degrees[0], v.rotation_degrees[1], v.rotation_degrees[2])
				d.visual_offset = Vector3(v.offset[0], v.offset[1], v.offset[2])
		"parts":
			if raw.has("parameters") or raw.has("asset") or raw.has("animation_bindings") or raw.has("visual_transform"):
				return null
			var style_value: Variant = raw.get("style", {})
			if not Parts.valid(raw.get("parts"), style_value):
				return null
			d.parts = raw.parts.duplicate(true)
			d.style = style_value.duplicate(true)
		_: return null
	return d

## Serializes to a plain Dictionary. Pass [code]false[/code] to omit optional
## download variants when comparing appearances or sending to a legacy peer.
func to_wire(include_transport := true) -> Dictionary:
	var raw := {"kind":kind, "model_id":model_id}
	if kind == "glb":
		raw.asset = {"url":asset_url, "sha256":asset_sha256, "format":"glb"}
		if include_transport and not _asset_brotli.is_empty(): raw.asset.brotli = _asset_brotli.duplicate(true)
		raw.animation_bindings = animation_bindings.duplicate(true)
		raw.visual_transform = {"scale":visual_scale, "rotation_degrees":[visual_rotation.x, visual_rotation.y, visual_rotation.z], "offset":[visual_offset.x, visual_offset.y, visual_offset.z]}
	elif kind == "parts":
		raw.parts = parts.duplicate(true)
		if not include_transport:
			for part: Dictionary in raw.parts.values():
				part.asset.erase("brotli")
		raw.style = style.duplicate(true)
	else: raw.parameters = parameters.duplicate(true)
	return raw

## Returns an independent copy.
func copy() -> CharacterDescription:
	var clone := from_wire(to_wire())
	if clone != null: clone._catalog_fingerprint = _catalog_fingerprint
	return clone
static func _identifier(s: String) -> bool:
	var re := RegEx.create_from_string("^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,95}$")
	return re.search(s) != null
static func _vector(raw: Variant, limit: float) -> bool:
	if not raw is Array or raw.size() != 3: return false
	for n: Variant in raw:
		if not (n is int or n is float) or not is_finite(float(n)) or absf(float(n)) > limit: return false
	return true
static func _bounded(v: Variant, depth: int) -> bool:
	if depth > 4: return false
	if v == null or v is bool: return true
	if v is float or v is int: return is_finite(float(v)) and absf(float(v)) <= 1000000
	if v is String: return v.to_utf8_buffer().size() <= 512
	if v is Dictionary:
		if v.size() > 32: return false
		for key: Variant in v:
			if not key is String or not _identifier(key) or not _bounded(v[key], depth+1): return false
		return true
	if v is Array:
		if v.size() > 32: return false
		for item: Variant in v:
			if not _bounded(item, depth+1): return false
		return true
	return false

static func _has_control(value: String) -> bool:
	for i in value.length():
		var point:=value.unicode_at(i)
		if point<32 or (point>=127 and point<=159): return true
	return false
