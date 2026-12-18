extends SceneTree
## D40-GFX graphics tiers (docs/execution/D40-GFX.md; graphics-quality.md), rendered, from the real
## entry scene. Fixed views in M1 (hall) and M4 (foundry) with enemies removed and the mission
## stopped.
## High tier proof (environment independent, same run): with game time frozen (time_scale 0: shader
## TIME, particles, animation and physics stop; particles restarted with a fixed seed and a fixed
## preprocess), each view is captured (a) at high before the tier code touched it -- for M1 before
## GraphicsQuality.apply() ever ran in the process (the startup apply is held by a test gate), for
## the M4 views a level loaded at high whose lights / particles / viewport still equal the
## authored values -- then (b) after apply(high) and (c) after medium -> low -> high. a, b and c
## must be pixel-identical; a repeat of (a) proves the freeze, and low must differ from (a) so the
## comparison is not blind.
## The committed baselines (docs/execution/D40-GFX/baseline, made on the pre-change build) are an
## optional same-checkout comparison only: reported in result.json and the log, never failing,
## because imported textures (S3TC encodes in .godot/imported) differ between checkouts.
## Medium and low cut directional shadow distance, non-key shadows, MSAA, render scale and
## decorative particle amounts (level-authored particles only) while telegraph glows, markers and
## the HUD stay; draw calls / primitives / objects per tier; automatic down-tiering with simulated
## over-budget frames.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_gfx_check.gd --label D40-GFX
##   -- --baseline   writes the optional baselines (run once on the pre-change build)
## Prints V2_GFX_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const M1_PATH := "res://game/v2/level/V2Hall.tscn"
const M4_PATH := "res://game/v2/foundry/V2Foundry.tscn"
const BASE_DIR := "res://docs/execution/D40-GFX/baseline"
## Fixed views: [level, name, camera position, look-at point].
const VIEWS: Array = [
	[M1_PATH, "m1", Vector3(28.5, 1.65, 43.5), Vector3(28.5, 1.4, 20.0)],
	[M4_PATH, "m4", Vector3(46.5, 1.65, 70.5), Vector3(46.5, 1.5, 50.0)],
	[M4_PATH, "m4_vent", Vector3(40.5, 2.2, 67.0), Vector3(33.5, 1.6, 72.0)],
]
## Test gate: the game's GraphicsQuality node gets this subclass before its _ready, so apply()
## calls (GameRoot applies the saved setting at startup) are held until the check releases it.
const GATE_SOURCE := """extends "res://game/hud/graphics_quality.gd"
var released: bool = false
var held_calls: Array = []
var apply_calls: int = 0


func apply(new_setting: StringName) -> StringName:
	if not released:
		held_calls.append(new_setting)
		return tier
	apply_calls += 1
	return super.apply(new_setting)
"""

var u: Util
var game: Node
var gfx: Node
var baseline_mode: bool = false
var info_rows: Array = []
var _last_info: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	baseline_mode = OS.get_cmdline_user_args().has("--baseline")
	if not baseline_mode:
		node_added.connect(_gate_graphics)
	await u.enter_main(false)
	game = u.game_root()
	gfx = game.get_node("GraphicsQuality")
	if baseline_mode:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BASE_DIR))
	else:
		u.check(gfx.get("released") == false, "test gate installed on GraphicsQuality")
	# Phase 1: the baseline frame sequence (fresh entries in the order the baselines were made;
	# the startup apply is held, which renders as high: m1 matched its baseline at 0 px).
	for view: Array in VIEWS:
		if game.get("level") == null or String(game.get("level_path")) != String(view[0]):
			await _enter(view[0])
		var img := await _capture(view)
		var base_path := ProjectSettings.globalize_path(BASE_DIR.path_join("%s_high.png" % view[1]))
		if baseline_mode:
			img.save_png(base_path)
			u.check(img != null, "baseline %s saved" % view[1])
			continue
		var base_diff := _diff(img, Image.load_from_file(base_path))
		u.data["baseline_diff_%s" % view[1]] = base_diff
		print(
				"V2_GFX_BASELINE %s px_differ=%d (optional same-checkout comparison, not a failure)"
				% [view[1], base_diff]
		)
	# Phase 2: the environment-independent high proof on fresh level loads (M1 re-entered).
	if not baseline_mode:
		var first := true
		var loaded := ""
		for view: Array in VIEWS:
			if loaded != String(view[0]):
				await _enter(view[0])
				loaded = String(view[0])
			await _high_proof(view, first)
			first = false
	if baseline_mode:
		u.finish("V2_GFX_RESULT")
		return
	await _tier_views()
	await _auto_checks()
	u.finish("V2_GFX_RESULT")


