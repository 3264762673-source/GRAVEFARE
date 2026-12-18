extends SceneTree
## FXT-03 real-game power-cabinet blast capture: triggers the cabinet through its real
## `explode()` path (CombatEvents.explosion), then records the peak and the frames after it.
## Checks the world light budget, near-white coverage, readable room silhouette, the ring
## leaving within ~0.35 s, and smoke appearing after the flash. Visual readability is also
## reviewed by opening the captures; numbers are only a guard.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_fxt03_explosion.gd --label FXT-03 --resolution 1280x720

const Util = preload("res://tests/doom/check_util.gd")
const BEFORE_PEAK := "/Users/kl/Documents/类似doom/.godot/checks/20261107-005039-FX-REVIEW-f882/powerbox_blast_1280x720.png"

var explosions: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var suffix := "%dx%d" % [root.size.x, root.size.y]
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(25)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	root.get_node("CombatEvents").explosion.connect(
		func(p: Vector3, r: float) -> void: explosions.append([p, r])
	)
	var boxes: Array = level.call(&"members", &"power_box")
	u.check(not boxes.is_empty(), "C1M1 has a power cabinet")
	if boxes.is_empty():
		u.finish("M1_FXT03_EXPLOSION_RESULT")
		return
	var box: Node3D = boxes[0]
	# One live enemy behind the cabinet stays outside the 4 m damage radius and is visible
	# through the blast; the rest are parked far away so only this fixture is in view.
	var enemies: Array = level.call(&"members", &"enemy")
	for i in enemies.size():
		var e: Node3D = enemies[i]
		if i == 0:
			# 4.5 m from the cabinet: outside the 4 m damage radius, right of the blast.
			e.global_position = box.global_position + Vector3(3.2, 0.0, -3.2)
			e.process_mode = Node.PROCESS_MODE_DISABLED
		else:
			e.global_position = Vector3(80, 0, 80)
			e.process_mode = Node.PROCESS_MODE_DISABLED
	# Same framing as the reviewed capture: 4.4 m in front, level camera height.
	var forward := Vector3(0, 0, -1)
	player.global_position = box.global_position - forward * 4.4
	player.rotation.y = 0.0
	_aim_at(player, box.global_position + Vector3(0, 0.9, 0))
	await u.frames(6)
	var idle := await u.screenshot("peak_idle_" + suffix)
	u.data["idle"] = idle
	var idle_img := Image.load_from_file(idle)
	u.data["idle_stats"] = _stats(idle_img)
	var idle_edge := _edge_energy(idle_img)
	u.data["idle_edge"] = idle_edge

	box.call(&"explode", player)
	u.check(explosions.size() == 1 and is_equal_approx(float(explosions[0][1]), 4.0),
		"the cabinet emits one explosion with the 4 m gameplay radius")
	var fx: Node = game.find_child("ExplosionFX", true, false)
	u.check(fx != null, "the ExplosionFX module is mounted in the real game")
	if fx == null:
		u.finish("M1_FXT03_EXPLOSION_RESULT")
		return
	var blast: Node3D = fx.get_node("Blast0")
	var light: OmniLight3D = blast.get_node("Light")
	var ring: MeshInstance3D = blast.get_node("Ring")
	var smoke: CPUParticles3D = blast.get_node("Smoke")

	# Peak window: the electric beat and the first frames of the fireball.
	var peak: Array = []
	for i in 6:
		var path: String = await u.screenshot("peak_f%02d_%s" % [i, suffix])
		var img := Image.load_from_file(path)
		var stats := _stats(img)
		stats["edge"] = _edge_energy(img)
		peak.append({"path": path, "energy": light.light_energy, "range": light.omni_range,
			"t": float(blast.get("_t")), "stats": stats})
		await u.frames(1)
	var brightest: Dictionary = peak[0]
	for p: Dictionary in peak:
		if float(p["stats"]["mean_luma"]) > float(brightest["stats"]["mean_luma"]):
			brightest = p
	u.data["peak"] = peak
	u.data["brightest"] = brightest
	u.data["watcher_alive"] = bool((enemies[0] as Node3D).call(&"is_alive"))
	u.check(bool((enemies[0] as Node3D).call(&"is_alive")),
		"the visible enemy beside the blast stays alive (outside the 4 m radius)")
	# The light is a local highlight, not a room-wide projector.
	u.check(float(peak.map(func(p: Dictionary) -> float: return float(p["energy"])).max()) <= 5.0,
		"blast light stays at or below 5 energy")
	u.check(float(peak.map(func(p: Dictionary) -> float: return float(p["range"])).max()) <= 6.2,
		"blast light reach stays at or below 6.2 m")
	u.check(float(brightest["energy"]) >= 2.0, "the electric peak still lights the cabinet")
	u.check(float(brightest["stats"]["near_white"]) < 0.30,
		"near-white pixels stay under 30% at the brightest blast frame")
	u.check(float(brightest["stats"]["edge"]) >= idle_edge * 0.30,
		"room edge contrast survives the peak (>= 30% of the idle frame)")
	# The screen layer's white flash mixes toward white by a fixed amount; the world must not
	# add any further white-out on top of it.
	var idle_luma := float(u.data["idle_stats"]["mean_luma"])
	u.check(float(brightest["stats"]["mean_luma"]) <= idle_luma * 0.5 + 0.56,
		"peak brightness is explained by the screen flash, not extra world light")

	# Ring, fireball and smoke lifecycle after the flash.
	var fireball: MeshInstance3D = blast.get_node("Fireball")
	await _wait_t(blast, 0.20)
	var fire_early := await u.screenshot("blast_fire_020_" + suffix)
	u.data["fire_early"] = fire_early
	u.data["fire_early_t"] = float(blast.get("_t"))
	u.data["fire_early_stats"] = _stats(Image.load_from_file(fire_early))
	await _wait_t(blast, 0.40)
	var fire_mid := await u.screenshot("blast_fire_040_" + suffix)
	u.data["ring_visible_mid"] = ring.visible
	u.data["fire_mid"] = fire_mid
	u.data["fire_mid_t"] = float(blast.get("_t"))
	u.data["fire_mid_stats"] = _stats(Image.load_from_file(fire_mid))
	u.check(not ring.visible, "the shockwave ring is gone by about 0.35 s of effect time")
	var erode: float = (fireball.material_override as ShaderMaterial).get_shader_parameter(&"progress")
	u.data["fireball_erode"] = erode
	u.check(erode >= 0.5, "the fireball is visibly pixel-eroded at about 0.4 s")
	u.check(smoke.emitting, "pixel smoke is emitting after the flash")
	await _wait_t(blast, 0.62)
	u.check(not fireball.visible, "the fireball is gone before the smoke tail")
	await _wait_t(blast, 0.9)
	var after := await u.screenshot("blast_after_" + suffix)
	u.data["after"] = after
	u.data["after_stats"] = _stats(Image.load_from_file(after))
	u.data["light_after"] = light.light_energy
	u.check(light.light_energy <= 0.01, "the blast light is off again during the smoke tail")
	await u.frames(35)
	var settled := await u.screenshot("blast_settled_" + suffix)
	u.data["settled"] = settled
	u.data["settled_stats"] = _stats(Image.load_from_file(settled))

	# Record the reviewed baseline's statistics for the report, if it is still present.
	if FileAccess.file_exists(BEFORE_PEAK):
		u.data["before_peak_stats"] = _stats(Image.load_from_file(BEFORE_PEAK))
	u.data["stats_note"] = "near_white = share of pixels with min(r,g,b) >= 235/255; dark = luma < 0.2"
	u.finish("M1_FXT03_EXPLOSION_RESULT")


