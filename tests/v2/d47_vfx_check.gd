extends SceneTree
## D-47-VFX check (docs/execution/D47-VFX.md). Mounts the real V2 mission, verifies that the
## GameStudio-authored post stack (ExecutionScreen / ShotPunch / OverclockScreen) is reused once,
## that the V2-only flash + parry glitch layers trigger and decay, that re-entry never stacks and
## that leaving V2 restores the shared modules and disconnects the bus. Presentation only: the
## check also asserts that health / armour / time scale do not move.
## Run rendered: engine-cli check run --project . --script res://tests/v2/d47_vfx_check.gd
## Prints D47_VFX_RESULT checks=N failures=M and saves three screenshots to $CHECK_OUT.

const Util = preload("res://tests/doom/check_util.gd")
const POST_SCENE := "res://effects/v2_post/V2PostFX.tscn"
const BRUTE := "res://game/v2/enemies/XenoBrute.tscn"
const HIT_INFO := "res://game/core/hit_info.gd"

var u: Util
var game: Node
var player: CharacterBody3D
var level: Node
var mission: Node
var enemies: Node
var bus: Node
var post: Node
var execution: Node
var punch: Node
var overclock: Node
var brute: Node3D
var shots: bool = true
var home := Vector3(30, 0.05, 40.5)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	shots = DisplayServer.get_name() != "headless"
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	level = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(4)
	player = game.get("player")
	mission = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	enemies = level.get_node("Enemies")
	for node: Node in enemies.get_children():
		node.queue_free()
	await u.frames(2)
	bus = root.get_node("/root/CombatEvents")
	brute = (load(BRUTE) as PackedScene).instantiate() as Node3D
	enemies.add_child(brute)
	# Presentation fixture only: the brute is an event target, never an attacker.
	brute.process_mode = Node.PROCESS_MODE_DISABLED
	brute.global_position = home + Vector3(0, 0, -4)
	var to_player := home - brute.global_position
	brute.rotation.y = atan2(-to_player.x, -to_player.z)
	# Let the intro's deferred prewarm / clear settle before driving presentation events.
	await u.frames(50)

	await _mount_checks()
	await _kill_vfx_check()
	await _streak_check()
	await _execution_check()
	await _parry_check()
	await _heavy_check()
	await _overclock_check()
	await _low_health_check()
	await _gameplay_check()
	await _reentry_check()
	await _perf_with_stack()
	await _cleanup_check()
	await _perf_after_stack()
	u.finish("D47_VFX_RESULT")


# ---------------------------------------------------------------- checks

