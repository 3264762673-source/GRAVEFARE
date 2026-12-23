class_name SfxLibrary
extends Resource
## Runtime cue table. Empty streams reserve a silent event. Legacy AUD-01
## builders replace the curated bindings and must not regenerate this table.

@export var cues: Array[SfxCue]


func build_index() -> Dictionary:
	var index: Dictionary = {}
	for cue: SfxCue in cues:
		if cue != null and cue.id != &"":
			index[cue.id] = cue
	return index
