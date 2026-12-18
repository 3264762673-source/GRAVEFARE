class_name WeaponFeels
extends Resource
## Set of per-weapon hit-feel profiles (FEEL-02). Live values in game/feedback/weapon_feels.tres.

@export var profiles: Array[WeaponFeel] = []


## Profile for a weapon id, or null to keep the plain tier table.
func profile_for(weapon_id: StringName) -> WeaponFeel:
	for profile: WeaponFeel in profiles:
		if profile != null and profile.weapon_id == weapon_id:
			return profile
	return null
