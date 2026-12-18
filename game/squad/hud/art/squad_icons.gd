extends RefCounted
## HUD icon catalog for the hero-squad HUDs (SQ-UIART).
##
## Source sheets: docs/art/icons/squad_icons_sheet_a.png / _b.png (image_generate, records in the
## same-name .json), sliced by tools/squad_icon_slice.gd into one 128 px transparent PNG per icon
## (res://ui/icons/squad/<name>.png) plus res://ui/icons/squad/atlas.png (8 x 4 cells of 128 px).
## atlas.json records each icon's pixel rect and UV rect; ORDER below is the same cell order, so
## icon(name) returns an AtlasTexture whose region is that UV rect without reading JSON at runtime.

const ATLAS_PATH := "res://ui/icons/squad/atlas.png"
const CELL := 128
const COLUMNS := 8
const ORDER: Array[StringName] = [
	&"root_slash", &"root_cannon", &"root_charge", &"root_firewall",
	&"root_slam", &"sudo_bolt", &"sudo_kunai", &"sudo_blink",
	&"sudo_trap", &"sudo_mark", &"daemon_minigun", &"daemon_rocket",
	&"daemon_turret", &"daemon_wall", &"daemon_orbital", &"patch_bolt",
	&"patch_hammer", &"patch_shield", &"patch_judgment", &"patch_descent",
	&"coin", &"level", &"crate", &"skull",
	&"timer", &"arrow", &"health", &"shield",
	&"burst", &"jump", &"interact", &"objective",
]
## Skill ids without their own drawing reuse the closest icon.
const ALIAS := {
	&"patch_form": &"patch_hammer",
	&"patch_leap": &"jump",
}

static var _cache: Dictionary = {}


## Atlas region texture for an icon or skill id, or null when unknown.
static func icon(id: StringName) -> Texture2D:
	var key: StringName = ALIAS.get(id, id)
	if _cache.has(key):
		return _cache[key]
	var index: int = ORDER.find(key)
	if index < 0 or not ResourceLoader.exists(ATLAS_PATH):
		return null
	var tex := AtlasTexture.new()
	tex.atlas = load(ATLAS_PATH) as Texture2D
	tex.region = uv_rect(key)
	_cache[key] = tex
	return tex


## Pixel rect of an icon cell in atlas.png (same numbers as atlas.json "rect").
static func uv_rect(id: StringName) -> Rect2:
	var index: int = ORDER.find(ALIAS.get(id, id))
	if index < 0:
		return Rect2()
	return Rect2((index % COLUMNS) * CELL, (index / COLUMNS) * CELL, CELL, CELL)


## Icon of a hero skill slot (&"primary", &"secondary", &"mobility", &"utility", &"burst").
static func skill_icon(hero: Node, slot: StringName) -> Texture2D:
	if hero == null or not is_instance_valid(hero):
		return null
	var data: Resource = hero.get(&"data") as Resource
	if data == null:
		return null
	var id: Variant = data.get(StringName("%s_id" % slot))
	if id == null:
		return null
	return icon(StringName(str(id)))
