extends SceneTree
## D54-VFX acceptance 2-4 in the V2 hall (rendered, real entry scene):
##   engine-cli check run --project <game> --script <game>/tests/d54/vfx_firefight_check.gd \
##       --resolution 1280x720 --timeout 300 --label D54-VFX-fight
## 2  muzzle: real bolter shots use the D54 textured flash pool, the flash sits on the view-model
##    Muzzle node, is visible 1-2 rendered frames, and at least 4 different side/front cells show
##    over 8 shots with no cell repeated back to back; bullets on a wall play the D54 surface
##    impact at the contact point (not the FX-03 procedural burst).
## 3  finisher highlight: an enemy hit by an ordinary shot gets no full-body overlay; an enemy
##    with an open finisher window (finisher_ready) gets the violet outline overlay; the two
##    materials differ. One paused screenshot shows muzzle, contact and the outlined target.
## 4  ground warning: the brute's red sweep/charge/slam warning hides on the same physics frame
##    as the attack's damage resolution (<= 1 frame); the bloater ring hides on its blast frame.
## 1b contact blood: same-region stacking limit (<= 3 contacts within 0.6 m per 0.3 s) and the
##    particles fade near the camera (material near_fade_start 0.8 m); quality low halves budgets.
## Also: no red-cube BoxMesh in any spawned blood emitter during the run.
## Fixtures, clearly not human evidence: the player is invulnerable and script-driven; enemies are
## spawned at fixed spots; finisher windows are opened through the enemy's public API.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const BRUTE := "res://game/v2/enemies/XenoBrute.tscn"
const BLOATER := "res://game/v2/enemies/XenoBloater.tscn"
const HOME := Vector3(30, 0.05, 40.5)

var u: Util
var game: Node
var level: Node
var player: Node3D
var intent: Object
var director: Node
var gore: Node
var weapons: Node
var bus: Node
var hits: Array = []
var attacks: Array = []
var explosions: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless":
		u.check(false, "rendered run required (no --headless)")
		u.finish("D54_VFX_FIGHT_RESULT")
		quit(1)
		return
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	level = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(6)
	player = game.get("player")
	intent = player.get("intent")
	for node: Node in level.get_node("Enemies").get_children():
		node.queue_free()
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	player.set(&"defence_enabled", true)
	director = root.get_tree().get_first_node_in_group(&"effects_director")
	gore = director.get_node("Gore")
	weapons = director.get_node("WeaponFX")
	bus = root.get_node("/root/CombatEvents")
	bus.connect(&"hit_landed", func(info: Object) -> void: hits.append([info.get("target"), info.get("weapon_id"), Engine.get_physics_frames()]))
	bus.connect(&"enemy_attack", func(e: Node3D, id: StringName) -> void: attacks.append([e, id, Engine.get_physics_frames()]))
	bus.connect(&"explosion", func(p: Vector3, r: float) -> void: explosions.append([p, r, Engine.get_physics_frames()]))
	await u.frames(4)
	await _muzzle_and_impact_check()
	await _finisher_check()
	await _warning_sync_check()
	await _bloater_ring_check()
	await _contact_limits_check()
	_no_red_cubes_check()
	u.finish("D54_VFX_FIGHT_RESULT")
	quit(0)


func _face(point: Vector3) -> void:
	var to: Vector3 = point - (player.get("camera") as Node3D).global_position
	player.rotation.y = atan2(-to.x, -to.z)
	var cam: Node3D = player.get("camera")
	cam.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())


func _spawn(path: String, node_name: String, at: Vector3) -> Node3D:
	var e: Node3D = (load(path) as PackedScene).instantiate() as Node3D
	e.name = node_name
	level.get_node("Enemies").add_child(e)
	e.global_position = at
	var to: Vector3 = player.global_position - at
	e.rotation.y = atan2(to.x, to.z)
	return e


func _d54_flashes() -> Array[Node]:
	var out: Array[Node] = []
	for c: Node in weapons.get_children():
		if c.name.begins_with("D54Flash"):
			out.append(c)
	return out


# ---------------------------------------------------------------- 2 muzzle + impact