func _wait_t(blast: Node, target: float) -> void:
	var waited := 0
	while float(blast.get("_t")) < target and waited < 240:
		await process_frame
		waited += 1


func _stats(img: Image) -> Dictionary:
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var n := w * h
	var near_white := 0
	var dark := 0
	var sum := 0.0
	for i in n:
		var r := data[i * 4]
		var g := data[i * 4 + 1]
		var b := data[i * 4 + 2]
		var lo: int = mini(r, mini(g, b))
		if lo >= 235:
			near_white += 1
		var luma := (0.2126 * float(r) + 0.7152 * float(g) + 0.0722 * float(b)) / 255.0
		if luma < 0.2:
			dark += 1
		sum += luma
	return {"w": w, "h": h, "near_white": float(near_white) / float(n), "dark": float(dark) / float(n),
		"mean_luma": sum / float(n)}


## Mean absolute luminance gradient over the world area (excludes the top objective line and
## the bottom HUD/portrait band). Sampling every second pixel keeps the check cheap.
func _edge_energy(img: Image) -> float:
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var sum := 0.0
	var count := 0
	var y0 := 70
	var y1 := h - 150
	for y in range(y0, y1, 2):
		for x in range(0, w - 2, 2):
			var i := y * w + x
			var l0 := 0.2126 * float(data[i * 4]) + 0.7152 * float(data[i * 4 + 1]) + 0.0722 * float(data[i * 4 + 2])
			var j := i + 2
			var l1 := 0.2126 * float(data[j * 4]) + 0.7152 * float(data[j * 4 + 1]) + 0.0722 * float(data[j * 4 + 2])
			var k := i + w * 2
			var l2 := 0.2126 * float(data[k * 4]) + 0.7152 * float(data[k * 4 + 1]) + 0.0722 * float(data[k * 4 + 2])
			sum += absf(l1 - l0) + absf(l2 - l0)
			count += 1
	return sum / float(maxi(count, 1)) / 255.0


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
