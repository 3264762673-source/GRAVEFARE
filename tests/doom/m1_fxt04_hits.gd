extends SceneTree
## FXT-04 real-game review: hit starburst readability at 4-12 m, chapter-2 contour on the amber
## background, and the peak budget between the screen white flash and the gore energy flash.
## Captures wall frames right after each hit (the star lives two rendered frames) through the
## normal game camera with the new HUD, chapter 1 and chapter 2, plus an overclock laser-axe kill.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_fxt04_hits.gd --label FXT-04
## Optional "-- baseline" restores the FXT-01 star look at runtime (no file changes) so the same
## camera setup yields before/after captures for docs/execution/FXT-04/.

const Util = preload("res://tests/doom/check_util.gd")

var gore: Node = null
var punch: Node = null
var overclock: Node = null
var _shots: Array = []
var _kills_t5: int = 0
var _baseline: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	_baseline = "baseline" in OS.get_cmdline_user_args()
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	_bind_layers(game)
	if _baseline:
		_apply_baseline()
	var tag_prefix: String = "base_" if _baseline else "after_"
	root.get_node("CombatEvents").hit_landed.connect(func(info: Object) -> void:
		if bool(info.get("killed")) and int(info.get("tier")) >= 4:
			_kills_t5 += 1)
	u.check(gore != null and punch != null and overclock != null,
			"gore, shot-punch and overclock layers are in the real game tree")
	if gore == null or punch == null or overclock == null:
		u.finish("M1_FXT04_HITS_RESULT")
		return

	# ---------------------------------------------------------------- chapter 1, 3 m and 8 m hits
	await _clear_enemies(u, game)
	var base: float = float(gore.get("hit_star_size"))
	var close_scale: float = await _hit_and_measure(u, game, player, intent, 3.0, tag_prefix + "c1_3m")
	var far_scale: float = await _hit_and_measure(u, game, player, intent, 8.0, tag_prefix + "c1_8m")
	u.data["c1_star_scale_close"] = close_scale
	u.data["c1_star_scale_8m"] = far_scale
	u.check(close_scale > 0.0 and far_scale > 0.0, "a hit starburst appeared at both 3 m and 8 m")
	u.check(close_scale <= base * 1.12, "a 3 m hit keeps the baseline star size")
	if _baseline:
		u.check(far_scale <= base * 1.12, "baseline: an 8 m hit is no larger than a 3 m hit")
	else:
		u.check(far_scale >= base * 1.25, "an 8 m hit grows the star (distance compensation)")
		u.check(far_scale <= base * 1.8 * 1.1, "the distance compensation stays within the reviewed cap")

	# ---------------------------------------------------------------- chapter 2, 8-12 m hit
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(40)
	player = game.get("player")
	player.call(&"set_input_owner", &"script")
	intent = player.get("intent")
	player.set("health", 100.0)
	_bind_layers(game)
	if _baseline:
		_apply_baseline()
	await _clear_enemies(u, game)
	var c2_scale: float = await _hit_and_measure(u, game, player, intent, 10.5, tag_prefix + "c2_10m5")
	u.data["c2_star_scale_10m5"] = c2_scale
	var c2_peak: Dictionary = _peak_of(u.data.get("shots_" + tag_prefix + "c2_10m5", []))
	u.data["c2_star_peak"] = c2_peak
	var outline_color: Color = c2_peak.get("outline_color", Color.WHITE) as Color
	u.data["c2_star_outline_luminance"] = outline_color.get_luminance()
	if _baseline:
		u.check(float(c2_peak.get("outline_share", 0.0)) <= 0.0,
				"baseline: the chapter-2 star has no contour or accent pixels")
	else:
		u.check(c2_scale >= base * 1.4, "the 10.5 m chapter-2 star uses the distance compensation")
		u.check(float(c2_peak.get("outline_share", 0.0)) >= 0.1
				and outline_color.get_luminance() < 0.25,
				"chapter-2 hit stars carry a dark outer contour for background separation")
		u.check(float(c2_peak.get("accent_share", 0.0)) >= 0.05,
				"chapter-2 hit stars carry phosphor accent pixels")

	# ---------------------------------------------------------------- overclock: white flash vs star
	player.set("overclock", (player.get("balance") as Object).get("overclock_max"))
	var started: bool = bool(player.call(&"start_overclock"))
	u.check(started, "overclock starts with a full gauge")
	await u.frames(1)
	u.data["punch_flash_at_overclock_start"] = float(punch.call(&"flash_level"))
	u.check(float(punch.call(&"flash_level")) <= 0.01,
			"ShotPunch does not add a second full-screen white on overclock start")
	u.data["overclock_flash_at_start"] = float(overclock.call(&"flash_level"))
	u.check(float(overclock.call(&"flash_level")) > 0.3, "the overclock start flash is running")

	# Two enemies in laser-axe reach: one swing kills both (T5) and the white flash starts with it.
	var level: Node3D = game.get("level")
	var dir: Vector3 = _clear_dir(player, 3.0)
	u.check(dir != Vector3.ZERO, "found a clear 3 m direction for the melee peak")
	var enemies: Array = level.call(&"members", &"enemy")
	var placed: Array = []
	for i in mini(2, enemies.size()):
		var e: Node3D = enemies[i]
		e.set("target", null)
		var side: float = -0.6 + 1.2 * float(i)
		e.global_position = player.global_position + dir * 2.2 + Vector3(dir.z, 0, -dir.x) * side
		placed.append(e)
	await u.frames(3)
	await u.frames(2)
	var weapons: Node = player.get("weapons")
	var melee: Object = weapons.call(&"weapon_in_slot", 1)
	u.check(melee != null and String((melee as Object).get("id")) == "laser_axe",
			"overclock slot 1 is the laser axe")
	player.set("health", 100.0)
	var flashes_before: int = int(punch.get("flashes"))
	weapons.call(&"start_swing", melee)
	var peak: Dictionary = {}
	var splash_seen: int = 0
	var splash_hits_badge: bool = false
	var splash_hits_crosshair: bool = false
	# The laser axe connects at hit_time 0.28 s (about 17 rendered frames at 60 fps).
	for i in 26:
		var shot: String = await u.screenshot("c2_oc_peak_%02d" % i)
		var frame: Dictionary = _frame_state()
		frame["shot"] = shot
		frame["flash"] = float(punch.call(&"flash_level"))
		frame["oc_flash"] = float(overclock.call(&"flash_level"))
		var splash: Dictionary = _splash_state(gore)
		splash_seen = maxi(splash_seen, int(splash.get("active", 0)))
		splash_hits_badge = splash_hits_badge or bool(splash.get("badge", false))
		splash_hits_crosshair = splash_hits_crosshair or bool(splash.get("centre", false))
		frame["splash"] = splash
		if peak.is_empty() and float(frame["star_energy"]) > 0.0:
			peak = frame.duplicate()
		_shots.append(frame)
		await process_frame
	u.data["c2_overclock_peak"] = peak
	u.check(not peak.is_empty(), "the overclock laser-axe kill played a gore energy flash")
	u.data["t5_kills_in_swing"] = _kills_t5
	u.data["flash_count_delta"] = int(punch.get("flashes")) - flashes_before
	u.check(_kills_t5 >= 2, "one overclock laser-axe swing killed two enemies (continuous kills)")
	u.check(int(punch.get("flashes")) - flashes_before == 1,
			"two kills in one frame still produce exactly one full-screen white flash")
	var flash_at_peak: float = float(peak.get("flash", 0.0))
	var energy_at_peak: float = float(peak.get("star_energy", 0.0))
	u.data["peak_flash"] = flash_at_peak
	u.data["peak_star_energy"] = energy_at_peak
	u.check(flash_at_peak > 0.05, "the screen white flash is running at the kill peak")
	if _baseline:
		u.check(energy_at_peak >= 2.7 * 0.72,
				"baseline: the gore flash runs at full energy during the screen flash")
	else:
		u.check(energy_at_peak <= 2.8 * lerpf(1.0, 0.45, flash_at_peak) + 0.05,
				"the gore flash dims while the screen flash is up (no double full peak)")
	var hud: Node = game.get_node("HudLayer/Hud")
	u.check(hud != null and (hud as CanvasItem).is_visible_in_tree(),
			"the HUD stays visible at the peak")
	u.data["hud_readable"] = _hud_state(game)
	u.check(bool(u.data["hud_readable"]["portrait"]), "the portrait is drawn at the peak")
	u.data["close_kill_splash"] = {
		"max_sprites": splash_seen, "hits_badge": splash_hits_badge,
		"hits_crosshair": splash_hits_crosshair,
	}
	u.check(splash_seen > 0, "a 2.2 m kill plays the close-kill screen splash")
	u.check(not splash_hits_badge and not splash_hits_crosshair,
			"the close-kill splash keeps the bottom badge and the crosshair clear")

	# Recovery frame after the peak.
	for i in 20:
		await process_frame
	var recovery: String = await u.screenshot("c2_oc_recovery")
	u.data["c2_overclock_recovery"] = {"shot": recovery, "flash": float(punch.call(&"flash_level"))}
	u.check(float(punch.call(&"flash_level")) <= 0.01, "the screen flash has ended on the recovery frame")

	u.data["shots"] = _shots
	u.finish("M1_FXT04_HITS_RESULT")


