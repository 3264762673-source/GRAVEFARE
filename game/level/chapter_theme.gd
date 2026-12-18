class_name ChapterTheme
extends Resource
## Per-chapter presentation (design.md 共享约定 / 画面参数): environment and light presets, HUD
## layout, colours, glitch and gore tints, and which modules the level generator uses.
## One resource per chapter: game/data/chapters/c1.tres, c2.tres. Presentation reads it; gameplay
## numbers never live here.

enum HudLayout { FLOATING, STATUS_BAR }

@export var chapter: int = 1
@export var title: String = "信息茧房"
@export_group("Environment")
@export var background_color: Color = Color("#050c14")
@export var ambient_color: Color = Color("#1a2840")
@export var ambient_energy: float = 0.55
@export var glow_intensity: float = 0.7
@export var glow_hdr_threshold: float = 0.9
## Light colour for ceiling lamps placed by the generator (module Glow lights keep their own when unset).
@export var lamp_color: Color = Color(0.35, 0.9, 1.0)
@export var lamp_energy: float = 1.6
## Reach of each ceiling lamp. Lamps sit every 3 cells (9 m), so ~9 m keeps rooms free of black gaps.
@export var lamp_range: float = 6.0
@export_group("HUD")
@export var hud_layout: HudLayout = HudLayout.FLOATING
## Numbers in the HUD (chapter 1 white, chapter 2 amber #FBDC57).
@export var hud_number_color: Color = Color("#f0f9fb")
@export var hud_label_color: Color = Color("#b9cbd6")
@export var hud_accent_color: Color = Color("#45e6fa")
@export var overclock_color: Color = Color("#f603f6")
@export_group("Effects tints")
## Glitch head text colour (chapter 1 cyan, chapter 2 phosphor green).
@export var glitch_color: Color = Color("#35e8ff")
## Glitch pixels mixed into gore.
@export var gore_glitch_colors: PackedColorArray
@export_group("Level generation")
@export var modules: ModuleSet
