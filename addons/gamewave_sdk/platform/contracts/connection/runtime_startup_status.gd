class_name RuntimeStartupStatus
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

## Backend-owned startup progress. It conveys no endpoint or admission material.
var attempt := 1
var max_attempts := 3
var retrying := false
var failure_reason := ""

static func from_wire(value: Variant) -> RuntimeStartupStatus:
	if not value is Dictionary: return null
	if not Fields.unsigned(value.get("attempt")) or not Fields.unsigned(value.get("max_attempts")): return null
	if value.attempt < 1 or value.attempt > value.max_attempts or value.max_attempts > 3: return null
	if not value.get("retrying") is bool or not value.get("failure_reason", "") is String: return null
	var status := RuntimeStartupStatus.new()
	status.attempt = int(value.attempt)
	status.max_attempts = int(value.max_attempts)
	status.retrying = value.retrying
	status.failure_reason = value.get("failure_reason", "")
	return status