func _muzzle_and_impact_check() -> void:
	player.global_position = HOME
	player.set(&"velocity", Vector3.ZERO)
	# Aim at the nearest wall so the bolts hit the stone surface.
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var eye: Vector3 = HOME + Vector3(0, 1.6, 0)
	var target: Vector3 = Vector3.ZERO
	for i: int in 16:
		var a: float = TAU * float(i) / 16.0
		var q := PhysicsRayQueryParameters3D.create(eye, eye + Vector3(sin(a), -0.1, cos(a)) * 12.0, 1)
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty() and absf((hit["normal"] as Vector3).y) < 0.3 and eye.distance_to(hit["position"]) > 2.5:
			target = hit["position"]
			break
	u.check(target != Vector3.ZERO, "found a wall to shoot")
	_face(target)
	await u.frames(6)
	var flashes: Array[Node] = _d54_flashes()
	u.check(flashes.size() >= 3, "WeaponFX pools D54 textured flashes (%d)" % flashes.size())
	var cells: Array = []
	var visible_frames: Array[int] = []
	var muzzle_err: float = 99.0
	var impacts_before: int = int((weapons.call(&"stats") as Dictionary).get("surface_hits", 0))
	var shots: int = 0
	var shot_png: String = ""
	for shot: int in 8:
		var before: Dictionary = {}
		for f: Node in flashes:
			before[f] = (f.get("history") as Array).size()
		intent.set(&"fire", true)
		intent.set(&"fire_pressed", true)
		await physics_frame
		intent.set(&"fire_pressed", false)
		intent.set(&"fire", false)
		var fired: Node = null
		for w: int in 20:
			for f: Node in flashes:
				if (f.get("history") as Array).size() > int(before[f]):
					fired = f
			if fired != null:
				break
			await physics_frame
		if fired == null:
			continue
		shots += 1
		cells.append((fired.get("last_cells") as Array).duplicate())
		# Muzzle anchor: the flash sits on the view-model Muzzle node.
		var vm: Node = (player.get("camera") as Node).get_node_or_null("ViewModel")
		if vm != null:
			var t: Transform3D = vm.call(&"muzzle_transform")
			muzzle_err = minf(muzzle_err, (fired as Node3D).global_position.distance_to(t.origin))
		# Count rendered frames with the flash quads on screen.
		var n: int = 0
		for k: int in 6:
			await RenderingServer.frame_post_draw
			if bool(fired.call(&"flash_visible")):
				n += 1
			if shot == 2 and k == 0 and shot_png == "":
				shot_png = await u.screenshot("muzzle_shot")
		visible_frames.append(n)
		await u.frames(14)
	var side_cells: Dictionary = {}
	var front_cells: Dictionary = {}
	var repeats: int = 0
	for i: int in cells.size():
		side_cells[cells[i][0]] = true
		front_cells[cells[i][1]] = true
		if i > 0 and cells[i][0] == cells[i - 1][0] and cells[i][1] == cells[i - 1][1]:
			repeats += 1
	u.data["muzzle_cells"] = cells
	u.data["muzzle_visible_frames"] = visible_frames
	u.data["muzzle_anchor_error_m"] = snappedf(muzzle_err, 0.001)
	u.check(shots >= 6, "bolter shots fired through the D54 flash (%d/8)" % shots)
	u.check(side_cells.size() >= 4 and front_cells.size() >= 3, "4 side outlines and >= 3 front outlines show over 8 shots (%d/%d)" % [side_cells.size(), front_cells.size()])
	u.check(repeats == 0, "no flash repeats the previous outline (%d)" % repeats)
	var frames_ok: bool = not visible_frames.is_empty()
	for n: int in visible_frames:
		frames_ok = frames_ok and n >= 1 and n <= 2
	u.check(frames_ok, "each flash is visible 1-2 rendered frames (%s)" % str(visible_frames))
	u.check(muzzle_err < 0.05, "flash sits on the muzzle node (%.3f m)" % muzzle_err)
	var d54_active: int = 0
	for c: Node in weapons.get_children():
		if c.name.begins_with("D54Impact") and bool(c.call(&"is_active")):
			d54_active += 1
	var impacts_after: int = int((weapons.call(&"stats") as Dictionary).get("surface_hits", 0))
	u.check(impacts_after > impacts_before, "bolts hit the wall (%d)" % (impacts_after - impacts_before))
	u.check(d54_active >= 1, "wall hits play the D54 surface impact (%d active)" % d54_active)
	u.data["shot_muzzle"] = shot_png