func _bind_layers(game: Node) -> void:
	gore = game.find_child("Gore", true, false)
	punch = game.find_child("ShotPunch", true, false)
	overclock = game.find_child("OverclockScreen", true, false)


## Runtime-only FXT-01 look: no distance compensation, no chapter-2 contour, no peak budget and
## the pre-FXT-04 chapter-2 star colours. Files stay untouched; the check process is separate.
func _apply_baseline() -> void:
	gore.set("star_distance_scale", 1.0)
	gore.set("star_inner_far", 0.3)
	gore.set("star_core_shrink_far", 0.0)
	gore.set("kill_flash_near_size_floor", 1.0)
	gore.set("flash_star_energy_floor", 1.0)
	gore.set("flash_star_size_floor", 1.0)
	var palettes: Array = gore.get("chapter_palettes")
	if palettes.size() < 2:
		return
	var c2: Object = palettes[1]
	c2.set("star_mid", Color(1.0, 0.8, 0.45))
	c2.set("star_edge", Color(1.0, 0.42, 0.04))
	c2.set("star_outline_share", 0.0)
	c2.set("star_accent_share", 0.0)
	c2.set("star_energy_scale", 1.0)
	c2.set("flash_mid", Color(1.0, 0.78, 0.3))
	c2.set("flash_edge", Color(0.45, 0.95, 0.2))
	c2.set("flash_outline_share", 0.0)
	c2.set("flash_accent_share", 0.0)
	c2.set("flash_energy_scale", 1.0)


