extends SceneTree
## M1 weapons (AC-06, AC-07, AC-09): owned slots and give_weapon, AK-74N automatic fire and
## recoil climb, MP-133 pellets / point-blank overkill / interruptible shell reload, laser axe
## sweep during overclock, kick (damage, cooldown, on_kicked), overclock rules (infinite ammo,
## double damage, rate, duration extension and cap, magazine restore), caliber pools, execution
## supply, footsteps and landing.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_weapons.gd --label IMP-02 --headless
## Fixtures: enemies and props are probe nodes placed by teleport; empty magazines are written
## directly. Damage goes through the real weapon rays and CombatRules.

const Util = preload("res://tests/doom/check_util.gd")
const Probe = preload("res://tests/doom/m1_weapons_probe.gd")

var fired: Array = []
var hits: Array = []
var kills: Array = []
var surfaces: Array = []
var reload_steps: Array = []
var reloads: Array = []
var kicked_events: Array = []
var footsteps: Array = []
var landings: Array = []
var overclock_events: Array = []
var pickups: Array = []

var u: Object
var player: Node3D
var weapons: Node
var intent: Object
var bus: Node
var spawn: Vector3
var game: Node
var level: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	bus = root.get_node("CombatEvents")
	bus.weapon_fired.connect(func(id: StringName, _m: Transform3D) -> void: fired.append(id))
	bus.hit_landed.connect(func(info: Object) -> void: hits.append(info))
	bus.enemy_killed.connect(func(_e: Node3D, info: Object) -> void: kills.append(info))
	bus.surface_hit.connect(func(p: Vector3, n: Vector3, id: StringName, c: Object) -> void: surfaces.append({"pos": p, "normal": n, "weapon": id, "collider": c}))
	bus.reload_step.connect(func(id: StringName, step: StringName) -> void: reload_steps.append([id, step]))
	bus.reload_started.connect(func(id: StringName, empty: bool) -> void: reloads.append([id, empty]))
	bus.kicked.connect(func(hit: bool) -> void: kicked_events.append(hit))
	bus.player_footstep.connect(func(surface: StringName) -> void: footsteps.append(surface))
	bus.player_landed.connect(func(impact: float) -> void: landings.append(impact))
	bus.overclock_started.connect(func() -> void: overclock_events.append("start"))
	bus.overclock_ended.connect(func() -> void: overclock_events.append("end"))
	bus.pickup_collected.connect(func(kind: StringName, _amount: int) -> void: pickups.append(kind))
	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player")
	level = game.get("level")
	weapons = player.get_node("Weapons")
	player.call(&"set_input_owner", &"script")
	intent = player.get("intent")
	spawn = player.global_position
	weapons.call(&"set_seed", 11)
	# Park every map enemy away from the tests.
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).global_position = Vector3(90, 0, 90)
		(e as Node).set("target", null)
	await u.frames(3)

	await _test_slots_and_give()
	await _test_ak()
	await _test_shotgun()
	await _test_laser_and_overclock()
	await _test_kick()
	await _test_camera_and_view()
	await _test_pools_and_execution()
	await _test_steps_and_landing()
	u.data["fired"] = fired.size()
	u.finish("M1_WEAPONS_RESULT")