func _mount_checks() -> void:
	u.check(ResourceLoader.exists(POST_SCENE), "V2PostFX scene exists under effects/v2_post/")
	var packed: Resource = load(POST_SCENE)
	u.check(packed is PackedScene, "V2PostFX.tscn loads as a PackedScene")
	post = game.get(&"_v2_post_fx") as Node
	if post == null:
		post = get_first_node_in_group(&"v2_post_fx") as Node
	u.check(post != null and is_instance_valid(post), "V2PostFX mounted by the V2 start_level branch")
	u.check(post != null and post.is_in_group(&"v2_post_fx"), "V2PostFX joins group v2_post_fx")
	u.check(post != null and bool(post.get(&"mounted")), "V2PostFX reports mounted")
	var group_count: int = get_nodes_in_group(&"v2_post_fx").size()
	u.check(group_count == 1, "exactly one V2 post stack in the tree (%d)" % group_count)
	u.check(post != null and int(post.call(&"bound_modules")) == 3, "binds all three shared modules")
	if post == null:
		return
	execution = post.get(&"execution") as Node
	punch = post.get(&"punch") as Node
	overclock = post.get(&"overclock") as Node
	u.check(execution != null and execution.name == &"ExecutionScreen", "execution module bound")
	u.check(punch != null and punch.name == &"ShotPunch", "punch module bound")
	u.check(overclock != null and overclock.name == &"OverclockScreen", "overclock module bound")
	# Reuse, not duplication: the persistent EffectsDirector already mounts each module once.
	u.check(_count_script("res://effects/screen/execution_screen.gd") == 1, "one ExecutionScreen only")
	u.check(_count_script("res://effects/screen/shot_punch.gd") == 1, "one ShotPunch only")
	u.check(_count_script("res://effects/overclock/overclock_screen.gd") == 1, "one OverclockScreen only")
	u.check(_count_script("res://effects/screen/damage_screen.gd") == 1, "DamageScreen kept, not duplicated")
	# Restrained defaults: no strong white-out, glitch <= 0.6 and short.
	var intensity: float = float(post.get(&"intensity"))
	u.check(intensity > 0.0 and intensity <= 1.0, "intensity in (0,1] (%.2f)" % intensity)
	u.check(float(post.get(&"execution_flash_peak")) <= 0.25, "execution flash restrained")
	u.check(float(post.get(&"heavy_flash_peak")) <= 0.25, "heavy flash restrained")
	u.check(float(post.get(&"parry_flash_peak")) <= 0.25, "parry flash restrained")
	var glitch_time: float = float(post.get(&"parry_glitch_time"))
	u.check(glitch_time >= 0.08 and glitch_time <= 0.12, "parry glitch lasts 0.08-0.12 s (%.3f)" % glitch_time)
	u.check(float(post.call(&"flash_level")) == 0.0, "no flash before the first event")
	u.check(float(post.call(&"glitch_level")) == 0.0, "no glitch before the first event")
	# Profile applied through existing exported / shader parameters.
	u.check(is_equal_approx(float(execution.get(&"duration")), 0.55), "execution grade duration = 0.55 s")
	var e_mat: Material = (execution.get_node(^"Effect") as ColorRect).material
	var shader: ShaderMaterial = e_mat as ShaderMaterial
	u.check(float(shader.get_shader_parameter(&"saturation_boost")) < 0.0, "execution grade desaturates")
	u.check(float(shader.get_shader_parameter(&"vignette_strength")) > 0.0, "execution grade adds a vignette")
	# D-48: persistent grade / grain / streak exports and the DamageScreen notch.
	u.check(post.get(&"damage") != null and (post.get(&"damage") as Node).name == &"DamageScreen", "DamageScreen bound for the hit/low-health notch")
	u.check(_count_script("res://effects/screen/damage_screen.gd") == 1, "DamageScreen still mounted once")
	u.check(bool(post.get(&"grade_enabled")), "persistent grade enabled by default")
	u.check(float(post.get(&"grade_amount")) > 0.0 and float(post.get(&"grade_amount")) <= 0.8, "grade amount restrained")
	u.check(float(post.get(&"grade_contrast")) > 0.0 and float(post.get(&"grade_contrast")) <= 0.6, "grade raises contrast slightly")
	u.check(float(post.get(&"grade_shadow_cool")) > 0.0 and float(post.get(&"grade_shadow_cool")) <= 1.0, "grade cools the shadow side")
	u.check(float(post.call(&"grade_level")) > 0.0, "grade is running before any event")
	var grade: ColorRect = post.get_node(^"GradeLayer/Grade") as ColorRect
	u.check(grade.visible, "grade layer visible")
	var grade_mat: ShaderMaterial = grade.material as ShaderMaterial
	u.check(is_equal_approx(float(grade_mat.get_shader_parameter(&"contrast_boost")), 0.24 * float(post.get(&"intensity"))), "grade uses the existing ExecutionScreen shader contrast param")
	var tint: Color = grade_mat.get_shader_parameter(&"tint")
	u.check(tint.r > tint.b, "grade tint is warm")
	u.check(float(post.call(&"grain_level")) == 0.0, "film grain idle")
	u.check(not (post.get_node(^"ScreenLayer/Grain") as TextureRect).visible, "grain layer hidden when idle")
	var d_mat: ShaderMaterial = (post.get(&"damage") as Node).get_node(^"Effect").material as ShaderMaterial
	u.check(is_equal_approx(float(d_mat.get_shader_parameter(&"max_alpha")), 0.64), "DamageScreen edge one notch stronger")
	u.check(float(post.get(&"kill_grain_peak")) <= 0.3, "kill grain restrained")
	u.check(float(post.get(&"kill_aberration_level")) <= 0.4, "kill aberration restrained")
	var thresholds: Array = post.get(&"streak_thresholds")
	u.check(thresholds.size() >= 2 and int(thresholds[0]) == 10 and int(thresholds[1]) == 20, "streak thresholds are 10 / 20")
	u.check(float(post.get(&"streak_pulse_level")) <= 0.5, "streak pulse restrained")
	u.check(int(post.call(&"streak_count")) == 0, "streak starts at zero")
	u.check(int(post.call(&"trigger_count", &"streak")) == 0, "no streak pulse before kills")


