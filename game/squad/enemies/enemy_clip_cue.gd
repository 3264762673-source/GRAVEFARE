class_name EnemyClipCue
extends Resource
## How one enemy move (attack id, or a state such as `phase_shift` / `landing`) plays on the
## formal model. The wind-up plays `clip` from `windup_from`, time-scaled so that clip time
## `impact_at` is reached exactly when the telegraph ends (design.md §5 预兆时长); the same clip
## then continues at `follow_speed`, or `attack_clip` takes over for the active part.
## Clip names are AnimationPlayer names of the model wrapper (e.g. `clips/attack_slam`).

## Attack id from the enemy script (`keyboard_laser`, `colossus_slam`, ...) or a state name.
@export var attack: StringName = &""
@export var clip: StringName = &""
## Clip time where the telegraph starts.
@export var windup_from: float = 0.0
## Clip time that lines up with the end of the telegraph (the hit). Negative = clip end.
@export var impact_at: float = -1.0
## Playback speed after the telegraph when `attack_clip` is empty.
@export var follow_speed: float = 1.0
## Optional clip for the active part (sweeps, charges, spins).
@export var attack_clip: StringName = &""
@export var attack_from: float = 0.0
## Negative = clip end.
@export var attack_to: float = -1.0
## Stretch [attack_from, attack_to] over the move's active time instead of `attack_speed`.
@export var attack_fit_active: bool = false
@export var attack_speed: float = 1.0
