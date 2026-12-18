class_name WeaponFeel
extends Resource
## Per-weapon hit feel (FEEL-02). FeedbackDirector starts from the tier table and applies this
## profile to the weapon that produced the HitInfo, so the same T1/T2 tier reads differently for
## the axe, Glock, AK and MP-133. Presentation values only: never damage, ammo or cooldowns.

## Weapon id matched against HitInfo.weapon_id; unknown ids keep the plain tier table.
@export var weapon_id: StringName = &""
## Multiplier on the tier's target-only freeze seconds (short recovery for melee).
@export_range(0.0, 2.0, 0.01) var freeze_scale: float = 1.0
## Degrees of camera kick added before kick_scale (T1 tiers carry no camera kick by design).
@export_range(0.0, 3.0, 0.01) var kick_add: float = 0.0
## Multiplier on the tier's directional camera kick.
@export_range(0.0, 3.0, 0.01) var kick_scale: float = 1.0
## Cap on the accumulated camera kick in degrees (0 = uncapped). Keeps automatic fire controlled.
@export_range(0.0, 6.0, 0.01) var kick_cap: float = 0.0
## Multiplier on the tier's camera shake amplitude.
@export_range(0.0, 2.0, 0.01) var shake_scale: float = 1.0
## Degrees of FOV punch added to the tier value (small contact punch for melee/shotgun).
@export_range(0.0, 6.0, 0.01) var fov_add: float = 0.0
## Camera roll (degrees) on contact, signed by the hit side; 0 disables the roll. Runs on a faster
## spring than damage rolls, so an axe contact recovers in a few frames.
@export_range(0.0, 6.0, 0.01) var contact_roll: float = 0.0
## Seconds during which further hits from this weapon only freeze their own target: one swing or
## one shotgun blast gives one camera/screen/time burst, never one per pellet or per target.
@export_range(0.0, 0.5, 0.005) var burst_refractory: float = 0.0