func _small_kill_info() -> Object:
	var info: Object = (load(HIT_INFO) as Script).new()
	info.set(&"target", null)
	info.set(&"damage", 5.0)
	info.set(&"tier", 1)
	info.set(&"weapon_id", &"glock17")
	info.set(&"killed", true)
	info.set(&"position", brute.global_position + Vector3.UP)
	return info


func _kill_vfx_check() -> void:
	await u.frames(10)
	post.call(&"reset_streak")
	var glitch_rect: ColorRect = post.get_node(^"ScreenLayer/ParryGlitch") as ColorRect
	var glitch_mat: ShaderMaterial = glitch_rect.material as ShaderMaterial
	var grain: TextureRect = post.get_node(^"ScreenLayer/Grain") as TextureRect
	bus.enemy_killed.emit(null, _small_kill_info())
	u.check(int(post.call(&"trigger_count", &"heavy")) == 0, "small kill is not a heavy punch")
	u.check(float(post.call(&"grain_level")) > 0.0, "kill adds film grain")
	u.check(grain.visible, "grain layer visible on kill")
	u.check(float(post.call(&"glitch_level")) > 0.0, "kill adds a slight chromatic split")
	var col: Color = glitch_mat.get_shader_parameter(&"color_a")
	u.check(col.r > col.b, "kill aberration palette is warm")
	u.check(float(glitch_mat.get_shader_parameter(&"aberration_px")) <= 6.0, "kill aberration restrained (<=6 px)")
	u.check(float(post.call(&"flash_level")) == 0.0, "grain + aberration add no flash")
	u.check(int(post.call(&"streak_count")) == 1, "kill counted once for the streak")
	await u.frames(25)
	u.check(float(post.call(&"grain_level")) == 0.0, "kill grain decayed")
	u.check(not grain.visible, "grain layer hidden after decay")
	u.check(float(post.call(&"glitch_level")) == 0.0, "kill aberration decayed")


