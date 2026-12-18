class_name LevelResults
extends RefCounted
## Results maths for the end-of-level screen (design.md 胜利): kill, secret and treasure ratios,
## time against par, rating S/A/B/C and final score. Pure function of the stats snapshot.


static func ratio(done: int, total: int) -> float:
	if total <= 0:
		return 1.0
	return clampf(float(done) / float(total), 0.0, 1.0)


## Rating rules: average of the three ratios plus a time factor (1 at or under par, falling to 0
## at twice par), weighted 3:1. S >= 0.9, A >= 0.75, B >= 0.5, otherwise C.
static func compute(stats: Dictionary, par_time: float) -> Dictionary:
	var kill_ratio := ratio(int(stats.get("kills", 0)), int(stats.get("kills_total", 0)))
	var secret_ratio := ratio(int(stats.get("secrets", 0)), int(stats.get("secrets_total", 0)))
	var treasure_ratio := ratio(int(stats.get("treasure", 0)), int(stats.get("treasure_total", 0)))
	var time: float = float(stats.get("time", 0.0))
	var time_factor := 1.0
	if par_time > 0.0 and time > par_time:
		time_factor = clampf(1.0 - (time - par_time) / par_time, 0.0, 1.0)
	var collection := (kill_ratio + secret_ratio + treasure_ratio) / 3.0
	var total := collection * 0.75 + time_factor * 0.25
	var rating := "C"
	if total >= 0.9:
		rating = "S"
	elif total >= 0.75:
		rating = "A"
	elif total >= 0.5:
		rating = "B"
	var time_bonus := int(maxf(0.0, par_time - time) * 10.0)
	return {
		"kill_ratio": kill_ratio,
		"secret_ratio": secret_ratio,
		"treasure_ratio": treasure_ratio,
		"time": time,
		"par_time": par_time,
		"time_factor": time_factor,
		"total": total,
		"rating": rating,
		"score": int(stats.get("score", 0)) + time_bonus,
		"time_bonus": time_bonus,
	}
