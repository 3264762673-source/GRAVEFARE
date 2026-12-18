extends "res://tests/v2/d43_spawn_check.gd"
## D54-AC step 4: tests/v2/d43_spawn_check.gd unchanged (same file on the baseline fb26ef32 and
## after D-54), plus the average frame time of its swarm defence sample. Copy this file into the
## baseline tree and run both sides on the same machine at 1280x720, rendered:
##   engine-cli check run --project <game> --script res://tests/d54/ac_spawn_frames.gd \
##       --resolution 1280x720 --timeout 400 [--realtime] --label D54-AC-SPAWN-<side>
## Prints `D54_AC_SPAWN_FRAMES avg=.. p50=.. p95=.. p99=.. max=.. over50=.. frames=..` and the
## parent's D43_SPAWN_RESULT marker (its gameplay checks are not part of this comparison).


func _frame_stats(source: PackedFloat32Array) -> Dictionary:
	var d: Dictionary = super._frame_stats(source)
	var total: float = 0.0
	for v: float in source:
		total += v
	d["avg"] = snappedf(total / maxf(1.0, float(source.size())), 0.01)
	print("D54_AC_SPAWN_FRAMES avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f over50=%d frames=%d" % [
		float(d.get("avg", 0.0)), float(d.get("p50", 0.0)), float(d.get("p95", 0.0)),
		float(d.get("p99", 0.0)), float(d.get("max", 0.0)), int(d.get("over_50ms", 0)),
		int(d.get("frames", 0))])
	return d