func _streak_check() -> void:
	await u.frames(15)
	post.call(&"reset_streak")
	var before: int = int(post.call(&"trigger_count", &"streak"))
	for i: int in 9:
		bus.enemy_killed.emit(null, _small_kill_info())
	u.check(int(post.call(&"streak_count")) == 9, "streak counts every kill (9)")
	u.check(int(post.call(&"trigger_count", &"streak")) == before, "no pulse before 10")
	bus.enemy_killed.emit(null, _small_kill_info())
	u.check(int(post.call(&"streak_count")) == 10, "streak reaches 10")
	u.check(int(post.call(&"trigger_count", &"streak")) == before + 1, "10-kill streak fires one pulse")
	u.check(int(post.get(&"last_streak")) == 10, "last streak threshold recorded as 10")
	u.check(float(post.call(&"glitch_level")) > 0.0, "streak pulse uses the glitch layer")
	u.check(float(post.call(&"glitch_level")) <= 0.5, "streak pulse stays under half strength")
	u.check(float(post.call(&"flash_level")) == 0.0, "streak pulse adds no flash")
	var mat: ShaderMaterial = (post.get_node(^"ScreenLayer/ParryGlitch") as ColorRect).material as ShaderMaterial
	u.check(float(mat.get_shader_parameter(&"edge_width")) <= 0.25, "streak pulse is edge-only (narrow band)")
	await u.frames(15)
	u.check(float(post.call(&"glitch_level")) == 0.0, "streak pulse decays")
	for i: int in 9:
		bus.enemy_killed.emit(null, _small_kill_info())
	u.check(int(post.call(&"streak_count")) == 19, "streak continues after 10")
	u.check(int(post.call(&"trigger_count", &"streak")) == before + 1, "no extra pulse at 19")
	bus.enemy_killed.emit(null, _small_kill_info())
	u.check(int(post.call(&"streak_count")) == 20, "streak reaches 20")
	u.check(int(post.call(&"trigger_count", &"streak")) == before + 2, "20-kill streak fires the second pulse")
	u.check(int(post.get(&"last_streak")) == 20, "last streak threshold recorded as 20")
	if shots:
		var path := await u.screenshot("d48_vfx_streak")
		u.data["shot_streak"] = path
	await u.frames(20)
	u.check(float(post.call(&"glitch_level")) == 0.0, "second streak pulse decays")
	u.check(get_nodes_in_group(&"v2_post_fx").size() == 1, "streak never spawns a second stack")
	bus.player_died.emit(&"check")
	u.check(int(post.call(&"streak_count")) == 0, "player death resets the presentation streak")
	u.check(int(post.get(&"last_streak")) == 0, "streak thresholds clear on death")


func _execution_check() -> void:
	var health_before := float(player.get(&"health"))
	var armor_before := float(player.get(&"armor"))
	bus.execution_started.emit(brute)
	u.check(int(post.call(&"trigger_count", &"execution")) == 1, "execution_started handled once")
	u.check(float(post.call(&"flash_level")) > 0.0, "execution triggers the short white flash")
	var flash: ColorRect = post.get_node(^"ScreenLayer/Flash") as ColorRect
	u.check(flash.visible, "flash layer visible")
	u.check(flash.color.r >= flash.color.b, "execution flash is warm white")
	await u.frames(2)
	var e_rect: ColorRect = execution.get_node(^"Effect") as ColorRect
	var director: Node = game.get_node_or_null(^"EffectsDirector")
	u.check(float(execution.get(&"_t")) < float(execution.get(&"duration")), "shared ExecutionScreen grade is playing")
	u.check(float((e_rect.material as ShaderMaterial).get_shader_parameter(&"amount")) > 0.0, "grade amount > 0")
	if shots:
		var path := await u.screenshot("d47_vfx_execution")
		u.data["shot_execution"] = path
	await u.frames(40)
	u.check(float(post.call(&"flash_level")) == 0.0, "execution flash decayed")
	u.check(not e_rect.visible, "execution grade ended after its duration")
	u.check(float(player.get(&"health")) == health_before, "execution presentation did not touch health")
	u.check(float(player.get(&"armor")) == armor_before, "execution presentation did not touch armour")


func _parry_check() -> void:
	bus.enemy_cue.emit(brute, &"parried")
	u.check(int(post.call(&"trigger_count", &"parry")) == 1, "parried cue handled once")
	u.check(float(post.call(&"glitch_level")) > 0.0, "parry starts the screen glitch")
	var glitch_rect: ColorRect = post.get_node(^"ScreenLayer/ParryGlitch") as ColorRect
	u.check(glitch_rect.visible, "parry glitch layer visible")
	var flash: ColorRect = post.get_node(^"ScreenLayer/Flash") as ColorRect
	u.check(flash.visible and flash.color.b > flash.color.r, "parry flash is cold (blue)")
	if shots:
		var path := await u.screenshot("d47_vfx_parry")
		u.data["shot_parry"] = path
	await u.frames(12)
	u.check(float(post.call(&"glitch_level")) == 0.0, "parry glitch ends inside 0.12 s")
	u.check(not glitch_rect.visible, "parry glitch layer hidden after decay")
	# A second cue may restart it but must not add a second layer.
	bus.enemy_cue.emit(brute, &"parried")
	u.check(int(post.call(&"trigger_count", &"parry")) == 2, "a second parry is handled")
	u.check(get_nodes_in_group(&"v2_post_fx").size() == 1, "parry never spawns a second stack")
	await u.frames(12)