func _clear_enemies(u: Util, game: Node) -> void:
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).global_position = Vector3(300, 0, 300)
		e.set("target", null)
	await u.frames(2)


## Places one enemy at `dist` metres along a clear direction, fires one Glock shot and captures the
## frames around the hit. Returns the largest visible star scale.
func _hit_and_measure(u: Util, game: Node, player: Node3D, intent: Object, dist: float,
		tag: String) -> float:
	var level: Node3D = game.get("level")
	var dir: Vector3 = _clear_dir(player, dist)
	u.check(dir != Vector3.ZERO, "found a clear %.1f m shot direction (%s)" % [dist, tag])
	if dir == Vector3.ZERO:
		return 0.0
	var enemies: Array = level.call(&"members", &"enemy")
	var target: Node3D = enemies[0]
	target.set("target", null)
	target.global_position = player.global_position + dir * dist
	target.rotation.y = atan2(-dir.x, -dir.z)
	player.set("health", 100.0)
	await u.frames(4)
	var eye: Vector3 = player.call(&"eye_position")
	var to: Vector3 = target.global_position + Vector3(0, 1.2, 0) - eye
	var pitch: float = atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	await u.frames(2)
	intent.set(&"fire_pressed", true)
	var best: float = 0.0
	var frames: Array = []
	for i in 5:
		var shot: String = await u.screenshot("%s_f%02d" % [tag, i])
		var state: Dictionary = _frame_state()
		state["shot"] = shot
		state["flash"] = float(punch.call(&"flash_level")) if punch != null else 0.0
		best = maxf(best, float(state["star_scale"]))
		frames.append(state)
		await process_frame
	intent.set(&"fire_pressed", false)
	u.data["shots_" + tag] = frames
	await u.frames(4)
	return best


