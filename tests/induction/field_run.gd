extends "res://tests/d54/m1_check.gd"
## Use the existing M1 pilot's movement, combat and interaction decisions.
## Entry, order presentation, result and isolation checks are specific to this route.

const SHELLS := {
	&"xeno": "Model/CombMount/BoneCombs",
	&"spitter": "Model/GillMount/GillFans",
	&"bloater": "Model/CoreBone/RibCage",
	&"elite": "Model/MantleAnchor/Mantle",
}
var _mounts: Dictionary = {}
var _shots: Dictionary = {}
var _last_kill: float = -1.0
var _shown_actions: Dictionary = {}
var _early_scope := false
var _remote_interact := false
var _bell_target := false


func _maybe_interact(node: Node3D) -> void:
	# The receiver is still dark during the last gallery wave. Sending a
	# second look towards a locked control can cancel the pilot's turn.
	if node == mission.lever and not mission.lever.enabled:
		return
	super._maybe_interact(node)


func _settings() -> Array:
	var s: Node = game.settings
	return [s.training_done, s.armor_tier, s.campaign_best.duplicate(true), s.volume.duplicate(),
		s.quality, s.camera_strength, s.easy_fire, s.touch_sensitivity, s.mouse_sensitivity, s.fov]


func _dial(path: String, powered: bool) -> bool:
	var dial: Node = level.get_node_or_null(path)
	return dial != null and dial.get_node("Joined").visible == powered and dial.get_node("Split").visible != powered


func _check_devices(idx: int) -> void:
	if idx not in [0, 5, 6, 8, 11]:
		return
	var raised: bool = idx >= 6
	u.check(mission.bridge_down == raised and mission.bridge_link.enabled == raised
		and mission.bridge.is_open() == raised, "bridge and traversal agree at %d" % idx)
	u.check(_dial("Gallery/CrankRing", idx >= 5) and _dial("Gallery/Hall/Dial", raised)
		and _dial("Gallery/Corner/Dial", raised), "crank and route rings at %d" % idx)
	u.check(_dial("Sanctum/Altar/Dial", idx >= 8) and _dial("Sanctum/Gate/Seal", idx >= 11)
		and mission.back_door.unlocked == (idx >= 11), "relay and door seals at %d" % idx)
	if idx == 11:
		u.check(_last_kill >= 0 and mission._clock - _last_kill >= mission.final_contact_seconds - 0.001,
			"last contact clears before evacuation")


## The utility waits for frame_post_draw. Launching it without awaiting leaves
## control sampling on the same physics ticks as an uninstrumented run.
func _shot_once(label: String) -> void:
	if _shots.has(label) or DisplayServer.get_name() == "headless":
		return
	_shots[label] = Engine.get_physics_frames()
	u.call(&"screenshot", label)


func _inspect_creatures() -> void:
	var cam: Camera3D = player.get("camera") as Camera3D
	for foe: Node3D in _alive_enemies():
		var kind: StringName = foe.get_meta(&"kind", &"")
		if not SHELLS.has(kind):
			continue
		# A fresh skeleton may need one animation update to resolve its attachment.
		if not _mounts.has(kind):
			var shell: MeshInstance3D = foe.get_node_or_null(SHELLS[kind]) as MeshInstance3D
			if shell == null or shell.mesh == null or not shell.is_visible_in_tree():
				continue
			var mount: BoneAttachment3D = shell.get_parent() as BoneAttachment3D
			var size: Vector3 = shell.global_basis.get_scale().abs()
			if mount != null and mount.bone_idx >= 0 \
					and size[size.min_axis_index()] > 0.45 and size[size.max_axis_index()] < 1.8 \
					and foe.scene_file_path.begins_with("res://game/induction/creatures/"):
				_mounts[kind] = str(size)
		if DisplayServer.get_name() == "headless":
			continue
		var point: Vector3 = foe.call(&"aim_point")
		if not cam.is_position_in_frustum(point):
			continue
		var label: String = "enemy_%s" % kind
		var cue: StringName = foe.call(&"telegraph_kind")
		var warning: String = "warning_%s" % cue
		if _shots.has(label + "_close") and (cue == &"" or _shots.has(warning)):
			continue
		var ray := PhysicsRayQueryParameters3D.create(cam.global_position, point, 1, [player.get_rid()])
		if not player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		_shot_once(label)
		if cam.global_position.distance_to(point) <= 6.0:
			_shot_once(label + "_close")
		if cue in [&"parry", &"unblockable"]:
			_shot_once(warning)
	if mission.phase == &"exit" and _last_kill >= 0 and mission._clock - _last_kill >= 0.25:
		_shot_once("final_plus_250ms")


