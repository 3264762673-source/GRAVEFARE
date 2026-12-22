extends HBoxContainer
## One finished-chapter line in the ending ledger: chapter title, rating letter and that
## chapter's own numbers. Data comes from GameRoot's session ledger; nothing is invented here.

@onready var _name: Label = %RowName
@onready var _rating: Label = %RowRating
@onready var _stats: Label = %RowStats


func present(entry: Dictionary) -> void:
	_name.text = String(entry.get("title", String(entry.get("level_id", ""))))
	_rating.text = String(entry.get("rating", "—"))
	_stats.text = GameText.text(
			"ending.ledger_row",
		"Kills {kills} · secrets {secrets} · treasure {treasure} · score {score} · {time}",
			{
				"kills": int(entry.get("kills", 0)),
				"secrets": int(entry.get("secrets", 0)),
				"treasure": int(entry.get("treasure", 0)),
			"score": int(entry.get("score", 0)),
				"time": format_time(float(entry.get("time", 0.0))),
			}
	)


static func format_time(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func row_text() -> String:
	return "%s %s %s" % [_name.text, _rating.text, _stats.text]


func rating_text() -> String:
	return _rating.text