func _test_slots_and_give() -> void:
	u.check(String(weapons.get("current").get("id")) == "glock17", "starts with the Glock 17")
	# Unowned slots are skipped.
	intent.set(&"weapon_slot", 3)
	await u.frames(4)
	u.check(String(weapons.get("current").get("id")) == "glock17", "selecting an unowned slot keeps the current gun")
	weapons.call(&"cycle", 1)
	await u.frames(2)
	u.check(String(weapons.get("current").get("id")) == "axe", "cycling reaches the owned axe")
	weapons.call(&"cycle", 1)
	await u.frames(2)
	u.check(String(weapons.get("current").get("id")) == "glock17", "cycling skips the unowned shotgun and rifle slots")
	# Map pad path: the AK pad hands the weapon over through give_weapon and disappears.
	var pads: Array = level.call(&"members", &"weapon_pickup")
	var ak_pad: Node = null
	for pad in pads:
		if String(pad.get("weapon_id")) == "ak74n":
			ak_pad = pad
	u.check(ak_pad != null, "C1M1 has an AK-74N weapon pad")
	var pad_new := false
	if ak_pad != null:
		pad_new = bool(ak_pad.call(&"try_collect", player))
	await u.frames(2)
	var pad_gone := not is_instance_valid(ak_pad) or ak_pad.is_queued_for_deletion()
	u.data["pad_pickup"] = [pad_new, pad_gone]
	u.check(pad_new and pad_gone and bool(weapons.call(&"has_weapon", &"ak74n")), "the weapon pad gives the AK and its pedestal disappears")
	u.check(pickups.size() == 1, "the pad announces pickup_collected")
	intent.set(&"weapon_slot", 4)
	await u.frames(5)
	var shown: Dictionary = weapons.call(&"display_rounds")
	u.data["ak_start"] = shown
	u.check(String(weapons.get("current").get("id")) == "ak74n", "slot 4 equips the AK-74N")
	u.check(int(shown.magazine) == 30 and bool(shown.chambered) and String(current_caliber()) == "5.45x39", "AK shows 30+1 in 5.45x39")
	var before: int = int(weapons.call(&"reserve_for", &"5.45x39"))
	var again: bool = bool(weapons.call(&"give_weapon", &"ak74n"))
	var after: int = int(weapons.call(&"reserve_for", &"5.45x39"))
	u.check(not again and after - before == 30 and pickups.size() == 1, "an owned give_weapon adds one magazine silently and returns false")
	var mp_new: bool = bool(weapons.call(&"give_weapon", &"mp133"))
	u.check(mp_new, "give_weapon hands over the MP-133")
	var owned_ids: Array = []
	for d in weapons.call(&"owned_firearms"):
		owned_ids.append(String(d.get("id")))
	u.data["owned_firearms"] = owned_ids
	u.check(owned_ids == ["glock17", "mp133", "ak74n"], "owned_firearms() lists the guns by slot")
	u.check(String(weapons.call(&"last_firearm").get("id")) == "ak74n", "last_firearm() is the last gun held")


func current_caliber() -> StringName:
	return StringName(weapons.get("current").get("caliber"))


func _test_ak() -> void:
	weapons.call(&"select_slot", 4)
	await u.frames(20)
	var start := fired.size()
	intent.set(&"fire", true)
	await u.frames(30)
	intent.set(&"fire", false)
	var shot_frames := 30
	var shots := fired.size() - start
	u.data["ak_shots_half_second"] = shots
	# 650 RPM = 10.8 shots/s -> about 5-6 in 30 physics frames at 60 Hz.
	u.check(shots >= 4 and shots <= 9, "AK-74N is full auto (~650 RPM): 30 frames fire 4-9 rounds")
	u.check(bool(weapons.get("current").get("automatic")), "AK data is automatic")
	# Recoil climb: later kicks are stronger than the first.
	var first_kick: Vector2 = weapons.get("last_kick")
	u.check(first_kick.y > 0.0, "firing produces an upward kick")
	intent.set(&"fire", true)
	await u.frames(12)
	intent.set(&"fire", false)
	var climb_kick: Vector2 = weapons.get("last_kick")
	u.data["ak_kick"] = [first_kick, climb_kick]
	u.check(climb_kick.y > first_kick.y * 1.05, "AK recoil climbs shot over shot")
	# Tactical reload keeps the chambered round and is faster than the empty reload.
	await u.frames(30)
	weapons.set("magazine", _with(weapons.get("magazine"), &"ak74n", 20))
	var tactical := await _reload_frames(&"ak74n")
	var shown: Dictionary = weapons.call(&"display_rounds")
	u.data["ak_tactical_frames"] = tactical
	u.check(bool(shown.chambered) and int(shown.magazine) == 30, "AK tactical reload keeps the chambered round (30+1)")
	var bolt := false
	for s in reload_steps:
		if s[0] == &"ak74n" and s[1] == &"bolt":
			bolt = true
	u.check(not bolt, "tactical reload does not pull the AK charging handle")
	weapons.set("magazine", _with(weapons.get("magazine"), &"ak74n", 0))
	var reserve_before_empty: int = int(weapons.call(&"reserve_for", &"5.45x39"))
	var empty := await _reload_frames(&"ak74n")
	shown = weapons.call(&"display_rounds")
	u.data["ak_empty_frames"] = empty
	u.data["ak_empty_display"] = shown
	u.check(empty > tactical + 20 and not bool(shown.chambered) and int(shown.magazine) == reserve_before_empty, "AK empty reload pulls the bolt, is slower, and loads what the reserve holds without +1")
	u.check(_has_step(&"ak74n", &"bolt"), "empty AK reload emits the bolt step")


