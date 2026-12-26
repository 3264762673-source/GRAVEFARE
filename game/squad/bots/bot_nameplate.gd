extends Label3D
## Name plate over an AI teammate: robot mark + hero name + "(AI)" (design.md §11: bots are never
## shown as real players). Refreshes on language change. Placed by BotBrain or by SquadRoot.

## Height above the hero origin, metres.
@export var height: float = 2.25

var hero: SquadHero


func _ready() -> void:
	if hero == null and get_parent() is SquadHero:
		hero = get_parent() as SquadHero
	position = Vector3(0.0, height, 0.0)
	GameText.language_changed.connect(refresh)
	refresh()


func _exit_tree() -> void:
	if GameText.language_changed.is_connected(refresh):
		GameText.language_changed.disconnect(refresh)


func refresh() -> void:
	var hero_name: String = ""
	if hero != null and hero.data != null:
		hero_name = hero.data.display_text()
	text = GameText.text("squad.bot.nameplate", "◆ {name} (AI)", {"name": hero_name})
	if hero != null and hero.data != null:
		modulate = hero.data.color.lerp(Color.WHITE, 0.45)
