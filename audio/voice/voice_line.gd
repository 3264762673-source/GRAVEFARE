class_name VoiceLine
extends Resource
## One protagonist line: the subtitle text plus the non-verbal vocal family played
## with it (the vocals are wordless; the HUD shows `text` beside the portrait).

@export var id: StringName = &""
## Trigger category: start, kill, execution, overclock, hurt, weapon, secret, death.
@export var event: StringName = &""
@export_multiline var text: String = ""
## Vocal family id in the owning VoiceSet (chuckle, hum, tease, hurt, shout, death, scoff, laugh).
@export var vocal: StringName = &""