## Install the apply() gate on GameRoot's GraphicsQuality before its _ready (startup apply held).
func _gate_graphics(node: Node) -> void:
	if (
			node.name != &"GraphicsQuality"
			or node.get_parent() == null
			or node.get_parent().name != &"GameRoot"
	):
		return
	node_added.disconnect(_gate_graphics)
	var gate := GDScript.new()
	gate.source_code = GATE_SOURCE
	gate.reload()
	node.set_script(gate)


## (a) high before the tier code touched the view, (b) after apply(high), (c) after medium -> low ->
## high: pixel-identical with game time frozen. Low must differ (the comparison sees tier changes).
func _high_proof(view: Array, first: bool) -> void:
	var name: String = view[1]
	if first:
		u.check(
				int(gfx.get("apply_calls")) == 0 and (gfx.get("held_calls") as Array).size() >= 1,
				"%s (a) is captured before GraphicsQuality.apply ever ran (held startup calls %s)"
				% [name, str(gfx.get("held_calls"))]
		)
	var mismatches := _authored_mismatches(String(view[0]))
	u.check(
			mismatches.is_empty(),
			"%s (a): live lights, particles and viewport equal the authored values %s"
			% [name, str(mismatches.slice(0, 4))]
	)
	Engine.time_scale = 0.0
	var a := await _capture_frozen(view)
	var a2 := await _capture_frozen(view)
	a.save_png(u.out_dir.path_join("proof_%s_a.png" % name))
	a2.save_png(u.out_dir.path_join("proof_%s_a2.png" % name))
	u.check(
			_diff(a, a2) == 0,
			"%s freeze control: two captures of the untouched view are identical (%d px)"
			% [name, _diff(a, a2)]
	)
	if first:
		gfx.set("released", true)
	gfx.call(&"apply", &"high")
	var b := await _capture_frozen(view)
	var diff_b := _diff(a, b)
	u.check(
			diff_b == 0,
			"%s (b) high after apply(high) is pixel-identical to (a) (%d px differ)"
			% [name, diff_b]
	)
	gfx.call(&"apply", &"medium")
	var med := await _capture_frozen(view)
	gfx.call(&"apply", &"low")
	var low := await _capture_frozen(view)
	gfx.call(&"apply", &"high")
	var c := await _capture_frozen(view)
	var diff_c := _diff(a, c)
	# Engine reference for (c): a CPUParticles3D `amount` change reallocates its buffers, and the
	# fixed-seed plume after that differs slightly from a never-reallocated one (measured at the M4
	# vent: 1557 px, max channel delta 5). The control does the same amount cycle by hand, without
	# any tier code; (c) must equal it exactly, so the tier code adds nothing beyond the engine.
	var ctrl_diff := -1
	if diff_c != 0:
		c.save_png(u.out_dir.path_join("proof_%s_c.png" % name))
		var parts: Array = []
		for p in (game.get("level") as Node).find_children("*", "CPUParticles3D", true, false):
			parts.append([p, (p as CPUParticles3D).amount])
			(p as CPUParticles3D).amount = maxi(1, (p as CPUParticles3D).amount / 3)
		await process_frame
		for entry: Array in parts:
			(entry[0] as CPUParticles3D).amount = int(entry[1])
		var ctrl := await _capture_frozen(view)
		ctrl_diff = _diff(c, ctrl)
		u.data["control_amount_cycle_%s" % name] = { "vs_a": _diff(a, ctrl), "vs_c": ctrl_diff }
	var diff_low := _diff(a, low)
	(
			u.data["proof_%s" % name]
	) = {
		"a2": _diff(a, a2),
		"b": diff_b,
		"c": diff_c,
		"c_vs_b": _diff(b, c),
		"medium": _diff(a, med),
		"low": diff_low,
	}
	u.check(
			diff_c == 0 or ctrl_diff == 0,
			"%s (c) high after medium -> low -> high is pixel-identical to (a) (%d px), or to the engine reference of the same particle amount cycle without tier code (%d px)"
			% [name, diff_c, ctrl_diff]
	)
	var after := _authored_mismatches(String(view[0]))
	u.check(
			after.is_empty(),
			"%s (c): lights, particles and viewport are back to the authored values %s"
			% [name, str(after.slice(0, 4))]
	)
	u.check(diff_low > 0, "%s sensitivity: low differs from (a) (%d px)" % [name, diff_low])
	Engine.time_scale = 1.0
	await _frames(2)


