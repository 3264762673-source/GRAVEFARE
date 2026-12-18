extends RefCounted
## One detached observation from the active driver. No retained tick cache.
var mode := "unknown"
var prediction_enabled := false
var tick_status := "no_runtime"
var prediction_status := "no_runtime"
var local_tick := -1
var authority_tick := -1
var predicted_tick := -1
var tick_rate := 0.0
var prediction_health: Dictionary = {}

func to_wire() -> Dictionary:
	return {"schema_version": 1, "prediction_health": prediction_health.duplicate(true), "mode": mode, "prediction_enabled": prediction_enabled,
		"tick_status": tick_status, "prediction_status": prediction_status,
		"local_tick": local_tick if local_tick >= 0 else null,
		"authority_tick": authority_tick if authority_tick >= 0 else null,
		"predicted_tick": predicted_tick if predicted_tick >= 0 else null,
		"tick_rate": tick_rate if is_finite(tick_rate) and tick_rate > 0 else null}

func observed() -> void:
	tick_status = "available" if local_tick >= 0 and authority_tick >= 0 else "no_authority"
	if not prediction_enabled: prediction_status = "prediction_disabled"
	elif predicted_tick >= 0 and authority_tick >= 0: prediction_status = "available"
