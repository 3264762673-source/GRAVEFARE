## A per-player interaction prompt. A prompt is a view, never an authorization.
## Games create these in InteractionTarget3D._get_offer; the SDK supplies identity.
class_name InteractionOffer
extends RefCounted

var action: StringName
var label_key: StringName
var fallback_text: String
var enabled := true
var reason: StringName
var params: Dictionary = {}

var _token := ""
var _lease := ""
var _entity_id := 0
var _generation := 0
var _map_epoch := 0
var _period := 0

static func available(action_id: StringName, key: StringName, text: String, parameters: Dictionary = {}) -> InteractionOffer:
	var offer := InteractionOffer.new()
	offer.action = action_id
	offer.label_key = key
	offer.fallback_text = text
	offer.params = parameters.duplicate(true)
	return offer

static func blocked(action_id: StringName, key: StringName, text: String, code: StringName, parameters: Dictionary = {}) -> InteractionOffer:
	var offer := available(action_id, key, text, parameters)
	offer.enabled = false
	offer.reason = code
	return offer

func copy() -> InteractionOffer:
	var offer := available(action, label_key, fallback_text, params)
	offer.enabled = enabled
	offer.reason = reason
	offer._token = _token
	offer._lease = _lease
	offer._entity_id = _entity_id
	offer._generation = _generation
	offer._map_epoch = _map_epoch
	offer._period = _period
	return offer

func _valid() -> bool:
	return not action.is_empty() and String(action).length() <= 64 and String(label_key).length() <= 128 \
		and fallback_text.length() <= 512 and String(reason).length() <= 128 \
		and (enabled or not reason.is_empty()) \
		and _bounded({"kind": "offer", "lease": "x".repeat(128), "offer": _wire()})

func _wire() -> Dictionary:
	return {"action": String(action), "label": String(label_key), "text": fallback_text,
		"enabled": enabled, "reason": String(reason), "params": params.duplicate(true),
		"entity": _entity_id, "generation": _generation, "epoch": _map_epoch, "period": _period}

static func _decode(value: Dictionary) -> InteractionOffer:
	if value.size() != 10 or not _bounded(value): return null
	for key: String in ["action", "label", "text", "reason"]:
		if not value.get(key) is String: return null
	for key: String in ["entity", "generation", "epoch", "period"]:
		if not value.get(key) is int: return null
	if not value.get("enabled") is bool or not value.get("params") is Dictionary: return null
	var offer := available(value.action, value.label, value.text, value.params)
	offer.enabled = value.enabled
	offer.reason = value.reason
	offer._entity_id = value.entity
	offer._generation = value.generation
	offer._map_epoch = value.epoch
	offer._period = value.period
	return offer if offer._valid() and offer._entity_id != 0 and offer._generation > 0 and offer._map_epoch > 0 and offer._period >= 0 else null

static func _bounded(value: Variant) -> bool:
	return _plain(value) and var_to_bytes(value).size() <= 4096

static func _plain(value: Variant, depth := 0) -> bool:
	if depth > 6: return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT: return true
		TYPE_FLOAT: return is_finite(value)
		TYPE_STRING: return value.length() <= 2048
		TYPE_ARRAY:
			if value.size() > 64: return false
			for item: Variant in value:
				if not _plain(item, depth + 1): return false
			return true
		TYPE_DICTIONARY:
			if value.size() > 32: return false
			for key: Variant in value:
				if not key is String or key.length() > 128 or not _plain(value[key], depth + 1): return false
			return true
	return false