func _reload_frames(id: StringName) -> int:
	var before := reloads.size()
	intent.set(&"reload", true)
	var frames := 0
	while reloads.size() == before and frames < 20:
		await u.frames(1)
		frames += 1
	frames = 0
	while bool(weapons.get("reloading")) and frames < 600:
		await u.frames(1)
		frames += 1
	return frames


func _has_step(id: StringName, step: StringName) -> bool:
	for s in reload_steps:
		if s[0] == id and s[1] == step:
			return true
	return false


func _test_shotgun() -> void:
	weapons.call(&"select_slot", 3)
	await u.frames(25)
	u.check(String(weapons.get("current").get("id")) == "mp133", "slot 3 equips the MP-133")
	weapons.set("magazine", _with(weapons.get("magazine"), &"mp133", 7))
	var shown: Dictionary = weapons.call(&"display_rounds")
	u.data["mp_start"] = shown
	u.check(int(shown.magazine) == 6 and bool(shown.chambered) and String(current_caliber()) == "12x70", "MP-133 shows 6+1 in 12x70")
	# Point-blank: all 8 pellets on one probe -> one merged hit, overkill, tier 4.
	var target := _probe(Vector3.ZERO)
	_place(player, target, 2.0)
	await u.frames(3)
	_aim_at(player, target.call(&"aim_point"))
	hits.clear()
	kills.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	var pellet_hits: Array = hits.filter(func(h: Object) -> bool: return h.get("weapon_id") == &"mp133")
	u.data["mp_pellet_hits"] = pellet_hits.size()
	u.data["mp_debug"] = {"fired": fired.slice(fired.size() - 3), "player": str(player.global_position), "target": str(target.global_position), "forward": str(player.call(&"forward_dir")), "groups": target.get_groups(), "alive": player.get("alive"), "floor": player.is_on_floor()}
	u.check(pellet_hits.size() == 1, "MP-133 merges all pellets on one target into a single HitInfo")
	if pellet_hits.size() == 1:
		var info: Object = pellet_hits[0]
		u.data["mp_hit"] = {"damage": info.get("damage"), "tier": info.get("tier"), "overkill": info.get("overkill"), "killed": info.get("killed")}
		u.check(is_equal_approx(float(info.get("damage")), 88.0), "8 pellets x 11 damage = 88")
		u.check(bool(info.get("killed")) and bool(info.get("overkill")) and int(info.get("tier")) == 4, "point-blank shotgun kill is overkill (tier 4)")
	u.check(target.get("hits").size() == 1, "the target receives one merged hit")
	var view_model: Node = player.get_node("Head/Camera/ViewModel")
	u.data["mp_pump"] = [view_model.get("_pump") != null, float(view_model.get("_pump_t")), float(view_model.get("_pump_travel"))]
	u.check(view_model.get("_pump") != null and float(view_model.get("_pump_t")) >= 0.0 and is_equal_approx(float(view_model.get("_pump_travel")), 0.09), "MP-133 pump node strokes after the shot")
	target.queue_free()
	# Missed pellets each report surface_hit (fire at a wall).
	await u.frames(60)
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.rotation.y = PI
	await u.frames(2)
	surfaces.clear()
	_aim_at(player, player.global_position + Vector3(0, -1.2, -0.5))
	var wall_fired_before := fired.size()
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	var wall_hits: Array = surfaces.filter(func(s: Dictionary) -> bool: return s.weapon == &"mp133")
	u.data["mp_wall_surfaces"] = wall_hits.size()
	u.data["mp_wall_debug"] = {"fired": fired.slice(wall_fired_before), "all_surfaces": surfaces.size(), "pitch": player.get("pitch"), "mag": weapons.get("magazine").get(&"mp133"), "pump": weapons.get("_pump_left")}
	u.check(wall_hits.size() == 8, "each pellet that hits a surface emits surface_hit (8 for a wall)")
	# Pump step follows the shot.
	u.check(_has_step(&"mp133", &"pump"), "MP-133 works its pump after a shot (reload_step pump)")
	# Shell-by-shell reload: rounds go in one at a time.
	await u.frames(60)
	weapons.set("magazine", _with(weapons.get("magazine"), &"mp133", 0))
	weapons.call(&"add_reserve", &"12x70", 32)
	weapons.call(&"select_slot", 3)
	intent.set(&"reload", true)
	await u.frames(2)
	var mag_after_start: int = int(weapons.get("magazine").get(&"mp133", 0))
	await u.frames(70)
	var mag_mid: int = int(weapons.get("magazine").get(&"mp133", 0))
	u.data["mp_reload_mid"] = [mag_after_start, mag_mid]
	u.check(bool(weapons.get("reloading")) and mag_mid >= 1 and mag_mid < 6, "MP-133 loads shells one at a time")
	# Firing during the reload interrupts it and fires immediately.
	await u.frames(2)
	var fired_before := fired.size()
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(fired.size() == fired_before + 1, "firing during an MP-133 reload interrupts it and fires")
	u.check(not bool(weapons.get("reloading")), "the interrupted reload is cancelled")


