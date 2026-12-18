class_name VoiceSet
extends Resource
## All lines and vocal families of one protagonist (GameState.protagonist id).

@export var protagonist: StringName = &"root"
@export var display_name: String = ""
@export var lines: Array[VoiceLine]
@export var vocals: Array[AmbienceSound]


func lines_for(event: StringName) -> Array[VoiceLine]:
	var found: Array[VoiceLine] = []
	for line: VoiceLine in lines:
		if line != null and line.event == event:
			found.append(line)
	return found


func vocal(id: StringName) -> AmbienceSound:
	for family: AmbienceSound in vocals:
		if family != null and family.id == id:
			return family
	return null
