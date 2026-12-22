extends Label3D
## D40-HUDHIT "训练靶" label over a drill target: localised text, refreshed on language change.


func _ready() -> void:
	_refresh()
	GameText.language_changed.connect(_refresh)


func _refresh() -> void:
	text = GameText.text("v2.train.target_label", "Training target", {})
