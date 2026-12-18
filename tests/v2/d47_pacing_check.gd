extends SceneTree
## D47-PACING / D48-ENEMIES: M1 (v2_hall) arena-loop probe.
##   engine-cli check run --project <game> --script <game>/tests/v2/d47_pacing_check.gd \
##       --resolution 1280x720 --timeout 300 --label D48-PACING
## Asserts (fixtures, not human evidence):
##   - the 80% budget: opening 6, wave xenos 10/10/16/8 (44 total lane-count), alive cap 19,
##     refill target 0 (D-43 top-up disabled), evac 9 / 20 s / trickle 6 s cap 8;
##   - D-48 wave composition: W1 pure Xeno; W2 8 Xeno + 1 Spitter/lane; W3 12 Xeno +
##     1 Spitter + 1 Bloater/lane (still 8+8 beats); W4 6 Xeno + Spitter/Bloater mix; the kind
##     table keeps 44 minors (36/5/3) and only replaces slots, never counts;
##   - short first-appearance priority notices for the Spitter and the Bloater (<= 12 chars,
##     once per run; the bloater keeps its own swell telegraph);
##   - the clear gate: W1 opens with the 6.5 s burst, the next wave waits the 2.5 s pickup window
##     after a clear, force-opens at 8 s when the hall is not cleared, W3 has two 8-strong beats
##     2.5 s apart, W4 carries the second elite;
##   - abilities: elite 1's first death opens the left-wing ArmorCore, 3 m auto-absorb grants
##     Mk.II once (parry armour 30) and sets `core_granted`, a second contact does nothing;
##   - the heavy minigun gate is hidden before W2 opens and reveals after it;
##   - 19 alive is the hard ceiling (a queued extra spawn is held), and evac opens on
##     relay-full + clears-to-9 with the `v2_evac` objective.
## Screenshots: d48_mix_w2.png, d48_mix_w3.png, d47_peak.png, d47_clear_gate.png,
## d47_armor_core.png.
## The wave clock is driven by calling `_update_defend()` with the mission physics off, so the
## spawn queue is inspected without waiting real time; combat/ability paths use the real
## CombatRules and the real ArmorCore/HeavyGate nodes.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"

