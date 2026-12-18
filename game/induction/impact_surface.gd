extends RefCounted
## Mirror the existing surface labels used by the level and WeaponFX.
## Resolve a hitbox before its enclosing body, then the surrounding prop.


static func read(collider: Object, fallback: StringName = &"stone") -> StringName:
	if not is_instance_valid(collider):
		return fallback
	var part: Node = collider as Node
	for depth in 4:
		if part == null:
			break
		var surface: String = str(part.get_meta(&"surface", ""))
		if part.is_in_group(&"surface_metal") or surface == "metal":
			return &"metal"
		if part.is_in_group(&"surface_stone") or surface == "stone":
			return &"stone"
		if part.is_in_group(&"surface_flesh") or surface == "flesh":
			return &"flesh"
		part = part.get_parent()
	return fallback


static func for_hit(info: RefCounted) -> StringName:
	var target: Node = info.get(&"target") as Node if is_instance_valid(info) else null
	if not is_instance_valid(target) or info.is_weakpoint:
		return &"flesh"
	if info.region in [&"torso", &"backpack", &"arm_l", &"arm_r"]:
		# The field elite carries a separate shell, while the boss applies
		# its stripe pass to the body. Exposed areas retain the soft response.
		if target.has_method(&"has_armor_stripes"):
			var shell: MeshInstance3D = target.get_node_or_null(
					^"Model/MantleAnchor/Mantle/Breakwater"
			)
			if (shell != null and shell.mesh != null) or target.call(&"has_armor_stripes"):
				return &"metal"
	return read(target, &"flesh")
