extends "res://tests/induction/field_through.gd"
## The external pack check uses the existing input pilot and observes real
## actors, visible models, dialogue and guidance. No spawn or state injection.
## Run with tools/field/greyline_pack_check.py to isolate profiles and drivers.

var _observed: Dictionary = {}
var _current_pass: Dictionary = {}
var _garments: Dictionary = {}
var _seen_actors: Dictionary = {}
var _sample_ticks: int = 0
var _voice_glyphs: Dictionary = {}


func _play() -> void:
	var source: bool = _arg("pack", "") == "source"
	var sandbox: String = OS.get_environment("CHECK_OUT")
	var inventory: String = sandbox.path_join("inventory.txt")
	u.check(FileAccess.file_exists(inventory), "client resource inventory supplied")
	var names: PackedStringArray = FileAccess.get_file_as_string(inventory).split("\n", false)
	u.check(names.size() >= 22, "nonempty edition manifest")
	for item: String in names:
		var path: String = "res://" + item
		if path.ends_with(".json"):
			u.check(FileAccess.file_exists(path), "embedded text " + item)
		else:
			u.check(ResourceLoader.exists(path), "resource remap " + item)
	for excluded: String in [
		"tests/induction/field_through.gd",
		"tools/field/greyline_pack_check.py",
		"project.godot",
	]:
		var original: String = "res://" + excluded
		var present: bool = (
				FileAccess.file_exists(original)
				or FileAccess.file_exists(original + ".remap")
		)
		u.check(present == source, "isolated resource namespace " + excluded)
	u.data["pack"] = _arg("pack", "")
	u.data["resource_count"] = names.size()
	u.data["render_device"] = RenderingServer.get_video_adapter_name()
	u.data["engine"] = Engine.get_version_info().string
	u.data["application"] = ProjectSettings.get_setting("application/config/name")
	u.data["observations"] = _observed
	u.data["glyphs"] = _voice_glyphs
	if not u.failures.is_empty():
		return
	await super._play()
	u.check(_observed.keys() == ["station", "works"], "both chapters inspected")
	u.check(not _voice_glyphs.is_empty(), "voiced captions sampled")
	u.check(_voice_glyphs.size() == _voices.size(), "every observed voice has text")


func _station() -> bool:
	_begin_pass("station")
	var finished: bool = await super._station()
	_end_pass("station")
	return finished


func _journey() -> void:
	_begin_pass("works")
	await super._journey()
	_end_pass("works")


func _begin_pass(section: String) -> void:
	_garments = {}
	_seen_actors = {}
	_sample_ticks = 0
	_current_pass = {
		"arms": _garments,
		"enemies": _seen_actors,
		"gestures": {},
		"responses": {},
		"max_pose": {},
		"targets": {},
		"sound": {},
		"music": {},
		"field": false,
		"marks": 0,
		"upright": true,
	}
	_observed[section] = _current_pass
	var map: Node = game.level
	_current_pass["path"] = map.scene_file_path
	var expected: String = game.induction_path if section == "station" else game.foundry_path
	u.check(map.scene_file_path == expected, "correct scene path " + section)
	for piece: String in [
		"GreyBlast",
		"FieldHit",
		"FieldWarning",
		"FieldDash",
		"FieldShards",
		"FieldQuality",
		"FieldScore",
		"FieldSound",
		"Orders/CutFoley",
		"Orders/Camera/SurfaceProof/Seal",
		"RailSet",
	]:
		u.check(map.has_node(piece), "installed " + section + "/" + piece)
	var hall: Node = map.get_node("ReactiveYard" if section == "station" else "PressureHall")
	if section == "station":
		var kinds: Dictionary = {}
		for unit: MeshInstance3D in hall.units:
			kinds[unit.kind] = true
			u.check(
					unit.mesh != null
					and unit.material_override is ShaderMaterial
					and unit.get_node("Cue").stream != null,
					"responsive fixture " + unit.name
			)
		u.check(kinds.size() >= 13 and hall.units.size() >= 28, "yard coverage")
		_current_pass["units"] = [kinds.size(), hall.units.size()]
		var train: MeshInstance3D = map.get_node("RailSet/Coach")
		u.check(
				train.mesh != null and train.get_node("Mirror").mesh == train.mesh,
				"train and reflection"
		)
		u.check(map.has_node("GlassHall"), "glass hall")
	else:
		var passengers: MeshInstance3D = map.get_node("RailSet/Passengers")
		u.check(
				passengers.mesh != null and passengers.material_override is ShaderMaterial,
				"coach cast"
		)
		u.check(map.has_node("SteamVeil"), "steam controller")
		for key: String in ["Chamber", "Latch", "Kiln", "Platform", "UpperWheel", "LowerWheel"]:
			var part: MeshInstance3D = hall.get_node(key)
			u.check(
					part.mesh != null and part.material_override is ShaderMaterial,
					"foundry " + key
			)
	map.get_node("FieldSound").accent.connect(_sound_event)
	physics_frame.connect(_sample_pass)


func _sound_event(kind: StringName, _pitch: float, _at: Vector3) -> void:
	_current_pass.sound[kind] = int(_current_pass.sound.get(kind, 0)) + 1