## Property proof for (a): every light and particle node of the live level holds the value authored
## in its scene, and the viewport holds the project MSAA / 3D scale.
func _authored_mismatches(path: String) -> Array:
	var out: Array = []
	var level: Node = game.get("level")
	var authored := (load(path) as PackedScene).instantiate()
	for node in authored.find_children("*", "Light3D", true, false):
		var live := level.get_node_or_null(authored.get_path_to(node)) as Light3D
		var src := node as Light3D
		if live == null:
			continue
		if live.shadow_enabled != src.shadow_enabled:
			out.append("%s shadow" % live.name)
		if (
				src is DirectionalLight3D
				and not is_equal_approx(
						(live as DirectionalLight3D).directional_shadow_max_distance,
						(src as DirectionalLight3D).directional_shadow_max_distance
				)
		):
			out.append("%s distance" % live.name)
	for node in authored.find_children("*", "CPUParticles3D", true, false):
		var live_p := level.get_node_or_null(authored.get_path_to(node)) as CPUParticles3D
		if live_p != null and live_p.amount != (node as CPUParticles3D).amount:
			out.append("%s amount" % live_p.name)
	authored.free()
	var vp := root.get_viewport()
	if vp.msaa_3d != int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)):
		out.append("viewport msaa")
	if (
			not is_equal_approx(
					vp.scaling_3d_scale,
					float(ProjectSettings.get_setting("rendering/scaling_3d/scale", 1.0))
			)
	):
		out.append("viewport scale")
	return out


## Frozen-time capture: particles restarted with a fixed seed and preprocess (time_scale is 0, so
## they hold that state), process frames only (physics does not step at time_scale 0).
func _capture_frozen(view: Array) -> Image:
	var level: Node3D = game.get("level")
	var saved: Array = []
	for p in level.find_children("*", "CPUParticles3D", true, false):
		var cp := p as CPUParticles3D
		saved.append([cp, cp.preprocess])
		cp.use_fixed_seed = true
		cp.seed = 1234
		cp.preprocess = 1.0
		cp.restart(true)
		# speed_scale 0 as well: CPU particles keep a small step at time_scale 0 otherwise.
		saved[-1].append(cp.speed_scale)
		cp.speed_scale = 0.0
	# The first restart after unfrozen play leaves a slightly different plume than later restarts
	# (measured: 5143 px at the M4 vent); restart once more after a frame so every capture starts
	# from the same particle state.
	await process_frame
	for entry: Array in saved:
		(entry[0] as CPUParticles3D).restart(true)
	var cam := Camera3D.new()
	level.add_child(cam)
	cam.global_position = view[2]
	cam.look_at(view[3], Vector3.UP)
	var before := root.get_viewport().get_camera_3d()
	cam.current = true
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	cam.current = false
	if before != null:
		before.current = true
	cam.queue_free()
	for entry: Array in saved:
		(entry[0] as CPUParticles3D).preprocess = float(entry[1])
		(entry[0] as CPUParticles3D).speed_scale = float(entry[2])
	return img