# ---------------------------------------------------------------- 3 finisher outline

func _overlays(enemy: Node) -> Array:
	var out: Array = []
	var model: Node = enemy.get_node_or_null("Model")
	for mi: Node in (model if model != null else enemy).find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi as MeshInstance3D
		if m.visible and m.material_overlay != null:
			out.append(m.material_overlay)
	return out


func _finisher_check() -> void:
	player.global_position = HOME
	player.rotation.y = 0.0
	await u.frames(2)
	var fwd: Vector3 = -(player.get("camera") as Node3D).global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var side: Vector3 = Vector3.UP.cross(fwd).normalized()
	var hit_x: Node3D = _spawn(XENO, "HitXeno", HOME + fwd * 6.0 - side * 1.1)
	var fin_x: Node3D = _spawn(XENO, "FinisherXeno", HOME + fwd * 6.0 + side * 1.1)
	hit_x.set(&"health", 10000.0)
	fin_x.set(&"health", 10000.0)
	for e: Node3D in [hit_x, fin_x]:
		e.set_physics_process(false)
	await u.frames(4)
	# Ordinary shot on hit_x (real bolter fire).
	_face(hit_x.global_position + Vector3.UP * 1.1)
	await u.frames(3)
	var h0: int = hits.size()
	intent.set(&"fire", true)
	intent.set(&"fire_pressed", true)
	await physics_frame
	intent.set(&"fire_pressed", false)
	intent.set(&"fire", false)
	var waited: int = 0
	while waited < 30 and not _hit_on(hit_x, h0):
		await physics_frame
		waited += 1
	u.check(_hit_on(hit_x, h0), "an ordinary bolter shot lands on the first xeno")
	await u.frames(2)
	var hit_overlays: Array = _overlays(hit_x)
	u.check(hit_overlays.is_empty(), "ordinary hit: no full-body overlay on the hit xeno (%d)" % hit_overlays.size())
	# Finisher window on fin_x.
	fin_x.call(&"open_finisher_window", 3.0)
	await u.frames(4)
	var outline: Material = load("res://effects/d54/materials/finisher_outline.tres") as Material
	var fin_overlays: Array = _overlays(fin_x)
	var all_outline: bool = not fin_overlays.is_empty()
	for m: Variant in fin_overlays:
		all_outline = all_outline and m == outline
	u.check(bool(fin_x.call(&"is_executable")), "finisher window makes the second xeno executable")
	u.check(all_outline, "finisher-ready xeno wears the violet outline overlay (%d meshes)" % fin_overlays.size())
	u.check(_overlays(hit_x).is_empty(), "the ordinary-hit xeno still has no overlay")
	var flash_c2: Material = load("res://effects/glitch_head/hit_flash_c2.tres") as Material
	var omat: ShaderMaterial = outline as ShaderMaterial
	u.check(outline != flash_c2 and omat != null and omat.get_shader_parameter(&"outline_color") != Color(1, 1, 0.92, 1),
		"outline material differs from the hit-flash material")
	u.data["outline_color"] = str(omat.get_shader_parameter(&"outline_color")) if omat != null else ""
	# Paused firefight frame: fire at hit_x while fin_x is outlined, pause right after the shot.
	var h1: int = hits.size()
	intent.set(&"fire", true)
	intent.set(&"fire_pressed", true)
	await physics_frame
	intent.set(&"fire_pressed", false)
	intent.set(&"fire", false)
	waited = 0
	while waited < 30 and not _hit_on(hit_x, h1):
		await physics_frame
		waited += 1
	await process_frame
	paused = true
	u.data["shot_firefight_paused"] = await u.screenshot("firefight_paused")
	paused = false
	# Window closes -> outline goes away.
	fin_x.set(&"_finisher_left", 0.0)
	if fin_x.has_method(&"_refresh_finisher_marker"):
		fin_x.call(&"_refresh_finisher_marker")
	await u.frames(8)
	var still: bool = false
	for m: Variant in _overlays(fin_x):
		still = still or m == outline
	u.check(not still or bool(fin_x.call(&"is_executable")), "outline clears when the xeno is no longer executable")
	for e: Node3D in [hit_x, fin_x]:
		e.queue_free()
	await u.frames(2)