func _sample_pass() -> void:
	_sample_ticks += 1
	if _sample_ticks % 4 != 0 or not is_instance_valid(level):
		return
	var music: AudioStreamPlayer = level.get_node("FieldScore")
	if music.playing and music.stream != null:
		_current_pass.music[music.stream.resource_path.get_file()] = true
	if paused or orders.active or not player.alive:
		return
	var state: Dictionary = game.hud.objective_screen_state()
	if state.has_target:
		_current_pass.marks += 1
		var target: Node3D = objective.target
		if is_instance_valid(target):
			_current_pass.targets[target.name] = true
		if not state.dir.is_finite() or not is_finite(state.distance):
			_current_pass.upright = false
	var kit: Node = player.weapons
	var id: StringName = kit.current.id
	var active: Node3D = player.view_model.weapon_model
	if not _garments.has(id) and is_instance_valid(active) and active.is_visible_in_tree():
		var hands: Node3D = player.view_model.hands
		var mount: Node = hands.find_child("GripR", true, false)
		if mount != null and mount == active.get_parent():
			_garments[id] = str(active.name)
			u.check(hands.find_child("GripL", true, false) != null, "left grip")
			u.check(hands.has_node("Model/Skeleton3D/Performance"), "arm motion")
			u.check(
					not active.find_children("*", "MeshInstance3D", true, false).is_empty(),
					"held prop"
			)
			if id == &"bolter":
				var wing: MeshInstance3D = active.get_node_or_null("Wing")
				u.check(wing != null and wing.mesh != null, "arm relief")
				var tip: Vector3 = player.view_model.muzzle_transform().origin
				u.check(player.camera.global_position.distance_to(tip) > 0.25, "effect anchor")
	if not _current_pass.field and game.touch.visible:
		_current_pass.field = true
		var pad: Control = game.touch
		u.check(player.field_mode and pad.field_mode and game.hud.field_mode, "field mode retained")
		u.check(
				not pad.button(&"block").visible and pad.button(&"dodge").visible,
				"dash without guard"
		)
		u.check(player.can_use_scope() == (id == &"rail"), "scope restricted to sniper")
	for foe: Node3D in get_nodes_in_group(&"enemy"):
		var kind: StringName = foe.get_meta(&"kind", &"")
		if not Pilot.SHELLS.has(kind) or not level.is_ancestor_of(foe):
			continue
		var shell: MeshInstance3D = foe.get_node_or_null(Pilot.SHELLS[kind])
		if shell == null or not shell.is_visible_in_tree() or shell.mesh == null:
			continue
		var parent: BoneAttachment3D = shell.get_parent() as BoneAttachment3D
		if parent == null or parent.bone_idx < 0:
			continue
		var motion: SkeletonModifier3D = foe.find_child("FieldMotion", true, false)
		if motion == null or not motion.active or not motion.rig_valid():
			continue
		var gesture: StringName = motion.gesture_state()
		var response: StringName = motion.reaction_state()
		if not _seen_actors.has(kind):
			_current_pass.gestures[kind] = {}
			_current_pass.responses[kind] = {}
			_current_pass.max_pose[kind] = 0.0
		_current_pass.gestures[kind][gesture] = true
		if response != &"":
			_current_pass.responses[kind][response] = true
		_current_pass.max_pose[kind] = maxf(_current_pass.max_pose[kind], motion.pose_strength())
		if _seen_actors.has(kind):
			continue
		u.check(motion.get_skeleton() != null, "animated skeleton " + String(kind))
		u.check(foe.find_child("FieldSignal", true, false) != null, "cue " + String(kind))
		u.check(shell.get_active_material(0) != null, "carapace material " + String(kind))
		_seen_actors[kind] = [parent.bone_idx, shell.mesh.get_surface_count(), foe.scene_file_path]


func _observe_cut() -> void:
	super._observe_cut()
	if orders.preparing or orders._beat == null or not orders._voice.playing:
		return
	var key: String = orders._beat.id
	if _voice_glyphs.has(key):
		return
	var label: Label = orders.get_node("HudLayer/Film/Caption/Line")
	var font: Font = label.get_theme_font("font")
	var missing: String = ""
	for ch: String in label.text:
		if ch.strip_edges() != "" and not font.has_char(ch.unicode_at(0)):
			missing += ch
	u.check(missing.is_empty(), "font " + key + " missing " + missing)
	_voice_glyphs[key] = label.text.length()


func _end_pass(section: String) -> void:
	physics_frame.disconnect(_sample_pass)
	var sound: Node = level.get_node("FieldSound")
	sound.accent.disconnect(_sound_event)
	u.check(_garments.has(&"bolter"), "live first-person model " + section)
	u.check(_current_pass.field, "visible action set " + section)
	u.check(_current_pass.upright and _current_pass.marks > 0, "finite markers " + section)
	u.check(not _current_pass.targets.is_empty(), "navigation " + section)
	u.check(not _current_pass.music.is_empty(), "soundtrack " + section)
	u.check(not _current_pass.sound.is_empty(), "effect cues " + section)
	u.check(_seen_actors.size() == Pilot.SHELLS.size(), "all armored actors " + section)
	for kind: StringName in _seen_actors:
		var poses: Dictionary = _current_pass.gestures[kind]
		u.check(poses.size() >= 2 and _current_pass.max_pose[kind] > 0.0, "moving " + String(kind))
	if section == "station":
		var touched: int = 0
		for piece: Node in level.get_node("ReactiveYard").units:
			touched += int(piece.entries > 0 or piece.strikes > 0)
		u.check(touched > 0, "yard responded to route")
		_current_pass["contacts"] = touched
	else:
		u.check(_current_pass.targets.has(&"Exit"), "final marker reaches the cabin")