## Per-tier screenshots and render info; medium / low are not darker than high.
func _tier_views() -> void:
	for view: Array in VIEWS:
		if game.get("level") == null or String(game.get("level_path")) != String(view[0]):
			await _enter(view[0])
		var name: String = view[1]
		for t: StringName in [&"high", &"medium", &"low"]:
			gfx.call(&"apply", t)
			var img := await _capture(view)
			var info := _last_info
			info_rows.append([name, String(t), info])
			img.save_png(u.out_dir.path_join("d40_gfx_%s_%s.png" % [name, t]))
			if t != &"high":
				var lum := _mean_luma(img)
				u.data["%s_%s_luma" % [name, t]] = lum
			u.data["%s_%s_info" % [name, t]] = info
		var high_img := Image.load_from_file(u.out_dir.path_join("d40_gfx_%s_high.png" % name))
		var high_luma := _mean_luma(high_img)
		u.data["%s_high_luma" % name] = high_luma
		for t in ["medium", "low"]:
			var l: float = float(u.data["%s_%s_luma" % [name, t]])
			u.check(
					l >= high_luma * 0.85,
					"%s %s is not darker than high (mean luma %.1f vs %.1f)"
					% [name, t, l, high_luma]
			)
	u.data["render_info"] = info_rows
	await _settings_checks()


## Per-tier settings on the live M4 level, plus the exclusions (runtime FX, markers, HUD).
func _settings_checks() -> void:
	var level: Node3D = game.get("level")
	var steam: Array = []
	for p in level.find_children("Steam", "CPUParticles3D", true, false):
		if p.owner == level:
			steam.append(p)
	u.check(steam.size() >= 8, "M4 has its level-authored steam vents (%d)" % steam.size())
	var valve_steam := (
			level.find_child("Valve_west", true, false).get_node("Steam") as CPUParticles3D
	)
	var valve_amount := valve_steam.amount
	var fx := CPUParticles3D.new()
	fx.amount = 20
	level.add_child(fx)
	await _frames(2)
	gfx.call(&"apply", &"high")
	var base_amount: int = int((steam[0] as CPUParticles3D).amount)
	gfx.call(&"apply", &"medium")
	await _frames(2)
	var med_amount: int = int((steam[0] as CPUParticles3D).amount)
	gfx.call(&"apply", &"low")
	await _frames(2)
	var low_amount: int = int((steam[0] as CPUParticles3D).amount)
	u.check(
			med_amount < base_amount and low_amount < med_amount,
			"steam amount high %d > medium %d > low %d" % [base_amount, med_amount, low_amount]
	)
	u.check(
			int(fx.amount) == 20,
			"runtime-spawned particles (effects) are never cut (%d)" % fx.amount
	)
	u.check(
			valve_steam.amount == valve_amount,
			"the valve's own steam (interaction feedback) is never cut (%d)" % valve_steam.amount
	)
	var late := (steam[0] as CPUParticles3D).duplicate() as CPUParticles3D
	late.set_meta(&"amount_default", null)
	late.remove_meta(&"amount_default")
	late.amount = base_amount
	(steam[0] as Node).get_parent().add_child(late)
	late.owner = level
	await _frames(2)
	u.check(
			int(late.amount) == low_amount,
			"particles added to the level later get the current tier (%d)" % late.amount
	)
	late.queue_free()
	fx.queue_free()
	gfx.call(&"apply", &"high")
	await _frames(2)
	u.check(
			int((steam[0] as CPUParticles3D).amount) == base_amount,
			"high restores the authored amount"
	)
	# Directional shadow distance (M1 moon).
	await _enter(M1_PATH)
	var moon: DirectionalLight3D = null
	for l in (game.get("level") as Node).find_children("*", "DirectionalLight3D", true, false):
		moon = l as DirectionalLight3D
	u.check(moon != null, "M1 has a directional light")
	if moon != null:
		gfx.call(&"apply", &"high")
		var d_high := moon.directional_shadow_max_distance
		gfx.call(&"apply", &"medium")
		var d_med := moon.directional_shadow_max_distance
		gfx.call(&"apply", &"low")
		var d_low := moon.directional_shadow_max_distance
		u.check(
				d_med < d_high and d_low < d_med and moon.shadow_enabled,
				"moon shadow distance %.0f > %.0f > %.0f, shadows stay on" % [d_high, d_med, d_low]
		)
		u.check(
				root.get_viewport().msaa_3d == Viewport.MSAA_DISABLED
				and root.get_viewport().scaling_3d_scale <= 0.75,
				"low: MSAA off, 3D scale <= 0.75"
		)
		gfx.call(&"apply", &"high")
		u.check(
				is_equal_approx(moon.directional_shadow_max_distance, d_high),
				"high restores the moon distance"
		)
	# Telegraph glow, markers and HUD do not change with the tier.
	var hud: Node = game.get_node("HudLayer/Hud")
	var v2_hud: CanvasItem = game.get("v2_hud")
	var states: Array = []
	for t: StringName in [&"high", &"low"]:
		gfx.call(&"apply", t)
		await _frames(2)
		states.append(
				[
					v2_hud.visible,
					(hud.get_node("Crosshair") as CanvasItem).modulate,
					root.get_viewport().get_visible_rect().size,
				]
		)
	u.check(states[0] == states[1], "HUD, crosshair and UI viewport are the same on high and low")
	var glow_scene := load("res://game/v2/combat/TelegraphGlow.tscn") as PackedScene
	var glow := glow_scene.instantiate()
	(game.get("level") as Node).add_child(glow)
	await _frames(2)
	var glow_lights: Array = []
	for l in glow.find_children("*", "Light3D", true, false):
		glow_lights.append([(l as Light3D).light_energy, (l as Light3D).visible])
	gfx.call(&"apply", &"low")
	await _frames(2)
	var glow_lights_low: Array = []
	for l in glow.find_children("*", "Light3D", true, false):
		glow_lights_low.append([(l as Light3D).light_energy, (l as Light3D).visible])
	u.check(
			glow_lights == glow_lights_low,
			"telegraph glow lights are untouched on low (%s)" % str(glow_lights_low)
	)
	var glow_particles: int = (
			glow.find_children("*", "CPUParticles3D", true, false).size()
			+ glow.find_children("*", "GPUParticles3D", true, false).size()
	)
	var cut := 0
	for p in glow.find_children("*", "CPUParticles3D", true, false):
		if bool(gfx.call(&"is_decorative_particles", p)):
			cut += 1
	u.check(
			cut == 0,
			"no telegraph particle counts as decorative (%d of %d)" % [cut, glow_particles]
	)
	glow.queue_free()
	gfx.call(&"apply", &"high")


