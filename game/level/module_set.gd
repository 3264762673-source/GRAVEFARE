class_name ModuleSet
extends Resource
## Which scene the level generator places for each map element. One resource per chapter, so
## placeholder modules can be swapped for final ones without touching the generator.

@export_group("Structure")
@export var floor_tile: PackedScene
@export var ceiling_tile: PackedScene
## Default wall face ('#').
@export var wall: PackedScene
## Every `wall_alt_every`-th wall face uses this variant (0 disables).
@export var wall_alt: PackedScene
@export var wall_alt_every: int = 5
## CRT wall panel ('=').
@export var wall_crt: PackedScene
## Observation window wall ('W').
@export var wall_window: PackedScene
## Door frame placed in the middle of every door cell (two-sided).
@export var door_frame: PackedScene
@export var door: PackedScene
@export var door_red: PackedScene
@export var door_blue: PackedScene
@export var secret_wall: PackedScene
@export var ceiling_light: PackedScene
## Flickering corridor lamp for 'L' anchors (chapter 2); falls back to ceiling_light.
@export var flicker_light: PackedScene
## Place a ceiling light on walkable cells where col % spacing == offset and row % spacing == offset.
@export var light_spacing: int = 3
@export var light_offset: int = 2

@export_group("Actors")
## Map symbol (one character) -> scene placed at that cell's centre. Symbols without a scene
## still get an anchor marker, so later cards can fill them in.
@export var actors: Dictionary = {}
## Map symbol -> scene path, for scenes owned by other cards that may not exist yet (enemy
## variants). A missing path falls back to `actor_fallback`; a present one wins over `actors`.
@export var actor_paths: Dictionary = {}
@export var actor_fallback: String = "res://game/enemies/Scroller.tscn"
## Symbols whose missing path should fall back to `actor_fallback` (enemies). Others are skipped.
@export var fallback_symbols: String = "123"


## Scene for a map symbol, resolving optional paths and the enemy fallback.
func actor_scene(symbol: String) -> PackedScene:
	var path: String = String(actor_paths.get(symbol, ""))
	if not path.is_empty():
		if ResourceLoader.exists(path):
			return load(path) as PackedScene
		if fallback_symbols.contains(symbol) and ResourceLoader.exists(actor_fallback):
			return load(actor_fallback) as PackedScene
	return actors.get(symbol, null)