func _test_laser_and_overclock() -> void:
	# Prepare a fresh magazine on the AK, then open overclock.
	await u.frames(20)
	weapons.set("magazine", _with(weapons.get("magazine"), &"ak74n", 7))
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.rotation.y = PI
	player.set("pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	player.set("overclock", float(player.get("balance").get("overclock_max")))
	var started: bool = bool(player.call(&"start_overclock"))
	await u.frames(2)
	# FX-03's swing fan must tolerate the dummy renderer's missing shader uniforms; keep the
	# presentation module in the tree so this gameplay check covers the real graph.
	var laser_fx := root.find_child("LaserAxeFX", true, false) as Node
	var swing_fan: Node = null
	if laser_fx != null:
		for child in laser_fx.get_children():
			if child.get_script() != null and String(child.get_script().resource_path).ends_with("swing_fan.gd"):
				swing_fan = child
	u.data["laser_fx"] = [laser_fx != null, swing_fan != null]
	u.check(laser_fx != null and swing_fan != null, "laser axe effect stays mounted in the gameplay graph")
	u.check(started and bool(player.call(&"overclock_active")), "overclock starts with a full gauge")
	u.check(String(weapons.get("current").get("id")) == "laser_axe", "overclock equips the laser axe in slot 1")
	u.check(float(player.call(&"overclock_time_left")) > 9.5 and float(player.call(&"overclock_time_left")) <= 10.0, "overclock starts at 10 s")
	u.check(is_equal_approx(float(player.call(&"overclock_time_cap")), 10.0), "overclock cap starts at 10 s")
	# Push nearby enemies: a probe within 4 m records apply_knockback.
	var pushed := _probe(Vector3(0, 0, 3))
	pushed.global_position = player.global_position + player.global_basis.z * -3.0
	# The probe was created after the start; verify the code path with a second overclock below.
	pushed.queue_free()
	# Laser axe sweep: three probes in a 120-degree arc, all killed by one swing.
	var arc_probes: Array = []
	for i in 3:
		var angle := deg_to_rad(-25.0 + i * 25.0)
		var p := _probe(Vector3.ZERO)
		var forward := -player.global_basis.z
		var right := player.global_basis.x
		p.global_position = player.global_position + (forward * cos(angle) + right * sin(angle)) * 2.0
		p.health = 600.0
		arc_probes.append(p)
	await u.frames(3)
	kills.clear()
	hits.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(45)
	var axe_hits: Array = hits.filter(func(h: Object) -> bool: return h.get("weapon_id") == &"laser_axe")
	u.data["laser_hits"] = axe_hits.size()
	u.check(axe_hits.size() == 3, "laser axe sweeps every target in the 3 m / 120-degree arc")
	var all_killed := true
	var all_overkill := true
	var all_tier5 := true
	for h in axe_hits:
		all_killed = all_killed and bool(h.get("killed"))
		all_overkill = all_overkill and bool(h.get("overkill"))
		all_tier5 = all_tier5 and int(h.get("tier")) == 5
	u.check(all_killed and all_overkill and all_tier5, "each laser axe hit kills with overkill at tier 5")
	for p in arc_probes:
		p.queue_free()
	# Infinite ammo + no reload + double damage + faster fire.
	weapons.call(&"select_slot", 4)
	await u.frames(20)
	var mag_before: int = int(weapons.get("magazine").get(&"ak74n", 0))
	var target := _probe(Vector3.ZERO)
	target.health = 600.0
	_place(player, target, 3.0)
	await u.frames(3)
	_aim_at(player, target.call(&"aim_point"))
	hits.clear()
	var start := fired.size()
	intent.set(&"fire", true)
	await u.frames(60)
	intent.set(&"fire", false)
	var shots := fired.size() - start
	var mag_after: int = int(weapons.get("magazine").get(&"ak74n", 0))
	u.data["oc_ak"] = {"shots": shots, "mag_before": mag_before, "mag_after": mag_after, "hits": hits.size()}
	u.check(mag_after == mag_before, "overclock fire consumes no ammunition")
	u.check(shots >= 12, "overclock +30 % rate: at least 12 AK rounds in one second")
	u.check(not bool(weapons.get("reloading")), "overclock never reloads")
	var oc_hits: Array = hits.filter(func(h: Object) -> bool: return h.get("weapon_id") == &"ak74n")
	if not oc_hits.is_empty():
		u.check(is_equal_approx(float(oc_hits[0].get("damage")), 44.0), "overclock doubles AK damage (22 -> 44)")
	else:
		u.check(false, "overclock AK shot hits the probe")
	target.queue_free()
	# Kill extension: the three laser kills already added 3 s (cap 13).
	u.data["oc_after_kills"] = [float(player.call(&"overclock_time_cap")), float(player.call(&"overclock_time_left"))]
	u.check(float(player.call(&"overclock_time_cap")) >= 13.0, "each overclock kill extends the cap by 1 s")
	# Upper bound: further extensions never exceed 16 s.
	for i in 10:
		player.call(&"_extend_overclock")
	u.data["oc_capped"] = [float(player.call(&"overclock_time_cap")), float(player.call(&"overclock_time_left"))]
	u.check(float(player.call(&"overclock_time_cap")) <= 16.5, "overclock cap tops out at 16 s")
	# End: magazines go back to the pre-overclock state and the last gun returns.
	player.set("overclock_remaining", 0.05)
	await u.frames(10)
	u.check(not bool(player.call(&"overclock_active")) and float(player.call(&"overclock_time_left")) == 0.0, "overclock ends when the timer runs out")
	u.check(int(weapons.get("magazine").get(&"ak74n", 0)) == 7, "overclock restores the magazine from before it started")
	u.check(String(weapons.get("current").get("id")) == "ak74n", "after overclock the last gun is back in hand")
	u.check(overclock_events.has("start") and overclock_events.has("end"), "overclock_started / overclock_ended are emitted")
	# Knockback: enemies within 4 m get apply_knockback at the start of the next overclock.
	var near := _probe(Vector3.ZERO)
	near.global_position = player.global_position - player.global_basis.z * 3.0
	await u.frames(2)
	player.set("overclock", float(player.get("balance").get("overclock_max")))
	player.call(&"start_overclock")
	await u.frames(2)
	u.check(near.get("knockbacks").size() == 1, "overclock start pushes enemies within 4 m (apply_knockback)")
	near.queue_free()
	player.set("overclock_remaining", 0.02)
	await u.frames(6)


func _test_kick() -> void:
	weapons.call(&"select_slot", 2)
	await u.frames(20)
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.rotation.y = PI
	player.set("pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	var target := _probe(Vector3.ZERO)
	_place(player, target, 1.5)
	await u.frames(2)
	_aim_at(player, target.call(&"aim_point"))
	hits.clear()
	kicked_events.clear()
	intent.set(&"kick", true)
	await u.frames(15)
	var kick_hits: Array = hits.filter(func(h: Object) -> bool: return h.get("weapon_id") == &"kick")
	u.data["kick"] = {"hits": kick_hits.size(), "kicks": target.get("kicks").size(), "events": kicked_events.size()}
	u.check(kick_hits.size() == 1 and is_equal_approx(float(kick_hits[0].get("damage")), 10.0), "kick deals 10 through CombatRules")
	u.check(target.get("kicks").size() == 1, "kick calls on_kicked on the target")
	u.check(target.has_meta(&"kicked") and target.get_meta(&"kicked_by") == player, "the kicked enemy is marked (kicked / kicked_by)")
	u.check(kicked_events.size() == 1 and bool(kicked_events[0]), "kicked(hit) is emitted")
	# Cooldown 0.8 s: a second kick right away does nothing.
	intent.set(&"kick", true)
	await u.frames(3)
	u.check(target.get("kicks").size() == 1, "kick cooldown blocks a second kick within 0.8 s")
	await u.frames(60)
	intent.set(&"kick", true)
	await u.frames(15)
	u.check(target.get("kicks").size() == 2, "after the cooldown the kick is available again")
	target.queue_free()
	# Kickable prop: only on_kicked, no damage resolution.
	var prop := Probe.new()
	prop.enemy_group = false
	prop.add_to_group(&"kickable")
	root.add_child(prop)
	_place(player, prop, 1.2)
	await u.frames(2)
	_aim_at(player, prop.call(&"aim_point"))
	await u.frames(50)
	intent.set(&"kick", true)
	await u.frames(15)
	u.data["kick_prop"] = prop.get("kicks").size()
	u.check(prop.get("kicks").size() == 1, "kickable props (power cabinet) receive on_kicked")
	prop.queue_free()


func _test_pools_and_execution() -> void:
	# Caliber ids and caps (frozen by the lead).
	weapons.call(&"add_reserve", &"12x70", 100)
	weapons.call(&"add_reserve", &"5.45x39", 200)
	u.check(int(weapons.call(&"reserve_for", &"12x70")) == 32, "12x70 pool caps at 32")
	u.check(int(weapons.call(&"reserve_for", &"5.45x39")) == 180, "5.45x39 pool caps at 180")
	u.check(int(weapons.call(&"add_reserve", &"12x70", 10)) == 0, "add_reserve returns 0 at the cap")
	# Execution supply: held AK -> +5 (but capped), held axe -> last gun.
	weapons.set("reserve", _with(weapons.get("reserve"), &"5.45x39", 0))
	weapons.call(&"select_slot", 4)
	var info := HitInfo.new()
	info.attacker = player
	player.call(&"on_hit_dealt", info, true)
	u.check(int(weapons.call(&"reserve_for", &"5.45x39")) == 5, "execution adds 5 rounds to the AK caliber")
	weapons.call(&"select_slot", 3)
	weapons.set("reserve", _with(weapons.get("reserve"), &"12x70", 0))
	player.call(&"on_hit_dealt", info, true)
	u.check(int(weapons.call(&"reserve_for", &"12x70")) == 2, "execution adds 2 shells to the MP-133 caliber")
	weapons.call(&"select_slot", 1)
	weapons.set("reserve", _with(weapons.get("reserve"), &"12x70", 0))
	player.call(&"on_hit_dealt", info, true)
	u.check(int(weapons.call(&"reserve_for", &"12x70")) == 2, "holding melee supplies the last gun's caliber")
	weapons.call(&"select_slot", 2)


## Camera and gun-model recoil are separate: the camera spring follows the feedback strength
## setting (0 disables it), the view-model spring always runs.
func _test_camera_and_view() -> void:
	var feedback: Node = game.get_node("FeedbackDirector")
	var cam: Camera3D = player.get_node("Head/Camera")
	var view_model: Node = player.get_node("Head/Camera/ViewModel")
	weapons.call(&"select_slot", 2)
	await u.frames(30)
	feedback.set("camera_strength", 1.0)
	_aim_at(player, player.global_position + Vector3(0, -1.2, -0.5))
	cam.set("feedback_kick", Vector2.ZERO)
	cam.set("kick_offset", Vector2.ZERO)
	cam.set("_kick_velocity", Vector2.ZERO)
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.data["camera_kick"] = str(cam.rotation)
	u.data["vm_kick"] = str(view_model.get("_kick_pos"))
	u.check(cam.rotation.length() > 0.0005, "a shot kicks the camera spring")
	u.check((view_model.get("_kick_pos") as Vector3).length() > 0.0001, "a shot kicks the view-model spring")
	await u.frames(50)
	feedback.set("camera_strength", 0.0)
	cam.set("feedback_kick", Vector2.ZERO)
	cam.set("kick_offset", Vector2.ZERO)
	cam.set("_kick_velocity", Vector2.ZERO)
	await u.frames(10)
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.data["camera_kick_off"] = str(cam.rotation)
	u.data["vm_kick_off"] = str(view_model.get("_kick_pos"))
	u.check(cam.rotation.length() < 0.0005, "camera feedback strength 0 disables the shot kick")
	u.check((view_model.get("_kick_pos") as Vector3).length() > 0.0001, "the gun-model kick ignores the camera feedback setting")
	feedback.set("camera_strength", 1.0)


func _test_steps_and_landing() -> void:
	var gs: Node = root.get_node("GameState")
	gs.set("chapter", 1)
	footsteps.clear()
	landings.clear()
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.rotation.y = PI
	await u.frames(3)
	player.set("velocity", Vector3.ZERO)
	intent.set(&"move", Vector2(0, 1))
	await u.frames(45)
	u.data["footsteps_c1"] = footsteps.size()
	u.data["step_debug"] = {"floor": player.is_on_floor(), "alive": player.get("alive"), "locked": player.get("locked"), "pos": str(player.global_position), "vel": str(player.get("velocity")), "step_distance": player.get("_step_distance"), "move": str(intent.get("move"))}
	u.check(footsteps.size() >= 1 and footsteps.all(func(s: StringName) -> bool: return s == &"floor"), "walking emits floor footsteps in chapter 1")
	gs.set("chapter", 2)
	footsteps.clear()
	await u.frames(45)
	u.data["footsteps_c2"] = footsteps.size()
	u.check(footsteps.size() >= 1 and footsteps.all(func(s: StringName) -> bool: return s == &"metal"), "chapter 2 footsteps are metal")
	intent.set(&"move", Vector2.ZERO)
	await u.frames(20)
	gs.set("chapter", 1)
	# Landing: drop from 2 m.
	player.global_position += Vector3(0, 2.0, 0)
	await u.frames(40)
	u.data["landings"] = landings
	u.check(landings.size() >= 1 and float(landings[-1]) >= 0.2 and float(landings[-1]) <= 1.5, "a 2 m drop lands with a clamped impact")


func _probe(at: Vector3) -> Node3D:
	var p := Probe.new() as Node3D
	root.add_child(p)
	p.global_position = at
	return p


func _place(p: Node3D, target: Node3D, dist: float) -> void:
	var forward := -p.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	target.global_position = p.global_position + forward * dist


func _aim_at(p: Node3D, point: Vector3) -> void:
	var eye: Vector3 = p.call(&"eye_position")
	var to := point - eye
	p.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	p.set("pitch", pitch)
	(p.get_node("Head") as Node3D).rotation.x = pitch


func _with(dict: Dictionary, key: StringName, value: Variant) -> Dictionary:
	var copy := dict.duplicate()
	copy[key] = value
	return copy
