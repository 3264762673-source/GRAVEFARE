extends RefCounted
## The five field scenes have their own order, independent of classic saves.

const IDS: Array[StringName] = [
	&"field_belfry",
	&"field_foundry",
	&"field_railyard",
	&"field_reliquary",
	&"field_dawn",
]
const NAMES: Array[String] = ["Belfry", "Foundry", "Mail Yard", "The Registry", "First Light"]
const BADGES: Array[String] = [
	"GREY LINE  01   /   BELFRY",
	"GREY LINE  02   /   FOUNDRY",
	"GREY LINE  03   /   MAIL YARD",
	"GREY LINE  04   /   THE REGISTRY",
	"GREY LINE  05   /   FIRST LIGHT",
]


static func chapter_name(chapter: int) -> String:
	return i18n.text("through.stop.%d" % chapter, NAMES[chapter - 1], {})


static func badge(chapter: int) -> String:
	return i18n.text("through.badge.%d" % chapter, BADGES[chapter - 1], {})
