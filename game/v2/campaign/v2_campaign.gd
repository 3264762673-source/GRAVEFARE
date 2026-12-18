class_name V2Campaign
extends Resource
## V2 three-mission campaign table (docs/design_v2.md §15.2, docs/plan.md D-40 "战役").
## Missions are played in order; a mission whose scene does not exist yet is shown as
## "in production" and skipped when continuing or advancing. The end-screen rating rules live here
## as exported numbers so the creator can tune them in the inspector (campaign.tres).
##
## Rating (S/A/B/C): the best grade whose time band AND damage limit both hold.
##   S: time <= par * s_time_ratio and damage_taken <= s_damage_max
##   A: time <= par * a_time_ratio and damage_taken <= a_damage_max
##   B: time <= par * b_time_ratio and damage_taken <= b_damage_max
##   C: everything else

@export var missions: Array[V2CampaignMission] = []
@export_group("Rating")
@export var s_time_ratio: float = 1.0
@export var a_time_ratio: float = 1.5
@export var b_time_ratio: float = 2.25
@export var s_damage_max: float = 200.0
@export var a_damage_max: float = 500.0
@export var b_damage_max: float = 1000.0


func count() -> int:
	return missions.size()


func mission(index: int) -> V2CampaignMission:
	return missions[index] if index >= 0 and index < missions.size() else null


func available(index: int) -> bool:
	var m := mission(index)
	return m != null and m.available()


## Index of the mission whose scene is `path`; -1 when the scene is not a campaign mission.
func index_of_path(path: String) -> int:
	for i in missions.size():
		if missions[i] != null and missions[i].scene_path == path:
			return i
	return -1


func index_of_id(mission_id: StringName) -> int:
	for i in missions.size():
		if missions[i] != null and missions[i].id == mission_id:
			return i
	return -1


## Next existing mission after `index` (missing scenes are skipped); -1 when there is none.
func next_available(index: int) -> int:
	for i in range(index + 1, missions.size()):
		if available(i):
			return i
	return -1


## Continue target for `unlocked` (1-based highest unlocked mission): the furthest unlocked mission
## that exists; 0 when none of the unlocked missions exist.
func continue_index(unlocked: int) -> int:
	for i in range(mini(unlocked, missions.size()) - 1, -1, -1):
		if available(i):
			return i
	return 0


## 1-based unlock level after winning mission `index`: the next existing mission (missing scenes
## are skipped, so "next" and "continue" agree), else simply the following mission number.
func unlock_after_win(index: int) -> int:
	var next := next_available(index)
	return clampi((next + 1) if next >= 0 else index + 2, 1, maxi(1, missions.size()))


## S / A / B / C for a finished run of mission `index` (see the class comment).
func rating(index: int, stats: Dictionary) -> String:
	var m := mission(index)
	var par: float = m.par_time if m != null and m.par_time > 0.0 else 240.0
	var time := float(stats.get("time", 0.0))
	var damage := float(stats.get("damage_taken", 0.0))
	if time <= par * s_time_ratio and damage <= s_damage_max:
		return "S"
	if time <= par * a_time_ratio and damage <= a_damage_max:
		return "A"
	if time <= par * b_time_ratio and damage <= b_damage_max:
		return "B"
	return "C"
