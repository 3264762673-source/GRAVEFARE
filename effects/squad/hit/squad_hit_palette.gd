class_name SquadHitPalette
extends RefCounted
## Squad hit colours (D-35 board §2.4, SQ-VFX2): each class has its own hit colour, chosen from the
## HitInfo.weapon_id prefix (skill IDs such as `root_slash`, `daemon_minigun`). Presentation only.

const ROOT := Color(0.25, 0.95, 1.0) ## Sword: cyan.
const SUDO := Color(1.0, 0.22, 0.3) ## Crossbow: red.
const DAEMON := Color(1.0, 0.55, 0.12) ## Guns: orange.
const PATCH := Color(1.0, 0.84, 0.28) ## Holy light: gold.
const NEUTRAL := Color(0.4, 0.75, 1.0) ## Unknown / test weapons.
const WEAK := Color(1.0, 0.86, 0.1) ## Weak point outline ring.
const WINDUP := Color(1.0, 0.16, 0.22) ## Enemy wind-up glow.
const BOSS_PHASE := Color(1.0, 0.78, 0.2) ## Boss phase-shift glow.


## Class key ("root" / "sudo" / "daemon" / "patch") from a skill ID, or "" when unknown.
static func class_of(weapon_id: StringName) -> String:
	var id: String = String(weapon_id)
	for prefix: String in ["root", "sudo", "daemon", "patch"]:
		if id.begins_with(prefix + "_") or id == prefix:
			return prefix
	return ""


## Hit colour of the class that fired `weapon_id`; `fallback` when the weapon has no class.
static func color_for(weapon_id: StringName, fallback: Color = NEUTRAL) -> Color:
	match class_of(weapon_id):
		"root":
			return ROOT
		"sudo":
			return SUDO
		"daemon":
			return DAEMON
		"patch":
			return PATCH
	return fallback
