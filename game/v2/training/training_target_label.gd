extends Label3D
## D40-HUDHIT "训练靶" label over a drill target: localised text, refreshed on language change.


func _ready() -> void:
	_refresh()
	i18n.language_changed.connect(_refresh)


func _refresh() -> void:
	text = i18n.text("v2.train.target_label", "Training target", {})
