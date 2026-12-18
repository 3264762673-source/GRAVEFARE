extends "res://tests/squad/sq_m1_loop.gd"
## Web instance-uniform budget (rendered): counts GeometryInstance3D nodes whose material declares
## instance uniforms (the shared toon shader family) on real map 1 at landing and during a node
## charge, times the instance-uniform slots per instance, against the WebGL2 limit of 1024 vec4
## items reported by the exported Web build ("Too many instances using shader instance variables").
##   engine-cli check run --project <root> --script <root>/tests/squad/sq_instcount_check.gd --label sq-inst --timeout 600
## Prints SQ_INSTCOUNT_RESULT checks=N failures=M and the counts.

const WEB_LIMIT: int = 1024


func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	events.connect(&"map_started", func(i: int, id: StringName) -> void: map_starts.append([i, String(id)]))
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	if not await _enter_and_select():
		_finish_inst()
		return
	await _landing()
	if hero == null:
		_finish_inst()
		return
	_data["landing"] = _count()
	var tp: Node3D = run.get(&"teleporter") as Node3D
	if tp != null:
		goal = tp.global_position
		goal_radius = 2.5
		var reach: float = float(tp.get(&"interact_radius")) - 0.5
		await _until(func() -> bool: return _flat(hero.global_position - tp.global_position).length() <= reach, 150.0)
		goal = Vector3.INF
		await _press_interact()
		leash_center = tp.global_position
		leash_radius = 8.0
		var peak: Dictionary = {}
		for i in 8:
			await _seconds(5.0)
			var c: Dictionary = _count()
			if peak.is_empty() or int(c["instances"]) > int(peak["instances"]):
				peak = c
		_data["charge_peak"] = peak
	_finish_inst()


## Instances whose material uses instance uniforms, and slots (instance uniforms per shader).
func _count() -> Dictionary:
	var instances: int = 0
	var hidden: int = 0
	var slots: int = 0
	var by_owner: Dictionary = {}
	var per_shader: Dictionary = {}
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if gi == null:
			continue
		var n: int = _instance_uniforms(gi, per_shader)
		if n <= 0:
			continue
		if not gi.is_visible_in_tree():
			hidden += 1
		instances += 1
		slots += n
		var owner_name: String = "other"
		var p: Node = gi
		while p != null:
			if p.is_in_group(&"squad_enemy"):
				owner_name = "enemy"
				break
			if p.is_in_group(&"squad_hero"):
				owner_name = "hero"
				break
			if p.is_in_group(&"push_core"):
				owner_name = "push_core"
				break
			p = p.get_parent()
		by_owner[owner_name] = int(by_owner.get(owner_name, 0)) + 1
		if owner_name == "other":
			var src: String = ""
			var q: Node = gi
			while q != null and src == "":
				src = q.scene_file_path
				q = q.get_parent()
			var others: Dictionary = _data.get_or_add("other_sources", {})
			others[src.get_file() if src != "" else String(gi.name)] = int(others.get(src.get_file() if src != "" else String(gi.name), 0)) + 1
	var enemies: int = get_nodes_in_group(&"squad_enemy").size()
	# Godot allocates a fixed block of instance-uniform slots per geometry instance whose material
	# declares instance uniforms (ShaderLanguage::MAX_INSTANCE_UNIFORM_INDICES = 16), visible or not.
	return {"instances": instances, "hidden": hidden, "slots_declared": slots, "slots_allocated_16": instances * 16,
		"by_owner": by_owner, "alive_enemies": enemies, "web_limit": WEB_LIMIT}


func _instance_uniforms(gi: GeometryInstance3D, cache: Dictionary) -> int:
	var mats: Array[Material] = []
	if gi.material_override != null:
		mats.append(gi.material_override)
	var mi := gi as MeshInstance3D
	if mi != null and mi.mesh != null:
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.get_surface_override_material(s)
			if m == null:
				m = mi.mesh.surface_get_material(s)
			if m != null:
				mats.append(m)
	var best: int = 0
	for m in mats:
		var sm := m as ShaderMaterial
		if sm == null or sm.shader == null:
			continue
		var key: int = sm.shader.get_instance_id()
		if not cache.has(key):
			var c: int = 0
			for line in sm.shader.code.split("\n"):
				if line.strip_edges().begins_with("instance uniform"):
					c += 1
			if sm.shader.code.contains("#include \"res://effects/squad/toon/toon_fx.gdshaderinc\""):
				c += 7
			cache[key] = c
		best = maxi(best, int(cache[key]))
	return best


func _finish_inst() -> void:
	var peak: Dictionary = _data.get("charge_peak", {})
	var land: Dictionary = _data.get("landing", {})
	print("SQ_INSTCOUNT_INFO landing=%s charge_peak=%s" % [JSON.stringify(land), JSON.stringify(peak)])
	_check(not land.is_empty(), "landing counted")
	_check(not peak.is_empty(), "charge counted")
	_data["checks"] = _checks
	_data["failures"] = _failures
	print("SQ_INSTCOUNT_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	if current_scene != null:
		current_scene.queue_free()
	load("res://game/squad/run/upgrade_catalog.gd").call(&"set_table", null)
	for i in 4:
		await process_frame
	quit(0 if _failures.is_empty() else 1)
