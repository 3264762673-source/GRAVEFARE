extends VBoxContainer
## Post-level breakdown under the four ratios: how the collection/time split produced the score,
## and one concrete suggestion for the next attempt. Display only: it reads the dictionary that
## LevelResults.compute already returned and never recalculates or changes its numbers.

@onready var _weights: Label = %WeightsLine
@onready var _score: Label = %ScoreLine
@onready var _advice: Label = %AdviceLine


## Weakest-axis branches, in a fixed tie order (kills, secrets, treasure, time). A tie keeps the
## earlier axis so the same results always produce the same suggestion.
static func branch_for(results: Dictionary) -> StringName:
	var worst := 1.0 - float(results.get("kill_ratio", 1.0))
	var branch: StringName = &"kills"
	var secret_gap := 1.0 - float(results.get("secret_ratio", 1.0))
	if secret_gap > worst:
		worst = secret_gap
		branch = &"secrets"
	var treasure_gap := 1.0 - float(results.get("treasure_ratio", 1.0))
	if treasure_gap > worst:
		worst = treasure_gap
		branch = &"treasure"
	var time_gap := 1.0 - float(results.get("time_factor", 1.0))
	if time_gap > worst:
		worst = time_gap
		branch = &"time"
	# Everything already at or above 95%: no single weakness worth calling out.
	if worst < 0.05:
		return &"clean"
	return branch


static func advice_text(results: Dictionary) -> String:
	match branch_for(results):
		&"kills":
			return GameText.text("results.advice.kills", "Tip: next run, clear an area when you hear gunfire before moving on.", {})
		&"secrets":
			return GameText.text("results.advice.secrets", "Tip: you missed the secret room. Hug the walls and look for breakable fake walls.", {})
		&"treasure":
			return GameText.text("results.advice.treasure", "Tip: treasure missed. Sweep the corners again once the enemies are down.", {})
		&"time":
			return GameText.text("results.advice.time", "Tip: your route wandered. Head straight for the exit, then double back to collect.", {})
	return GameText.text("results.advice.clean", "Tip: nearly everything collected on this floor — keep this pace.", {})


func present(results: Dictionary) -> void:
	var kill := float(results.get("kill_ratio", 1.0))
	var secret := float(results.get("secret_ratio", 1.0))
	var treasure := float(results.get("treasure_ratio", 1.0))
	var collection := (kill + secret + treasure) / 3.0
	var time_factor := float(results.get("time_factor", 1.0))
	_weights.text = GameText.text(
			"results.weights",
			"Collection {collection}% (weight 75%) · time factor {time}% (weight 25%)",
			{
				"collection": "%d" % roundi(collection * 100.0),
				"time": "%d" % roundi(time_factor * 100.0),
			}
	)
	var total := int(results.get("score", 0))
	var bonus := int(results.get("time_bonus", 0))
	_score.text = GameText.text(
			"results.score_split",
			"Base {base} + time bonus {bonus} = total {total}",
			{
				"base": maxi(total - bonus, 0),
				"bonus": bonus,
				"total": total,
			}
	)
	_advice.text = advice_text(results)
	visible = true


## Instance-callable form of branch_for, for checks and callers that hold the node.
func weakest_branch(results: Dictionary) -> StringName:
	return branch_for(results)


func weights_text() -> String:
	return _weights.text


func score_text() -> String:
	return _score.text


func advice_line() -> String:
	return _advice.text
