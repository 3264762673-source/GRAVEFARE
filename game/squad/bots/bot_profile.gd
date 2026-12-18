class_name BotProfile
extends Resource
## Difficulty and personality of an AI teammate (design.md §11). Bots keep the same hero numbers
## as players; a profile only changes reaction, aim error, decision rate and preferences.
## Tiers: game/squad/data/bots/{casual,standard,hardcore}.tres. Uncalibrated against real
## players: every tier is "待校准" until playtest feedback.

@export var profile_id: StringName = &"standard"

@export_group("Ability")
## Mean delay before reacting to a new stimulus (enemy seen, ally downed, red circle), seconds.
@export var reaction_delay: float = 0.35
## Uniform jitter added to the delay (+/-), seconds.
@export var reaction_jitter: float = 0.1
## Aim error in degrees: per decision the error is drawn with sigma = aim_error_deg / 2 and
## clamped to aim_error_deg.
@export var aim_error_deg: float = 4.0
## Seconds between decisions (5 per second = 0.2). Each bot starts at a random phase.
@export var decision_interval: float = 0.2
## How fast the bot's virtual camera turns, degrees per second.
@export var turn_rate_deg: float = 540.0

@export_group("Senses")
@export var sight_range: float = 40.0
@export var fov_deg: float = 120.0
@export var hearing_range: float = 12.0
## Seconds a seen enemy stays remembered after losing sight (last known position only).
@export var memory_time: float = 3.0

@export_group("Squad")
@export var follow_min: float = 6.0
@export var follow_max: float = 14.0
## Enemies farther than this from the player are not chased (the bot stays with the squad).
@export var leash: float = 25.0
## Seconds the player's last hit target stays the preferred target.
@export var player_target_time: float = 2.0

@export_group("Skills")
## Burst when at least this many enemies are within burst_radius (or a boss is visible).
@export var burst_enemy_count: int = 6
@export var burst_radius: float = 10.0
## Health ratio below which defensive skills trigger (PATCH judgment, SUDO blink).
@export var low_health: float = 0.5

@export_group("Recovery")
## Seconds without progress (while wanting to move) before recovery starts.
@export var stuck_time: float = 3.0
## Back-off / repath attempts before the goal is dropped for a while.
@export var max_recover_attempts: int = 3
## Seconds a dropped goal stays blocked.
@export var blocked_time: float = 5.0
