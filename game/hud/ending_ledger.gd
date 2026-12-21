extends VBoxContainer
## Per-chapter record block on the ending screen. GameRoot passes only chapters finished in this
## run, so a direct chapter-4 start shows one row and a full run shows four.

const RowScene := preload("res://game/hud/EndingLedgerRow.tscn")

@onready var _rows: VBoxContainer = %Rows
@onready var _header: Label = %LedgerHeader


func present(entries: Array) -> void:
	(
			_header.text
	) = GameText.text("ending.ledger_header", "This purge's record ({count} chapters)", { "count": entries.size() })
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	for entry in entries:
		var row := RowScene.instantiate()
		_rows.add_child(row)
		row.call(&"present", entry as Dictionary)
	visible = not entries.is_empty()


func row_count() -> int:
	return _rows.get_child_count()


func row_text(index: int) -> String:
	if index < 0 or index >= _rows.get_child_count():
		return ""
	return String(_rows.get_child(index).call(&"row_text"))


func row_rating(index: int) -> String:
	if index < 0 or index >= _rows.get_child_count():
		return ""
	var row := _rows.get_child(index)
	return String(row.call(&"rating_text"))


func header_text() -> String:
	return _header.text