func _hit_on(target: Node, from: int) -> bool:
	for i: int in range(from, hits.size()):
		if hits[i][0] == target:
			return true
	return false


# ---------------------------------------------------------------- 4 warning sync

func _warning_sync_check() -> void:
	var results: Dictionary = {}
	for kind: StringName in [&"sweep", &"slam", &"charge"]:
		player.global_position = HOME
		player.set(&"velocity", Vector3.ZERO)
		await u.frames(2)
		var fwd: Vector3 = -(player.get("camera") as Node3D).global_basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var dist: float = 2.2 if kind != &"charge" else 6.0
		var b: Node3D = _spawn(BRUTE, "SyncBrute_%s" % kind, HOME + fwd * dist)
		await u.frames(3)
		b.call(&"setup_swarm", player)
		b.call(&"force_attack", kind)
		var warning: Node = b.call(&"warning")
		var shown_frame: int = -1
		var hide_frame: int = -1
		var resolve_frame: int = -1
		var a0: int = attacks.size()
		var shot_taken: bool = false
		for f: int in 360:
			await physics_frame
			var ws: Dictionary = warning.call(&"warning_state")
			if shown_frame < 0 and bool(ws["visible"]):
				shown_frame = Engine.get_physics_frames()
			if shown_frame >= 0 and not shot_taken and float(ws["progress"]) > 0.5:
				shot_taken = true
				u.data["shot_warning_%s" % kind] = await u.screenshot("warning_%s" % kind)
			for i: int in range(a0, attacks.size()):
				if attacks[i][0] == b and resolve_frame < 0:
					resolve_frame = int(attacks[i][2])
			if shown_frame >= 0 and hide_frame < 0 and not bool(ws["visible"]):
				hide_frame = int(warning.get(&"hidden_at_physics_frame"))
			if hide_frame >= 0 and (resolve_frame >= 0 or f > shown_frame + 200):
				break
		var delta: int = absi(hide_frame - resolve_frame) if hide_frame >= 0 and resolve_frame >= 0 else 999
		results[kind] = {"shown": shown_frame, "hidden": hide_frame, "resolved": resolve_frame, "delta_frames": delta}
		u.check(shown_frame >= 0, "%s: ground warning shows" % kind)
		u.check(delta <= 1, "%s: warning hides within 1 physics frame of the hit resolution (%s)" % [kind, str(results[kind])])
		b.queue_free()
		await u.frames(4)
	u.data["warning_sync"] = results
	var sample: Node3D = (load("res://game/v2/enemies/XenoBruteWarning.tscn") as PackedScene).instantiate()
	var mat: ShaderMaterial = sample.get_node("Mesh").material_override as ShaderMaterial
	u.check(mat.get_shader_parameter(&"chevrons") is Texture2D, "warning material samples the chevron PNG texture")
	u.check(float(mat.get_shader_parameter(&"fill_alpha")) <= 0.15, "inner fill stays low-alpha (%.2f)" % float(mat.get_shader_parameter(&"fill_alpha")))
	sample.free()


