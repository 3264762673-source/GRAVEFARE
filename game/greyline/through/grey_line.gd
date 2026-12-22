extends RefCounted
## The five field scenes have their own order, independent of classic saves.

const IDS: Array[StringName] = [
	&"field_belfry",
	&"field_foundry",
	&"field_railyard",
	&"field_reliquary",
	&"field_dawn",
]
const NAMES: Array[String] = ["Lowbank Station", "Mercer Works", "South Yard", "Central Dispatch", "Eastgate Bridge"]
const BADGES: Array[String] = [
	"GREY LINE  01   /   LOWBANK STATION",
	"GREY LINE  02   /   MERCER WORKS",
	"GREY LINE  03   /   SOUTH YARD",
	"GREY LINE  04   /   CENTRAL DISPATCH",
	"GREY LINE  05   /   EASTGATE BRIDGE",
]


static func chapter_name(chapter: int) -> String:
	return GameText.text("through.stop.%d" % chapter, NAMES[chapter - 1], {})


static func badge(chapter: int) -> String:
	return GameText.text("through.badge.%d" % chapter, BADGES[chapter - 1], {})
