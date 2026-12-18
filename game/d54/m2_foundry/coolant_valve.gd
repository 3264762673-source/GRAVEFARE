class_name D54CoolantValve
extends FoundryValve
## D54-M2 coolant valve: the M4 FoundryValve (E engages, turns while the marine stays within
## `hold_radius`, gauge amber / red / cyan) with the D54 prompt. "Open" in the base class means the
## turn is complete; here that is "coolant line shut off" (flow diverted into the core).


## Resolve at presentation time so a language change preserves the valve's progress.
func localized_name() -> String:
	match room_id:
		&"high":
			return i18n.text("rail.high", "high valve", {})
		&"low":
			return i18n.text("rail.low", "low valve", {})
	return display_name


func interact_prompt() -> String:
	if started or opened:
		return ""
	return i18n.text("d54.m2.prompt.valve", "Turn coolant valve ({name})", { "name": localized_name() })