func _bloater_ring_check() -> void:
	player.global_position = HOME
	await u.frames(2)
	var fwd: Vector3 = -(player.get("camera") as Node3D).global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var bl: Node3D = _spawn(BLOATER, "SyncBloater", HOME + fwd * 3.0)
	await u.frames(3)
	var fx: Node = root.get_tree().get_first_node_in_group(&"v2_defence_fx")
	var e0: int = explosions.size()
	bl.call(&"start_swell")
	await u.frames(2)
	var ring: Node = null
	for n: Variant in fx.get(&"live"):
		if is_instance_valid(n) and (n as Node).scene_file_path.ends_with("XenoBruteWarning.tscn"):
			ring = n
	u.check(ring != null, "bloater swell shows the ground ring")
	var blast_frame: int = -1
	for f: int in 180:
		await physics_frame
		if explosions.size() > e0:
			blast_frame = int(explosions[e0][2])
			break
	await physics_frame
	var hidden: int = int(ring.get(&"hidden_at_physics_frame")) if ring != null and is_instance_valid(ring) else -1
	var d: int = absi(hidden - blast_frame) if hidden >= 0 and blast_frame >= 0 else 999
	u.data["bloater_ring"] = {"blast": blast_frame, "hidden": hidden}
	u.check(d <= 1, "bloater ring hides on the blast frame (%d frames)" % d)
	await u.frames(10)


# ---------------------------------------------------------------- 1b contact limits

func _contact_limits_check() -> void:
	var stats0: Dictionary = gore.call(&"stats")
	var x: Node3D = _spawn(XENO, "StackXeno", HOME + Vector3(0, 0, -4))
	x.set(&"health", 100000.0)
	x.set_physics_process(false)
	await u.frames(3)
	var info_script: Script = load("res://game/core/hit_info.gd") as Script
	for i: int in 8:
		var info: Object = info_script.new()
		info.set(&"target", x)
		info.set(&"attacker", player)
		info.set(&"position", x.global_position + Vector3(0.05 * i, 1.2, 0))
		info.set(&"direction", Vector3(0, 0, -1))
		info.set(&"normal", Vector3(0, 0, 1))
		info.set(&"weapon_id", &"bolter")
		info.set(&"tier", 1)
		info.set(&"damage", 1.0)
		gore.call(&"play_hit", info)
	await process_frame
	await process_frame
	var stats1: Dictionary = gore.call(&"stats")
	var played: int = int(stats1.get("contacts_played", 0)) - int(stats0.get("contacts_played", 0))
	var suppressed: int = int(stats1.get("contacts_suppressed", 0)) - int(stats0.get("contacts_suppressed", 0))
	u.data["stack"] = {"played": played, "suppressed": suppressed}
	u.check(played <= 3 and suppressed >= 5, "8 hits in one spot: <= 3 contacts, rest suppressed (%d/%d)" % [played, suppressed])
	var mat: ShaderMaterial = load("res://effects/d54/materials/blood_splash_seq.tres") as ShaderMaterial
	u.check(is_equal_approx(float(mat.get_shader_parameter(&"near_fade_start")), 0.8), "contact spray fades inside 0.8 m of the camera")
	# Quality: low halves contact pool and decal lifetime.
	director.call(&"set_quality", &"low")
	await process_frame
	var low: Dictionary = gore.call(&"stats")
	director.call(&"set_quality", &"high")
	await process_frame
	var high: Dictionary = gore.call(&"stats")
	u.data["quality"] = {"low_contacts": low.get("contact_limit"), "high_contacts": high.get("contact_limit"),
		"low_decal_life": low.get("decal_lifetime"), "high_decal_life": high.get("decal_lifetime")}
	u.check(int(low.get("contact_limit", 99)) < int(high.get("contact_limit", 0)), "low quality pools fewer contacts")
	u.check(float(low.get("decal_lifetime", 99.0)) < float(high.get("decal_lifetime", 0.0)), "low quality keeps residue shorter")
	x.queue_free()


func _no_red_cubes_check() -> void:
	var cubes: int = 0
	for e: Node in gore.get_node("Emitters").get_children():
		var p: CPUParticles3D = e as CPUParticles3D
		if p != null and p.visible and p.mesh is BoxMesh:
			cubes += 1
	for n: Node in root.find_children("*", "CPUParticles3D", true, false):
		var p: CPUParticles3D = n as CPUParticles3D
		if p != null and p.visible and p.emitting and p.mesh is BoxMesh and p.get_parent() == level:
			cubes += 1
	u.check(cubes == 0, "no visible blood emitter draws BoxMesh cubes in the V2 mission (%d)" % cubes)