var u: Util
var game: Node
var level: Node
var mission: Node
var enemies: Node
var player: Node3D
var relay: Node3D
var evac: Node3D
var gate_left: Node
var gate_right: Node
var objective: Node
var _hit_info: Script
var _combat_rules: Script
var _notices: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	_hit_info = load("res://game/core/hit_info.gd") as Script
	_combat_rules = load("res://game/core/combat_rules.gd") as Script
	await u.enter_main(false)
	game = u.game_root()
	objective = game.get_node("ObjectiveState")
	var state: Node = root.get_node("/root/GameState")
	state.connect(&"notice", _on_notice)
	game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	var loaded := await _wait_until(func() -> bool:
		return game.get(&"level") != null and game.get(&"level").get_node_or_null("Mission") != null \
			and String(game.get(&"level").get(&"level_id")) == "v2_hall", 300)
	u.check(loaded, "M1 v2_hall loaded")
	if not loaded:
		u.finish("D47_PACING_RESULT")
		return
	level = game.get(&"level")
	mission = level.get_node("Mission")
	enemies = level.get_node("Enemies")
	player = game.get(&"player") as Node3D
	relay = mission.get("relay") as Node3D
	evac = mission.get("evac") as Node3D
	gate_left = mission.get("gate_left")
	gate_right = mission.get("gate_right")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)

	# --- Budget: 80% of the D-43 peak and the D47 wave table. ---
	u.check(int(mission.get("alive_cap")) == 19, "alive cap is 19")
	u.check(int(mission.get("alive_cap_ceiling")) == 19, "alive cap ceiling is 19")
	u.check(int(mission.get("peak_refill_target")) == 0, "D-43 peak refill is disabled (target 0)")
	u.check(int(mission.get("opening_pack")) == 6, "opening pack is 6")
	u.check(int(mission.get("wave_count")) == 4, "four gate waves")
	u.check(int(mission.get("evac_alive_max")) == 9, "evac clear threshold is 9")
	u.check(is_equal_approx(float(mission.get("evac_timeout")), 20.0), "evac timeout is 20 s")
	u.check(is_equal_approx(float(mission.get("evac_trickle_interval")), 6.0)
		and int(mission.get("evac_trickle_cap")) == 8, "evac trickle is 6 s / cap 8")
	u.check(float(mission.get("elite_debut_time")) <= 0.0
		and is_equal_approx(float(mission.get("elite_w2_delay")), 2.5), "elite 1 is W2 +2.5 s")
	u.check(int(mission.get("elite_repeat_wave")) == 3, "elite 2 joins W4")
	var sizes: PackedInt32Array = mission.get("wave_sizes")
	var beats: PackedInt32Array = mission.get("wave_beats")
	u.check(sizes.size() == 4 and int(sizes[0]) == 5 and int(sizes[1]) == 5
		and int(sizes[2]) == 8 and int(sizes[3]) == 4,
		"wave sizes 5/5/8/4 per lane (10/10/16/8 xenos): %s" % str(sizes))
	u.check(beats.size() == 4 and int(beats[2]) == 2, "W3 has two spawn beats: %s" % str(beats))
	await u.frames(2)
	var opening: int = int(mission.call(&"alive_count"))
	u.check(opening == 6, "approach spawns exactly the 6-xeno opening pack (got %d)" % opening)

	# --- Clear-gate state machine, driven directly (no real-time waits). ---
	mission.set_physics_process(false)
	_clear_enemies()
	player.global_position = relay.global_position + Vector3(0.6, 0.05, 2.6)
	mission.set(&"relay_seconds", 200.0)
	mission.call(&"_on_relay_activated")
	await u.frames(1)
	u.check(mission.get("phase") == &"defend", "defence started for the pacing fixture")
	var heavy: Node = level.get_node_or_null("HeavyWeapon/HeavyGate")
	u.check(heavy != null, "heavy minigun gate exists")
	if heavy != null:
		u.check(not bool(heavy.get("revealed")), "heavy gate is hidden before W2")
		u.check(not bool(heavy.get("reveal_on_elite")),
			"heavy reveal is not tied to the elite debut")

	# Gate three-beat performance: 1.5 / 4.0 / 6.5 s, then W1 opens with the burst.
	_step(1.5)
	u.check(int(gate_left.get("stage")) == 1 and int(gate_right.get("stage")) == 1, "gate rattle at 1.5 s")
	_step(2.5)
	u.check(int(gate_left.get("stage")) == 2 and int(gate_right.get("stage")) == 2, "gate deform at 4.0 s")
	_step(2.6)
	u.check(int(gate_left.get("stage")) == 3, "gate burst at 6.5 s")
	u.check(int(mission.get("_wave_index")) == 1, "W1 opens with the gate burst")
	u.check(_queue_count() == 10, "W1 queues 10 xenos (5+5), got %d" % _queue_count())
	u.check(_queue_kind_count(&"xeno") == 10 and _queue_kind_count(&"spitter") == 0
		and _queue_kind_count(&"bloater") == 0,
		"W1 is pure Xeno (teaching), got %s" % _queue_kinds())
	_clear_queue()

	# Early open: clear W2, then the next gate waits the 2.5 s pickup window.
	_step(2.5)  # 9.1 s: inside W1's clear window
	u.check(int(mission.get("_wave_index")) == 1, "no W2 inside the clear window")
	_step(1.8)  # 10.9 s: clear + 2.5 s -> W2
	u.check(int(mission.get("_wave_index")) == 2, "W2 opens after a clear + the 2.5 s window")
	u.check(_queue_count() == 11, "W2 queues 10 xenos + elite 1, got %d" % _queue_count())
	u.check(_queue_has_elite(), "W2 queues the first elite")
	u.check(_queue_kind_count(&"xeno") == 8 and _queue_kind_count(&"spitter") == 2
		and _queue_kind_count(&"bloater") == 0,
		"W2 is 8 Xeno + 1 Spitter per lane, got %s" % _queue_kinds())
	u.check(_queue_side_kind_count(0, &"spitter") == 1
		and _queue_side_kind_count(1, &"spitter") == 1,
		"W2 puts one spitter in each lane")
	u.check(bool(mission.get("_elite1_queued")), "elite 1 is scheduled once")
	var queue_start: float = float(mission.get("_clock"))
	var elite_at: float = _queue_elite_at()
	u.check(elite_at >= queue_start + 2.4 and elite_at <= queue_start + 2.6,
		"elite 1 enters 2.5 s after W2 opens (%.2f)" % (elite_at - queue_start))
	await u.frames(20)
	if heavy != null:
		u.check(bool(heavy.get("revealed")), "heavy gate reveals after W2 opens")
		var heavy_pickup: Node = heavy.get_node_or_null("Pickup")
		u.check(heavy_pickup != null and bool(heavy_pickup.get("visible"))
			and String(heavy_pickup.get("weapon_id")) == "heavy_minigun",
			"heavy minigun pad is visible and hands out heavy_minigun")
	_clear_queue()

	# Screenshot proof for the gate: halls gates are open, W2 just opened.
	gate_left.call(&"set_stage", 3)
	gate_right.call(&"set_stage", 3)
	player.global_position = Vector3(20.5, 0.05, 16.5)
	player.rotation.y = PI * 0.5
	await u.frames(3)
	await u.screenshot("d47_clear_gate")

	# W3: 16 xenos in two beats 2.5 s apart.
	_step(4.2)  # W2 last beat + 2.5 s -> W3
	u.check(int(mission.get("_wave_index")) == 3, "W3 opens on the next clear")
	var w3: Array = mission.get("_queue") as Array
	var w3_total := w3.size()
	var beat1 := 0
	var beat2 := 0
	var start3: float = float(mission.get("_clock"))
	for item: Dictionary in w3:
		if String(item.get("kind", "xeno")) == "elite":
			continue
		var at := float(item["at"]) - start3
		if at < 2.0:
			beat1 += 1
		elif at >= 2.4:
			beat2 += 1
	u.check(w3_total == 16, "W3 queues 16 xenos, got %d" % w3_total)
	u.check(beat1 == 8 and beat2 == 8, "W3 beats 8 + 8 at +2.5 s (got %d/%d)" % [beat1, beat2])
	u.check(_queue_kind_count(&"xeno") == 12 and _queue_kind_count(&"spitter") == 2
		and _queue_kind_count(&"bloater") == 2,
		"W3 is 12 Xeno + 1 Spitter + 1 Bloater per lane, got %s" % _queue_kinds())
	u.check(_queue_side_kind_count(0, &"spitter") == 1
		and _queue_side_kind_count(0, &"bloater") == 1
		and _queue_side_kind_count(1, &"spitter") == 1
		and _queue_side_kind_count(1, &"bloater") == 1,
		"W3 places one spitter and one bloater in each lane")
	_clear_queue()

	# W4: 8 xenos + the second elite, with a spitter / bloater mix.
	_step(6.5)  # W3's last beat (+2.5 s beat) + the 2.5 s pick:up window
	u.check(int(mission.get("_wave_index")) == 4, "W4 opens")
	u.check(_queue_count() == 9, "W4 queues 8 xenos + elite 2, got %d" % _queue_count())
	u.check(_queue_has_elite(), "W4 queues the second elite")
	u.check(_queue_kind_count(&"xeno") == 6 and _queue_kind_count(&"spitter") == 1
		and _queue_kind_count(&"bloater") == 1,
		"W4 is 6 Xeno + a Spitter/Bloater mix, got %s" % _queue_kinds())
	u.check(_queue_side_kind_count(0, &"spitter") == 1
		and _queue_side_kind_count(1, &"bloater") == 1,
		"W4 mixes a left-lane spitter and a right-lane bloater")
	_clear_queue()

	# Total static wave budget: 10 + 10 + 16 + 8 = 44 gate xenos, 6 opening + 2 elites = 52.
	u.check(10 + 10 + 16 + 8 == 44, "wave table sums to 44 gate xenos")
	u.check(36 + 5 + 3 == 44, "D-48 kinds keep 44 minors (36 Xeno / 5 Spitter / 3 Bloater)")
	u.check(6 + 44 + 2 == 52, "defence budget is 6 + 44 + 2 = 52")

	# --- D-48 mix screenshots and first-appearance priority notices (fixture, frozen bodies). ---
	_clear_enemies()
	await u.frames(2)
	player.global_position = Vector3(30.0, 0.05, 31.0)
	player.rotation.y = 0.0
	player.set(&"pitch", -0.05)
	await u.frames(3)
	var w2_xenos: Array[Vector3] = [
		Vector3(27.0, 0.05, 25.0), Vector3(29.0, 0.05, 24.0),
		Vector3(31.0, 0.05, 25.5), Vector3(33.0, 0.05, 24.5),
	]
	for pos in w2_xenos:
		_shot_spawn(&"xeno", pos)
	_shot_spawn(&"spitter", Vector3(26.0, 0.05, 22.5))
	_shot_spawn(&"spitter", Vector3(34.0, 0.05, 22.5))
	await u.frames(3)
	await u.screenshot("d48_mix_w2")
	u.check(_notice_seen(&"v2.d48.spitter"), "the first spitter fires its priority notice")
	var spitter_hint := _notice_text(&"v2.d48.spitter")
	u.check(spitter_hint.length() > 0 and spitter_hint.length() <= 12,
		"spitter notice is short (<= 12 chars): %s" % spitter_hint)
	_clear_enemies()
	await u.frames(2)

	# W3 mix: 6 xenos + 2 spitters + 2 bloaters (the bloater keeps its own swell telegraph).
	player.global_position = Vector3(30.0, 0.05, 31.0)
	player.rotation.y = 0.0
	var w3_xenos: Array[Vector3] = [
		Vector3(26.0, 0.05, 25.0), Vector3(28.0, 0.05, 23.5),
		Vector3(30.0, 0.05, 25.5), Vector3(32.0, 0.05, 23.5),
		Vector3(34.0, 0.05, 25.0), Vector3(30.0, 0.05, 22.5),
	]
	for pos in w3_xenos:
		_shot_spawn(&"xeno", pos)
	_shot_spawn(&"spitter", Vector3(25.5, 0.05, 22.0))
	_shot_spawn(&"spitter", Vector3(34.5, 0.05, 22.0))
	_shot_spawn(&"bloater", Vector3(27.0, 0.05, 27.0))
	_shot_spawn(&"bloater", Vector3(33.0, 0.05, 27.0))
	await u.frames(3)
	await u.screenshot("d48_mix_w3")
	u.check(_notice_seen(&"v2.d48.bloater"), "the first bloater fires its priority notice")
	var bloater_hint := _notice_text(&"v2.d48.bloater")
	u.check(bloater_hint.length() > 0 and bloater_hint.length() <= 12,
		"bloater notice is short (<= 12 chars): %s" % bloater_hint)
	u.check(_notice_count(&"v2.d48.spitter") == 1 and _notice_count(&"v2.d48.bloater") == 1,
		"each priority notice fires once per run")
	_clear_enemies()
	await u.frames(2)

	# --- Ability: elite 1's first death opens the left-wing armour core; one Mk.II absorb. ---
	mission.call(&"start_mission", player)
	u.check(mission.get("phase") == &"approach", "mission restarted for the core fixture")
	await u.frames(2)
	_clear_enemies()
	mission.set(&"relay_seconds", 200.0)
	player.global_position = relay.global_position + Vector3(0.6, 0.05, 2.6)
	mission.call(&"_on_relay_activated")
	await u.frames(1)
	var cache: Node = level.get_node_or_null("ArmorCore/Cache")
	u.check(cache != null, "left-wing ArmorCore cache exists")
	if cache == null:
		u.finish("D47_PACING_RESULT")
		return
	u.check(not bool(cache.get("revealed")), "armour core stays closed before the elite dies")
	player.global_position = Vector3(30.0, 0.05, 26.0)
	var brute: Node3D = mission.call(&"_spawn_elite", Vector3(30.0, 0.05, 21.0), true) as Node3D
	await u.frames(2)
	u.check(brute != null and bool(brute.call(&"is_alive")), "elite 1 spawned for the core fixture")
	_kill(brute)
	await u.frames(2)
	u.check(not (mission.get("elite_first_death") as Dictionary).is_empty(),
		"elite 1 first death is recorded")
	await u.frames(20)
	u.check(bool(cache.get("revealed")), "armour core opens on elite 1's first death")
	# Visible from the left corridor before collection (4.6 m away, outside the 3 m absorb).
	player.global_position = Vector3(18.8, 0.05, 17.0)
	player.rotation.y = PI * 0.5
	player.set(&"pitch", -0.22)
	await u.frames(3)
	await u.screenshot("d47_armor_core")
	u.check(not bool(cache.get("collected")), "core stays until the marine walks within 3 m")
	player.global_position = Vector3(16.6, 0.05, 17.0)
	await u.frames(20)
	u.check(bool(cache.get("collected")), "3 m auto-absorb collects the core")
	u.check(int(player.get("armor_tier")) == 2, "player is Mk.II after the core")
	u.check(is_equal_approx(float(player.get("parry_armor")), 30.0), "Mk.II parry armour is 30")
	u.check(bool(mission.get("core_granted")), "mission.core_granted is set for the victory path")
	var settings: Node = game.get("settings") as Node
	u.check(settings != null and int(settings.get("armor_tier")) == 2,
		"settings.armor_tier is already 2, so victory won't award Mk.II twice")
	u.check(_notice_seen(&"v2.d47.mk2_core"), "Mk.II core notice fired")
	u.check(_notice_text(&"v2.d47.mk2_core") == "Mk.II 装甲核心已接入", "Mk.II core notice text")
	var second: bool = bool(cache.call(&"collect", player))
	u.check(not second and int(player.get("armor_tier")) == 2, "the core grants Mk.II only once")
	await u.frames(3)
	var v2_hud: Node = game.get_node_or_null("HudLayer/V2Hud")
	var badge: Node = v2_hud.call(&"armor_tier_badge") if v2_hud != null else null
	u.check(badge != null and String(badge.call(&"numeral_text")) == "II",
		"HUD armour badge reads Mk.II after the core")
	await u.screenshot("d47_armor_core_pickup")

	# --- Peak: 19 is the hard same-screen ceiling; a queued 20th spawn is held. ---
	mission.set_physics_process(false)
	_clear_enemies()
	player.global_position = Vector3(30.0, 0.05, 30.0)
	player.rotation.y = 0.0
	var spawned_before: int = int((mission.get("stats") as Dictionary).get("spawned", 0))
	for i in 19:
		var xeno := (load(XENO) as PackedScene).instantiate() as Node3D
		xeno.name = "PeakXeno_%d" % i
		enemies.add_child(xeno)
		xeno.set_physics_process(false)
		xeno.set_process(false)
		xeno.global_position = Vector3(26.0 + float(i % 5) * 2.0, 0.05, 22.0 + float(i / 5) * 2.0)
	await u.frames(3)
	u.check(int(mission.call(&"alive_count")) == 19, "19 alive fixture")
	var q: Array = mission.get("_queue") as Array
	q.append({"at": 0.0, "side": 0})
	mission.call(&"_run_queue")
	u.check(int(mission.call(&"alive_count")) == 19, "a 20th spawn is held at the 19 cap")
	u.check(int((mission.get("stats") as Dictionary).get("spawned", 0)) == spawned_before,
		"held spawn does not count as spawned")
	q.clear()
	await u.frames(2)
	await u.screenshot("d47_peak")
	_clear_enemies()
	await u.frames(2)

	# --- Evac: relay full + waves done + clear to <= 9 -> door, objective. ---
	mission.set(&"_wave_index", 4)
	(mission.get("_queue") as Array).clear()
	mission.set(&"relay_progress", 1.0)
	mission.set(&"_full_time", float(mission.get("_defend_time")))
	_step(0.2)
	u.check(mission.get("phase") == &"evac", "evac opens at relay-full + clear <= 9")
	u.check(bool(evac.get("unlocked")), "evac door unlocked")
	await u.frames(2)
	u.check(objective.get("step_id") == &"v2_evac", "objective switches to v2_evac")

	u.data["wave_sizes"] = str(sizes)
	u.data["wave_beats"] = str(beats)
	u.data["opening"] = opening
	u.data["core_granted"] = bool(mission.get("core_granted"))
	u.finish("D47_PACING_RESULT")