## Automatic down-tiering with simulated over-budget frame times.
func _auto_checks() -> void:
	var settings: Node = game.get_node("GameSettings")
	gfx.set(&"warmup_seconds", 0.5)
	gfx.set(&"sample_seconds", 0.5)
	gfx.call(&"apply", &"auto")
	var start: StringName = gfx.get("tier")
	u.check(
			start == &"high" and bool(gfx.get("auto_active")),
			"auto starts at high on desktop and runs (%s)" % start
	)
	gfx.set(&"simulated_frame_ms", 10.0)
	await _frames(90)
	u.check(gfx.get("tier") == &"high", "fast frames: no drop")
	gfx.set(&"simulated_frame_ms", 40.0)
	var waited := 0
	while gfx.get("tier") == &"high" and waited < 120:
		await process_frame
		waited += 1
	u.check(
			gfx.get("tier") == &"medium" and int(gfx.get("auto_drops")) == 1,
			"over budget: one drop to medium (%d frames)" % waited
	)
	u.data["auto_drop_frames"] = waited
	gfx.set(&"simulated_frame_ms", 10.0)
	await _frames(60)
	u.check(gfx.get("tier") == &"medium", "fast again: never back up")
	# Warm-up restarts on a level switch and the tier holds across it.
	await _enter(M4_PATH)
	u.check(gfx.get("tier") == &"medium", "level switch keeps the auto tier")
	var steam: CPUParticles3D = (
			(game.get("level") as Node).find_child("Steam", true, false) as CPUParticles3D
	)
	u.check(
			steam != null
			and steam.amount < int(steam.get_meta(&"amount_default", steam.amount + 1)),
			"the newly loaded level got the medium tier (steam %d)"
			% (steam.amount if steam != null else -1)
	)
	# Re-applying "auto" (settings refresh) keeps the lowered tier.
	gfx.call(&"apply", &"auto")
	u.check(gfx.get("tier") == &"medium", "re-applying auto keeps the lowered tier")
	# Pause and slow motion do not count.
	gfx.set(&"simulated_frame_ms", 40.0)
	paused = true
	await _frames(60)
	paused = false
	Engine.time_scale = 0.3
	await _frames(60)
	Engine.time_scale = 1.0
	u.check(gfx.get("tier") == &"medium", "paused / slow-motion frames never count")
	waited = 0
	while gfx.get("tier") == &"medium" and waited < 120:
		await process_frame
		waited += 1
	u.check(
			gfx.get("tier") == &"low" and not bool(gfx.get("auto_active")),
			"second drop to low, then auto stops"
	)
	# Manual choice: a concrete tier stops the automatic tiering.
	settings.call(&"set_value", &"quality", "high")
	await process_frame
	u.check(
			gfx.get("tier") == &"high" and not bool(gfx.get("auto_active")),
			"manual high: applied, auto off"
	)
	await _frames(90)
	u.check(gfx.get("tier") == &"high", "manual choice: no automatic drop under over-budget frames")
	gfx.set(&"simulated_frame_ms", -1.0)
	settings.call(&"set_value", &"quality", "auto")
	await process_frame


