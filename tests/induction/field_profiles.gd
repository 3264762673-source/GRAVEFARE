extends SceneTree
## Reproduces the transition from an existing campaign to an isolated legacy
## fixture. Never load or write the actual user settings.

const Util := preload("res://tests/doom/check_util.gd")
const OLD := "res://tmp/oath/profiles/progress.cfg"
const EMPTY := "res://tmp/oath/profiles/fresh.cfg"


func _initialize() -> void:
	var u := Util.new(self)
	u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/profiles")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var old := ConfigFile.new()
	old.set_value("meta", "version", 1)
	old.set_value("progress", "training_done", true)
	old.set_value("progress", "campaign_unlocked", 5)
	old.set_value("progress", "armor_tier", 5)
	old.set_value("progress", "armor_tier_seen", 4)
	old.set_value("progress", "campaign_best", {"v2_hall": 92.7})
	old.set_value("other", "note", "previous")
	u.check(old.save(OLD) == OK, "isolated old file")
	var digest: String = FileAccess.get_sha256(OLD)
	var fresh := ConfigFile.new()
	fresh.set_value("meta", "version", 1)
	fresh.set_value("custom", "keep", "present")
	u.check(fresh.save(EMPTY) == OK, "isolated fresh file")
	var settings: Node = load("res://game/hud/game_settings.gd").new()
	settings.path = OLD
	settings.load_settings()
	u.check(settings.training_done and settings.campaign_unlocked == 5, "old progress loaded")
	u.check(settings.armor_tier == 5 and settings.armor_tier_seen == 4, "old equipment loaded")
	u.check(settings.campaign_best.size() == 1, "old score loaded")
	settings.path = EMPTY
	settings.load_settings()
	u.check(not settings.training_done and settings.campaign_unlocked == 1, "fresh profile has first mission")
	u.check(settings.armor_tier == 1 and settings.armor_tier_seen == 1, "fresh equipment")
	u.check(settings.campaign_best.is_empty(), "empty scores")
	settings.save_settings()
	var verify := ConfigFile.new()
	u.check(verify.load(EMPTY) == OK, "can re-open new profile")
	u.check(verify.get_value("custom", "keep", "") == "present", "unknown fields survive in same file")
	u.check(not verify.has_section("other"), "unknown fields cannot travel between files")
	u.check(FileAccess.get_sha256(OLD) == digest, "old file unchanged")
	settings.path = OLD
	settings.load_settings()
	u.check(settings.training_done and settings.campaign_unlocked == 5, "old unlock restored")
	u.check(is_equal_approx(settings.campaign_best_time(&"v2_hall"), 92.7), "old best restored")
	settings.free()
	u.finish("FIELD_PROFILES_RESULT")