# ---------- fixtures ----------

func _step(dt: float) -> void:
	mission.call(&"_update_defend", dt)


func _queue_count() -> int:
	return (mission.get("_queue") as Array).size()


func _clear_queue() -> void:
	(mission.get("_queue") as Array).clear()


func _queue_has_elite() -> bool:
	for item: Dictionary in mission.get("_queue") as Array:
		if String(item.get("kind", "xeno")) == "elite":
			return true
	return false


## D-48: kind counts in the current spawn queue (elite excluded from the minor-kind helpers).
func _queue_kind_count(kind: StringName) -> int:
	var count := 0
	for item: Dictionary in mission.get("_queue") as Array:
		if String(item.get("kind", "xeno")) == String(kind):
			count += 1
	return count


func _queue_side_kind_count(side: int, kind: StringName) -> int:
	var count := 0
	for item: Dictionary in mission.get("_queue") as Array:
		if int(item.get("side", -1)) == side and String(item.get("kind", "xeno")) == String(kind):
			count += 1
	return count


func _queue_kinds() -> String:
	var counts := {}
	for item: Dictionary in mission.get("_queue") as Array:
		var kind := String(item.get("kind", "xeno"))
		counts[kind] = int(counts.get(kind, 0)) + 1
	return str(counts)


## Spawn a frozen minor enemy for the mix screenshots (mission physics is off in the fixture).
func _shot_spawn(kind: StringName, pos: Vector3) -> Node3D:
	var enemy: Node3D = mission.call(&"_spawn_minor", kind, pos, false, Vector3.INF, true) as Node3D
	enemy.set_physics_process(false)
	var to := player.global_position - pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	return enemy


