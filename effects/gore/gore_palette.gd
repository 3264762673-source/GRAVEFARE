class_name GorePalette
extends Resource
## Per-chapter colors for blood, gibs and placeholder glitch shards.
## Chapter 1 follows target image A (neon dark web), chapter 2 target image B (CRT terminal).

## Random start color per blood particle (dark to bright red).
@export var blood_variation: Gradient
## Overclock (T5) variant: brighter, more saturated.
@export var blood_variation_bright: Gradient
## Placeholder glitch shard colors (used until FX-02 provides "glitch_shards").
@export var glitch_variation: Gradient
## Multiplier for blood splat decals.
@export var decal_tint: Color = Color(1, 1, 1, 1)
## Brightness of blood pools under corpses (1 = same as splats).
@export_range(0.3, 1.5, 0.01) var pool_brightness: float = 0.85
## Upper clothing on limb and torso gibs (hoodie in chapter 1, shirt in chapter 2).
@export var cloth_top: Color = Color(0.16, 0.16, 0.19, 1)
## Lower clothing on leg gibs (trousers).
@export var cloth_bottom: Color = Color(0.08, 0.08, 0.1, 1)
## Multiplier for gib flesh colors.
@export var gib_tint: Color = Color(1, 1, 1, 1)
## Brightness multiplier for overclock (T5) blood and gibs.
@export_range(1.0, 3.0, 0.05) var overclock_brightness: float = 1.35
## Multiplier for the screen splash sprites.
@export var screen_tint: Color = Color(1, 1, 1, 1)

@export_group("Hole Punch Cocktail look (FXT-01)")
## Dark red puff at the body on a T3 kill (random start colour per chunk).
@export var cloud_variation: Gradient
## Hit starburst: white core -> mid -> rim (chapter 1 magenta, chapter 2 amber).
@export var star_mid: Color = Color(1.0, 0.75, 0.95)
@export var star_edge: Color = Color(1.0, 0.1, 0.8)
## FXT-04 readability on the chapter background: outer contour and a few accent pixels.
@export var star_outline: Color = Color(0.16, 0.01, 0.1)
@export_range(0.0, 0.5, 0.01) var star_outline_share: float = 0.0
@export var star_accent: Color = Color(1.0, 0.9, 1.0)
@export_range(0.0, 0.5, 0.01) var star_accent_share: float = 0.0
## Brightness of the hit star. The shader multiplies colours by this, so values well above 1
## push the whole star to white; chapter 2 keeps it near 1 so the amber rim stays coloured.
@export_range(0.4, 1.5, 0.01) var star_energy_scale: float = 1.0
## Gib-burst energy flash (chapter 1 magenta/purple, chapter 2 amber/green).
@export var flash_mid: Color = Color(0.95, 0.35, 1.0)
@export var flash_edge: Color = Color(0.55, 0.15, 1.0)
## Energy-flash contour and accent pixels (same purpose as the hit-star fields).
@export var flash_outline: Color = Color(0.12, 0.01, 0.08)
@export_range(0.0, 0.5, 0.01) var flash_outline_share: float = 0.0
@export var flash_accent: Color = Color(1.0, 0.95, 1.0)
@export_range(0.0, 0.5, 0.01) var flash_accent_share: float = 0.0
@export_range(0.4, 1.5, 0.01) var flash_energy_scale: float = 1.0
## Glitch pixels mixed into the confetti blood.
@export var confetti_glitch_a: Color = Color(0.17, 0.95, 1.0)
@export var confetti_glitch_b: Color = Color(0.96, 0.17, 0.85)
## Pale highlight on the upper rim of confetti chunks.
@export var confetti_rim: Color = Color(1.0, 0.72, 0.7)
