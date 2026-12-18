extends SceneTree
## D40-CHAIN: split a level-switch call (load / instantiate / free / start_level with a cached
## scene) for M2 and M3, to locate the >500 ms synchronous switch.
## Run: engine-cli check run --project <game> --script <game>/tests/v2/v2_chain_switch_probe.gd

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u: Util = Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var out := {}
	# Time M2's enter-tree work piece by piece (level _ready vs mission start).
	var m2 := load("res://game/v2/reliquary/V2Reliquary.tscn") as PackedScene
	var probe := m2.instantiate()
	var t_ready0 := Time.get_ticks_usec()
	var holder := Node3D.new()
	root.add_child(holder)
	holder.add_child(probe)
	var t_ready1 := Time.get_ticks_usec()
	var mission: Node = probe.get_node("Mission")
	var player: Node = game.get("player")
	# Individual pieces of start_mission's synchronous work.
	var tl0 := Time.get_ticks_usec()
	var brute := load("res://game/v2/enemies/XenoBrute.tscn")
	var tl1 := Time.get_ticks_usec()
	var prewarm_script := load("res://game/v2/foundry/monster_prewarm.gd")
	var prewarm_scene := load("res://game/v2/foundry/FoundryPrewarm.tscn")
	var tl2 := Time.get_ticks_usec()
	out["m2_loads"] = {
		"brute_scene_ms": (tl1 - tl0) / 1000.0,
		"prewarm_script_scene_ms": (tl2 - tl1) / 1000.0,
		"held": [brute != null, prewarm_script != null, prewarm_scene != null],
	}
	var t_start0 := Time.get_ticks_usec()
	mission.call(&"start_mission", player)
	var t_start1 := Time.get_ticks_usec()
	for i in 5:
		await process_frame
	var t_free0 := Time.get_ticks_usec()
	holder.free()
	var t_free1 := Time.get_ticks_usec()
	out["m2_parts"] = {
		"enter_tree_ready_ms": (t_ready1 - t_ready0) / 1000.0,
		"start_mission_ms": (t_start1 - t_start0) / 1000.0,
		"free_ms": (t_free1 - t_free0) / 1000.0,
	}
	for i in 10:
		await process_frame
	for path: String in ["res://game/v2/reliquary/V2Reliquary.tscn", "res://game/v2/bastion/V2Bastion.tscn"]:
		var t0 := Time.get_ticks_usec()
		var scene := load(path) as PackedScene
		var t1 := Time.get_ticks_usec()
		var inst := scene.instantiate()
		var t2 := Time.get_ticks_usec()
		inst.free()
		var t3 := Time.get_ticks_usec()
		game.call(&"start_level", scene, false)
		var t4 := Time.get_ticks_usec()
		for i in 20:
			await process_frame
		out[path.get_file()] = {
			"load_ms": (t1 - t0) / 1000.0,
			"instantiate_ms": (t2 - t1) / 1000.0,
			"free_ms": (t3 - t2) / 1000.0,
			"start_level_cached_ms": (t4 - t3) / 1000.0,
		}
	print("V2_CHAIN_SWITCH %s" % str(out))
	u.data["split"] = out
	u.finish("V2_CHAIN_SWITCH_RESULT")
	quit()