func _heavy_check() -> void:
	var info: Object = (load(HIT_INFO) as Script).new()
	info.set(&"target", brute)
	info.set(&"damage", 80.0)
	info.set(&"tier", 3)
	info.set(&"weapon_id", &"mp133")
	info.set(&"killed", true)
	info.set(&"position", brute.global_position + Vector3.UP)
	bus.enemy_killed.emit(brute, info)
	u.check(int(post.call(&"trigger_count", &"heavy")) == 1, "elite / heavy kill punches once")
	u.check(float(post.call(&"flash_level")) > 0.0, "heavy kill adds a short flash")
	var flash: ColorRect = post.get_node(^"ScreenLayer/Flash") as ColorRect
	u.check(flash.visible and flash.color.r > flash.color.b * 2.0, "heavy flash is red")
	u.check(float(punch.call(&"flash_level")) > 0.0, "shared ShotPunch adds its short white flash")
	if shots:
		var path := await u.screenshot("d47_vfx_heavy")
		u.data["shot_heavy"] = path
	# Refractory: no second stack/punch from an immediate duplicate kill event.
	bus.enemy_killed.emit(brute, info)
	u.check(int(post.call(&"trigger_count", &"heavy")) == 1, "heavy kill refractory prevents double punch")
	await u.frames(30)
	u.check(float(post.call(&"flash_level")) == 0.0, "heavy flash decayed")
	u.check(float(punch.call(&"flash_level")) == 0.0, "ShotPunch flash decayed")


func _overclock_check() -> void:
	player.zeal_active_changed.emit(true)
	await u.frames(3)
	u.check(int(post.call(&"trigger_count", &"zeal")) == 1, "zeal change forwarded once")
	u.check(bool(overclock.get(&"active")), "zeal drives the OverclockScreen edge pulse")
	var oc_rect: ColorRect = overclock.get_node(^"Effect") as ColorRect
	u.check(oc_rect.visible, "overclock edge layer visible during zeal")
	player.zeal_active_changed.emit(false)
	await u.frames(30)
	u.check(not bool(overclock.get(&"active")), "zeal end stops the edge pulse")
	# Overclock events still reach the one shared module (no duplicate handler).
	bus.overclock_started.emit()
	await u.frames(2)
	u.check(int(post.call(&"trigger_count", &"overclock")) == 1, "overclock_started seen once")
	u.check(bool(overclock.get(&"active")), "overclock module still starts")
	bus.overclock_ended.emit()
	await u.frames(30)
	u.check(not bool(overclock.get(&"active")), "overclock module still stops")


func _low_health_check() -> void:
	await u.frames(30)
	var health_saved: float = float(player.get(&"health"))
	var grade_before: float = float(post.call(&"grade_level"))
	bus.player_damaged.emit(10.0, Vector3.FORWARD, &"check")
	u.check(int(post.call(&"trigger_count", &"player_damaged")) == 1, "player damage observed once (read only)")
	await u.frames(2)
	u.check(float(post.call(&"grade_level")) > grade_before, "hit adds a short grade notch")
	u.check(float(post.call(&"glitch_level")) == 0.0, "hit adds no chromatic split")
	await u.frames(20)
	u.check(absf(float(post.call(&"grade_level")) - grade_before) < 0.01, "hit grade decays back")
	player.set(&"health", 5.0)
	await u.frames(3)
	u.check(float(post.get(&"low_health_factor")) > 0.5, "low health raises the grade factor")
	u.check(float(post.call(&"grade_level")) > grade_before, "low health adds edge desaturation/vignette")
	u.check(float(post.call(&"grade_vignette_level")) > float(post.get(&"grade_vignette")), "low-health vignette is one notch stronger")
	var mat: ShaderMaterial = (post.get_node(^"GradeLayer/Grade") as ColorRect).material as ShaderMaterial
	u.check(float(mat.get_shader_parameter(&"saturation_boost")) < float(post.get(&"grade_saturation")), "low health desaturates the edges")
	if shots:
		var path := await u.screenshot("d48_vfx_grade")
		u.data["shot_grade"] = path
	player.set(&"health", health_saved)
	await u.frames(30)
	u.check(float(post.get(&"low_health_factor")) == 0.0, "low-health factor clears on heal")
	u.check(absf(float(post.call(&"grade_level")) - grade_before) < 0.01, "grade returns to baseline")
	u.check(float(player.get(&"health")) == health_saved, "check restored the player health")


