class_name FxMuzzleProfile
extends Resource
## FX-03 per-weapon firing presentation (muzzle flash, light, shell casing, smoke).
## Tuned in the editor; one resource per weapon under res://effects/weapons/profiles/.

@export var weapon_id: StringName = &""

@export_group("Flash")
## Rendered frames the flash stays visible. Frame 0 is always the round core (Nijman rule);
## later frames use the star shape with a fresh random rotation.
@export_range(1, 4) var flash_frames: int = 2
## Diameter of the camera-facing core, metres.
@export_range(0.02, 1.0, 0.01) var core_size: float = 0.14
## Star points for frames after the first.
@export_range(3, 12) var star_points: int = 5
@export_range(0.0, 1.0, 0.05) var spike_jitter: float = 0.35
## Flame tongue along the barrel (0 = none), metres.
@export_range(0.0, 1.5, 0.01) var tongue_length: float = 0.12
@export_range(0.0, 0.8, 0.01) var tongue_width: float = 0.07
## Random scale variation per shot (0.2 = +-20 %).
@export_range(0.0, 0.6, 0.05) var size_jitter: float = 0.2
@export var color_core: Color = Color(1.0, 0.98, 0.85)
@export var color_mid: Color = Color(1.0, 0.78, 0.25)
@export var color_edge: Color = Color(1.0, 0.38, 0.08)
@export_range(0.0, 8.0, 0.1) var flash_energy: float = 2.0

@export_group("Light")
@export var light_color: Color = Color(1.0, 0.72, 0.38)
@export_range(0.0, 16.0, 0.1) var light_energy: float = 2.5
@export_range(0.5, 16.0, 0.1) var light_range: float = 4.5
## Seconds the light takes to fade after the flash frames.
@export_range(0.0, 0.3, 0.01) var light_fade: float = 0.05

@export_group("Shell")
@export var shell_mesh: Mesh
@export var shell_material: Material
## Seconds after the shot (MP-133 ejects on the pump).
@export_range(0.0, 1.0, 0.01) var shell_delay: float = 0.0
## Ejection speed range, m/s (to the weapon's right, slightly up and back).
@export var shell_speed: Vector2 = Vector2(1.6, 2.4)

@export_group("Smoke")
## 0 = no smoke after every shot; > 0 = puff strength after each shot (shotgun).
@export_range(0.0, 1.0, 0.05) var smoke_per_shot: float = 0.0
## Shots in one burst needed before the "after burst" wisp appears (0 = never).
@export_range(0, 30) var smoke_burst_min: int = 0
## Burst wisp strength per shot fired in the burst (capped at 1).
@export_range(0.0, 0.2, 0.005) var smoke_burst_per_shot: float = 0.06
## Delay after the last shot before the burst counts as finished, seconds.
@export_range(0.05, 1.0, 0.01) var burst_gap: float = 0.2
