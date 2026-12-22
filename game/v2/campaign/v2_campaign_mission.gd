class_name V2CampaignMission
extends Resource
## One mission of the V2 campaign (docs/design_v2.md §15.2): stable id, scene path, display name
## (i18n key + default Chinese text) and the par time the end-screen rating compares against.

## Stable mission id; also the key of the best time in GameSettings `[progress] campaign_best`.
@export var id: StringName = &""
@export_file("*.tscn") var scene_path: String = ""
## i18n key of the mission name (for example "v2.campaign.m1.name").
@export var name_key: String = ""
## Default (Chinese) mission name when the catalog has no translation.
@export var name_default: String = ""
## Par time in seconds: the rating's time bands are multiples of it (agent default from §15.2).
@export var par_time: float = 240.0


## Localised mission name.
func display_name() -> String:
	return GameText.text(name_key, name_default, {}) if not name_key.is_empty() else name_default


## True when the mission scene exists in this build (M2 / M3 may still be in production).
func available() -> bool:
	return not scene_path.is_empty() and ResourceLoader.exists(scene_path)