func _render_info() -> Dictionary:
	return {
		"draw_calls": RenderingServer.get_rendering_info(
				RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
		),
		"primitives": RenderingServer.get_rendering_info(
				RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME
		),
		"objects": RenderingServer.get_rendering_info(
				RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME
		),
	}


func _diff(a: Image, b: Image) -> int:
	if b == null or a.get_size() != b.get_size():
		return -1
	a.convert(Image.FORMAT_RGB8)
	b.convert(Image.FORMAT_RGB8)
	var da := a.get_data()
	var db := b.get_data()
	var n := 0
	for i in range(0, da.size(), 3):
		if da[i] != db[i] or da[i + 1] != db[i + 1] or da[i + 2] != db[i + 2]:
			n += 1
	return n


func _mean_luma(img: Image) -> float:
	var copy := img.duplicate() as Image
	copy.convert(Image.FORMAT_RGB8)
	copy.resize(160, 90, Image.INTERPOLATE_BILINEAR)
	var d := copy.get_data()
	var total := 0.0
	for i in range(0, d.size(), 3):
		total += 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2]
	return total / float(d.size() / 3)


## Enter a level fresh, with its enemies removed and the mission stopped, so views are repeatable.
func _enter(path: String) -> void:
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	game.call(&"start_level", load(path), false)
	await _frames(2)
	var level: Node = game.get("level")
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	var enemies: Node = level.get_node_or_null("Enemies")
	if enemies != null:
		for child in enemies.get_children():
			child.queue_free()
	var player: Node = game.get("player")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	# Load staging and prewarm settle.
	await _frames(240)


## Render the fixed view from a temporary camera; particles get a fixed seed so they repeat.
func _capture(view: Array) -> Image:
	var level: Node3D = game.get("level")
	for p in level.find_children("*", "CPUParticles3D", true, false):
		var cp := p as CPUParticles3D
		cp.use_fixed_seed = true
		cp.seed = 1234
		cp.restart()
	var cam := Camera3D.new()
	level.add_child(cam)
	cam.global_position = view[2]
	cam.look_at(view[3], Vector3.UP)
	var before := root.get_viewport().get_camera_3d()
	cam.current = true
	await _frames(60)
	await RenderingServer.frame_post_draw
	_last_info = _render_info()
	var img := root.get_viewport().get_texture().get_image()
	cam.current = false
	if before != null:
		before.current = true
	cam.queue_free()
	return img


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