## Frontmost visible hit star of the gore pool.
func _visible_star() -> Node3D:
	if gore == null:
		return null
	var root: Node = gore.find_child("Stars", true, false)
	if root == null:
		return null
	for child: Node in root.get_children():
		if (child as Node3D).visible:
			return child as Node3D
	return null


func _frame_state() -> Dictionary:
	var star: Node3D = _visible_star()
	if star == null:
		return {"star_scale": 0.0, "star_energy": 0.0, "points": 0.0,
				"outline_share": 0.0, "accent_share": 0.0, "outline_color": Color.WHITE}
	var mat: ShaderMaterial = star.material_override as ShaderMaterial
	return {
		"star_scale": star.scale.x,
		"star_energy": float(mat.get_shader_parameter(&"energy")),
		"points": float(mat.get_shader_parameter(&"points")),
		"outline_share": float(mat.get_shader_parameter(&"outline_share")),
		"accent_share": float(mat.get_shader_parameter(&"accent_share")),
		"outline_color": mat.get_shader_parameter(&"color_outline") as Color,
	}


func _peak_of(frames: Array) -> Dictionary:
	var best: Dictionary = {}
	for f: Dictionary in frames:
		if float(f.get("star_scale", 0.0)) > float(best.get("star_scale", 0.0)):
			best = f
	return best


func _hud_state(game: Node) -> Dictionary:
	var hud: Node = game.get_node("HudLayer/Hud")
	var portrait: CanvasItem = hud.find_child("BarPortraitImage", true, false) as CanvasItem
	if portrait == null:
		portrait = hud.find_child("PortraitImage", true, false) as CanvasItem
	var crosshair: CanvasItem = hud.find_child("Crosshair", true, false) as CanvasItem
	return {
		"hud_visible": (hud as CanvasItem).is_visible_in_tree(),
		"portrait": portrait != null and portrait.is_visible_in_tree(),
		"crosshair": crosshair != null and crosshair.is_visible_in_tree(),
	}


## Where the close-kill splash sprites are: count, and whether any covers the bottom-centre
## badge or the screen centre (crosshair). Uses the sprites' screen-space rects.
func _splash_state(gore_node: Node) -> Dictionary:
	var splash: Node = gore_node.get_node_or_null(^"ScreenSplash")
	if splash == null:
		return {"active": 0}
	var view: Vector2 = (splash as CanvasLayer).get_viewport().get_visible_rect().size
	var badge := Rect2(Vector2(view.x * 0.5 - 90.0, view.y - 210.0), Vector2(180.0, 210.0))
	var centre := Vector2(view.x * 0.5, view.y * 0.5)
	var active: int = 0
	var hits_badge: bool = false
	var hits_centre: bool = false
	for child: Node in splash.get_children():
		var rect: Control = child as Control
		if rect == null or not rect.visible:
			continue
		active += 1
		var r: Rect2 = rect.get_global_rect()
		if r.intersects(badge, true):
			hits_badge = true
		if r.has_point(centre):
			hits_centre = true
	return {"active": active, "badge": hits_badge, "centre": hits_centre}


## First yaw (starting from the player's facing) with no world geometry along `dist` metres.
func _clear_dir(player: Node3D, dist: float) -> Vector3:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var eye: Vector3 = player.call(&"eye_position")
	for i in 24:
		var yaw: float = player.rotation.y + TAU * float(i) / 24.0
		var dir := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				eye, eye + dir * (dist + 0.6), 1)
		if space.intersect_ray(query).is_empty():
			player.rotation.y = yaw
			return dir
	return Vector3.ZERO