func _gameplay_check() -> void:
	u.check(is_equal_approx(Engine.time_scale, 1.0), "post stack leaves time scale at 1.0")
	u.check(float(player.get(&"health")) > 0.0, "player alive after presentation events")
	u.check(not bool(player.get(&"locked")), "player not locked by the post stack")
	u.check(player.is_inside_tree(), "player still in the tree")
	u.check(not bool(player.get(&"defence_slowmo_active")), "no defence slow motion left running")


func _reentry_check() -> void:
	var old_post: Node = post
	var old_connections: int = _connections_to(&"execution_started", old_post)
	u.check(old_connections == 1, "one bus connection for the mounted stack")
	game.call(&"start_level", load(String(game.get(&"v2_level_path"))) as PackedScene)
	await u.frames(20)
	u.check(not is_instance_valid(old_post), "old V2 post stack freed on level re-entry")
	post = game.get(&"_v2_post_fx") as Node
	u.check(post != null and is_instance_valid(post), "re-entry mounts a fresh V2 post stack")
	u.check(get_nodes_in_group(&"v2_post_fx").size() == 1, "re-entry leaves exactly one stack")
	u.check(post != null and int(post.call(&"bound_modules")) == 3, "fresh stack binds the same modules")
	u.check(_count_script("res://effects/screen/execution_screen.gd") == 1, "re-entry does not duplicate ExecutionScreen")
	u.check(_count_script("res://effects/screen/shot_punch.gd") == 1, "re-entry does not duplicate ShotPunch")
	u.check(_connections_to(&"execution_started", post) == 1, "fresh stack has exactly one bus connection")
	u.check(_connections_to(&"enemy_cue", post) == 1, "fresh stack has one parry connection")
	u.check(_connections_to(&"enemy_killed", post) == 1, "fresh stack has one heavy-kill connection")
	u.check(_connections_to(&"player_damaged", post) == 1, "fresh stack has one damage-grade connection")
	u.check(float(post.call(&"grade_level")) > 0.0, "fresh stack resumes the persistent grade")
	u.check((post.get_node(^"GradeLayer/Grade") as ColorRect).visible, "fresh grade layer visible")


