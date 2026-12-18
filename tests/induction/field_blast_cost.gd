extends SceneTree
## Render a repeatable 400 ms slice of a close blast. Measure wall time
## between draws without image readback. Run on a real renderer, uncapped.

const Util = preload("res://tests/doom/check_util.gd")
const PROBE: String = "res://tests/induction/field_blast_lab.tscn"
const BANK: String = "res://effects/grey_blast/GreyBlast.tscn"
const CYCLE: int = 24
const FRAMES: int = 192
const TRIANGLES: Dictionary = { &"low": 66, &"medium": 104, &"high": 160 }

var u: Object
var _bank: Node3D
var _salt: MultiMeshInstance3D
var _rows: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless":
		u.check(false, "this probe needs a real renderer")
		u.finish("FIELD_BLAST_COST_RESULT")
		return
	var lab: Node3D = load(PROBE).instantiate()
	root.add_child(lab)
	lab.get_node("Camera").look_at(Vector3.ZERO)
	_bank = load(BANK).instantiate()
	lab.add_child(_bank)
	_salt = _bank.get_node("ProofSalt")
	_layout()
	await _measure(&"low", 0, 0)
	for tier: StringName in [&"low", &"medium", &"high"]:
		await _measure(tier, 1, 0)
		await _measure(tier, 3, 0)
	await _measure(&"high", 3, 24)
	await _measure(&"low", 0, 0)
	u.data["rows"] = _rows
	u.data["view"] = str(root.size)
	u.data["frames"] = FRAMES
	u.finish("FIELD_BLAST_COST_RESULT")


func _layout() -> void:
	var mm: MultiMesh = _salt.multimesh.duplicate()
	mm.instance_count = 24
	var surface := Basis(Vector3.RIGHT, -PI * 0.5).scaled(Vector3(2.35, 2.35, 1.0))
	for i: int in mm.instance_count:
		var spot := Vector3(float(i % 6) * 1.1 - 2.75, -0.68, -float(i / 6) * 1.1)
		mm.set_instance_transform(i, Transform3D(surface, spot))
		mm.set_instance_custom_data(i, Color(float(i) / 24.0, 1, 0, 0))
	_salt.multimesh = mm


func _measure(tier: StringName, count: int, marks: int) -> void:
	var times: Array[float] = []
	var calls: int = 0
	var prims: int = 0
	var over_60: int = 0
	var cost: int = 0
	var previous: int = 0
	_salt.visible = marks > 0
	_salt.multimesh.visible_instance_count = marks
	var slots: Array[Node3D] = _bank.slots
	for jet: Node3D in slots:
		jet.quality(tier)
	for tick: int in FRAMES + CYCLE * 2:
		var start: int = Time.get_ticks_usec()
		for i: int in count:
			var jet: Node3D = slots[i]
			if tick % CYCLE == 0:
				var at := Vector3((float(i) - (count - 1) * 0.5) * 0.51, 0.0, 0.0)
				jet.play(at, 3.5, 1.1, 0.34, 4559 + i * 3271)
				jet.set_process(false)
			jet._process(1.0 / 60.0)
		var step_usec: int = Time.get_ticks_usec() - start
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		if tick >= CYCLE * 2:
			var ms: float = float(now - previous) * 0.001
			times.append(ms)
			cost += step_usec
			if ms > 1000.0 / 60.0:
				over_60 += 1
			(
					calls
			) = maxi(
					calls,
					root.get_render_info(
							Viewport.RENDER_INFO_TYPE_VISIBLE,
							Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
					)
			)
			(
					prims
			) = maxi(
					prims,
					root.get_render_info(
							Viewport.RENDER_INFO_TYPE_VISIBLE,
							Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
					)
			)
		previous = now
	for jet: Node3D in slots:
		jet.stop()
	times.sort()
	var name: String = "%s_%d_%d" % [tier, count, marks]
	u.check(calls == count + int(marks > 0), "draw budget " + name)
	u.check(prims == count * int(TRIANGLES[tier]) + 2 * marks, "triangle budget " + name)
	_rows.append(
			{
				"case": name,
				"draws": calls,
				"triangles": prims,
				"p50_ms": snappedf(times[FRAMES / 2], 0.001),
				"p95_ms": snappedf(times[ceili(0.95 * FRAMES) - 1], 0.001),
				"max_ms": snappedf(times.back(), 0.001),
				"over_16ms67": over_60,
				"script_mean_us": snappedf(float(cost) / FRAMES, 0.01),
			}
	)