func _observe_kill(foe: Node3D, _info: RefCounted) -> void:
	if mission.phase != &"clear" or not level.is_ancestor_of(foe):
		return
	_last_kill = mission._clock
	if mission.spawned_segments.has(&"bank5") and mission.alive_count() == 0 and mission._queued_count() == 0:
		_shot_once("final_contact")


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/check")
		DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	for i in 800:
		if DisplayServer.get_name() == "headless" or not game.boot_loading():
			break
		await process_frame
	await u.frames(20)
	print("FIELD_MENU ", menus.main_menu_visible())
	var menu: Control = menus.v2_main_menu()
	var touch: Control = game.touch
	touch.force_visible = true
	await u.screenshot("menu")
	if OS.get_cmdline_user_args().has("film_hold=on"):
		await u.frames(66)
	var old_feel: Resource = game.feedback.weapon_feels
	var unlock: int = game.settings.campaign_unlocked
	var prefs: Array = _settings()
	menu.induction_button.pressed.emit()
	for i in 300:
		await process_frame
		if game.level_path == game.induction_path:
			break
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.get("intent")
	var orders: Node = level.get_node("Orders")
	u.check(game.campaign_index == -1, "standalone run")
	u.check(orders.active and paused and game.desktop_input.blocked, "initial cinematic freezes the game")
	u.check(game.feedback.weapon_feels.profile_for(&"bolter") != null, "ranged profile applied")
	u.check(game.feedback.weapon_feels.profile_for(&"chainsword") != null, "melee profile applied")
	mission.completed.connect(_on_pilot_completed)
	mission.phase_changed.connect(_on_pilot_phase)
	rng.seed = 5401
	var seen: Array[int] = []
	var captured: Dictionary = {}
	var peak: int = 0
	var hits: Array = []
	root.get_node("CombatEvents").enemy_killed.connect(_observe_kill)
	root.get_node("CombatEvents").hit_landed.connect(func(info: RefCounted) -> void:
		if info.attacker == player:
			hits.append(info.weapon_id)
			_shot_once("hit_melee" if info.is_melee else "hit_ranged")
	)
	player.call(&"set_input_owner", &"script")
	for tick in 14000:
		await physics_frame
		if _pilot_done:
			break
		if not orders.active and not seen.has(orders.index):
			seen.append(orders.index)
			u.check(not paused and root.get_camera_3d() == player.camera, "live lesson %d" % orders.index)
			_check_devices(orders.index)
		if orders.active:
			if not seen.has(orders.index):
				u.check(orders.index == 0, "only the prologue may take the camera")
			var idx: int = orders.index
			if not seen.has(idx):
				seen.append(idx)
				print("FIELD_ORDER ", idx, " phase=", mission.phase, " t=", snappedf(_game_t, 0.1))
				u.check(paused and not touch.visible and not intent.fire, "frozen %d" % idx)
				u.check(root.get_camera_3d() == orders.get_node("Camera"), "order camera %d" % idx)
				_check_devices(idx)
			if orders.elapsed > 0.83 and not captured.has(idx):
				captured[idx] = true
				await u.screenshot("scene_%02d" % idx)
			if orders.elapsed > 1.88 and not captured.has(idx + 30):
				captured[idx + 30] = true
				await u.screenshot("detail_%02d" % idx)
			continue
		if not player.get("alive"):
			break
		if not captured.has(60 + orders.index):
			captured[60 + orders.index] = true
			await u.frames(5)
			u.check(not paused and touch.visible and root.get_camera_3d() == player.get("camera"), "play restored %d" % orders.index)
			await u.screenshot("play_%02d" % orders.index)
		var prompt: Control = orders.get_node("HudLayer/Guidance")
		if prompt.visible:
			_shown_actions[String(prompt.action)] = true
			if orders.index == 6 and mission._returning and prompt.action in [&"aim", &"cycle", &"swap"]:
				_early_scope = true
			if orders.index in [4, 7] and prompt.action == &"interact":
				var device: Node3D = mission.lever if orders.index == 4 else mission.relay
				_remote_interact = _remote_interact or player.global_position.distance_to(device.global_position) > 4.2
		if mission.phase == &"bell":
			_bell_target = _bell_target or mission.objective_info().target == mission.bell
		if tick % 900 == 0:
			print("FIELD_TRACE ", player.position, " phase=", mission.phase, " targets=", mission.alive_count())
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		peak = maxi(peak, mission.alive_count())
		_inspect_creatures()
		_pilot(dt)
		if mission.step == 3 and not mission.spawned_segments.has(&"gallery3"):
			intent.reload = true
	await u.frames(6)
	await u.screenshot("end")
	if OS.get_cmdline_user_args().has("film_hold=on"):
		await u.frames(172)
	print("FIELD_STATS ", mission.stats, " orders=", seen, " hits=", hits.size())
	u.check(_pilot_done and game.last_results.get("won", false), "pilot evacuated")
	u.check(peak <= 7 and peak > 0, "active cap")
	u.check(hits.has(&"bolter") and hits.has(&"chainsword"), "live hits of both profiles")
	u.check(seen == range(12) and orders.index == 12 and not orders.active, "prologue, live steps and direct evacuation")
	u.check(game.settings.campaign_unlocked == unlock, "progress unchanged")
	u.check(_settings() == prefs, "campaign bests, training, armour and preferences unchanged")
	for kind: StringName in SHELLS:
		u.check(_mounts.has(kind), "live skeletal attachment and world scale for %s" % kind)
	u.data["shown_actions"] = _shown_actions.keys()
	u.check(not _early_scope, "scope waits until the return to the bridge")
	u.check(not _remote_interact, "interactions are local")
	u.check(not _bell_target, "the signal never sends Seven back to the bell")
	u.data["attachments"] = _mounts
	u.data["event_frames"] = _shots
	u.data["orders"] = seen
	u.data["stats"] = mission.stats.duplicate()
	root.get_node("CombatEvents").enemy_killed.disconnect(_observe_kill)
	game.start_campaign_mission(0)
	u.check(game.campaign_index == 0 and game.feedback.weapon_feels == old_feel, "original campaign restored")
	u.check(game.level.get_node("Mission").alive_cap == 19 and not touch.field_mode, "legacy pacing and touch")
	u.check(not game.level.has_node("Orders") and not game.level.has_node("Sanctum")
		and not game.level.has_node("Gallery"), "lesson-only scenes removed")
	var original: Node = game.level.get_node("Mission")
	for kind: StringName in SHELLS:
		var scene: PackedScene = original.call(&"_scene_for", kind)
		u.check(scene.resource_path == original.KIND_PATHS[kind], "campaign model restored for %s" % kind)
	u.finish("FIELD_RUN_RESULT")
