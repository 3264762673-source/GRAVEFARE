extends RefCounted
## Editable World only. Set GW_DEBUG_CHECKPOINT=deny to exercise the missing Host.


static func allowed() -> bool:
	return (
			OS.has_feature("editor")
			and OS.is_debug_build()
			and OS.get_environment("GW_DEBUG_CHECKPOINT") in ["", "allow"]
	)