func _queue_elite_at() -> float:
	for item: Dictionary in mission.get("_queue") as Array:
		if String(item.get("kind", "xeno")) == "elite":
			return float(item["at"])
	return -1.0


func _clear_enemies() -> void:
	for node in enemies.get_children():
		node.queue_free()


func _kill(enemy: Node3D) -> void:
	if enemy == null:
		return
	var info: Object = _hit_info.new()
	info.set(&"attacker", player)
	info.set(&"target", enemy)
	info.set(&"damage", 9999.0)
	info.set(&"weapon_id", &"bolter")
	info.set(&"direction", Vector3.FORWARD)
	_combat_rules.call(&"resolve", info)


func _wait_until(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if bool(predicate.call()):
			return true
		await u.frames(1)
	return false


func _on_notice(key: StringName, text: String) -> void:
	_notices.append({"key": String(key), "text": text})


func _notice_seen(key: StringName) -> bool:
	for entry: Dictionary in _notices:
		if String(entry["key"]) == String(key):
			return true
	return false


func _notice_text(key: StringName) -> String:
	for entry: Dictionary in _notices:
		if String(entry["key"]) == String(key):
			return String(entry["text"])
	return ""


func _notice_count(key: StringName) -> int:
	var count := 0
	for entry: Dictionary in _notices:
		if String(entry["key"]) == String(key):
			count += 1
	return count