func _cleanup_check() -> void:
	var live: Node = post
	# Tear the stack's connections/profile down first, while the node is still alive, so the bus and
	# profile assertions are not vacuous.
	live.call(&"_teardown")
	await u.frames(2)
	u.check(_connections_to(&"execution_started", live) == 0, "bus connections removed on exit")
	u.check(_connections_to(&"enemy_cue", live) == 0, "parry bus connection removed on exit")
	u.check(_connections_to(&"enemy_killed", live) == 0, "heavy bus connection removed on exit")
	u.check(_connections_to(&"player_damaged", live) == 0, "damage bus connection removed on exit")
	u.check(not bool(live.get(&"mounted")), "stack reports unmounted")
	var grade_rect: ColorRect = live.get_node(^"GradeLayer/Grade") as ColorRect
	u.check(not grade_rect.visible, "grade hidden on exit")
	u.check(not (live.get_node(^"ScreenLayer/Grain") as TextureRect).visible, "grain hidden on exit")
	# Shared modules restored to their scene values for classic chapters.
	u.check(is_equal_approx(float(execution.get(&"duration")), 0.6), "execution duration restored (0.6)")
	u.check(is_equal_approx(float(punch.get(&"big_flash")), 0.85), "ShotPunch big_flash restored (0.85)")
	u.check(is_equal_approx(float(overclock.get(&"flash_peak")), 0.85), "OverclockScreen flash_peak restored (0.85)")
	var e_mat: ShaderMaterial = (execution.get_node(^"Effect") as ColorRect).material as ShaderMaterial
	u.check(is_equal_approx(float(e_mat.get_shader_parameter(&"vignette_strength")), 0.75), "vignette param restored (0.75)")
	var live_damage: Node = live.get(&"damage") as Node
	var d_mat: ShaderMaterial = (live_damage.get_node(^"Effect") as ColorRect).material as ShaderMaterial
	u.check(is_equal_approx(float(d_mat.get_shader_parameter(&"max_alpha")), 0.6), "DamageScreen max_alpha restored (0.6)")
	u.check(is_equal_approx(float(d_mat.get_shader_parameter(&"edge_width")), 0.2), "DamageScreen edge_width restored (0.2)")
	game.call(&"_unmount_v2_post_fx")
	await u.frames(4)
	u.check(not is_instance_valid(live), "unmount frees the V2 post stack")
	u.check(game.get(&"_v2_post_fx") == null, "GameRoot forgot the freed stack")
	u.check(get_nodes_in_group(&"v2_post_fx").is_empty(), "v2_post_fx group empty after exit")


func _perf_with_stack() -> void:
	# Rendered frame time with the stack mounted; the after sample follows _cleanup_check().
	u.data["frame_ms_with_stack"] = await _avg_frame_ms(60)
	# D-49-PERF sampling: isolate the persistent grade with alternating on/off windows and take
	# the median delta. A single before/after pair drifts with background load (the D48 release
	# measured 0.67 ms for a ~0.2 ms layer); alternating windows cancel that drift. The 0.3 ms
	# assertion itself is unchanged.
	var on_ms: float = 0.0
	var off_ms: float = 0.0
	var deltas: Array[float] = []
	for round: int in 8:
		on_ms = await _avg_frame_ms(24)
		post.set(&"grade_enabled", false)
		await u.frames(3)
		off_ms = await _avg_frame_ms(24)
		post.set(&"grade_enabled", true)
		await u.frames(3)
		deltas.append(on_ms - off_ms)
	var sorted: Array[float] = deltas.duplicate()
	sorted.sort()
	var grade_ms: float = sorted[sorted.size() / 2]
	u.data["frame_ms_grade_on"] = on_ms
	u.data["frame_ms_grade_off"] = off_ms
	u.data["grade_layer_samples_ms"] = deltas
	u.data["grade_layer_ms"] = grade_ms
	u.check(grade_ms < 0.3, "new persistent grade layer costs < 0.3 ms (%.2f ms)" % grade_ms)


func _perf_after_stack() -> void:
	var with_stack: float = float(u.data.get("frame_ms_with_stack", 0.0))
	var after: float = await _avg_frame_ms(60)
	u.data["frame_ms_after"] = after
	u.check(after - with_stack < 2.5, "frame time not measurably worse (%.2f -> %.2f ms)" % [with_stack, after])


# ---------------------------------------------------------------- helpers

func _avg_frame_ms(frames: int) -> float:
	var t0: int = Time.get_ticks_usec()
	await u.frames(frames)
	return float(Time.get_ticks_usec() - t0) / float(maxi(frames, 1)) / 1000.0


func _count_script(path: String) -> int:
	var n: int = 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node.get_script() != null and (node.get_script() as Script).resource_path == path:
			n += 1
		for child: Node in node.get_children():
			stack.append(child)
	return n


func _connections_to(signal_name: StringName, target: Object) -> int:
	if target == null or not is_instance_valid(target):
		return 0
	var n: int = 0
	for conn: Dictionary in bus.get_signal_connection_list(signal_name):
		var callable: Callable = conn["callable"]
		if callable.is_valid() and callable.get_object() == target:
			n += 1
	return n
