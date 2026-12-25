# A desktop Player renders into the host. Its own Window can be permanently
# unfocused. The host registers before autoloads and sends application edges
# on both legacy and capability-based launches.
extends RefCounted

static func hosted() -> bool:
	return not OS.has_feature("web") and not OS.has_feature("mobile") and Engine.has_singleton("GameWaveHost")

# A launch starts in the foreground. The first gain may arrive only on input.
var focused := true
var paused := false

func foreground() -> bool:
	return focused and not paused

func observe(what: int) -> bool:
	match what:
		Node.NOTIFICATION_APPLICATION_FOCUS_IN: focused = true
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT: focused = false
		Node.NOTIFICATION_APPLICATION_PAUSED: paused = true
		Node.NOTIFICATION_APPLICATION_RESUMED: paused = false
		_: return false
	return true
