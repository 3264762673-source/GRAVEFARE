extends RefCounted
## D40-MONSTERS: one-time first-appearance notices for the D-40b monsters (docs/design_v2.md §18.1,
## §16.6 style). Level scripts call `MonsterIntro.announce(self, &"spitter")` (load this script; no
## class_name) when the monster is first shown on its own; repeated calls in a session do nothing.

const TEXTS := {
	&"spitter": ["v2.monster.spitter", "Spitter: lobs green acid from range — strafe out of the way or hold Q to block"],
	&"bloater": ["v2.monster.bloater", "Bloater: rushes in, swells red and explodes — shoot it from afar or press Space to dodge (blocking won't work)"],
	&"winged": ["v2.monster.winged", "Winged xeno: circles high and dives — parry the blue dive with Q to knock it down, then F to execute"],
	&"brute": ["v2.monster.brute", "Armoured xeno: the third hit of its combo glows blue and can be parried; red sweeps and charges can only be dodged"],
}

static var _shown: Dictionary = {}


## Show the notice for `kind` once per session. Returns true when it was shown now.
static func announce(from: Node, kind: StringName) -> bool:
	if _shown.has(kind) or not TEXTS.has(kind) or from == null or not from.is_inside_tree():
		return false
	var state := from.get_node_or_null(^"/root/GameState")
	if state == null:
		return false
	_shown[kind] = true
	var entry: Array = TEXTS[kind]
	state.call(&"notify", StringName(String(entry[0])), String(entry[1]), {})
	return true


static func was_shown(kind: StringName) -> bool:
	return _shown.has(kind)


## Campaign restart / new session: allow the notices again.
static func reset() -> void:
	_shown.clear()
