extends RefCounted
## The five two-bit stamps describe play history only. No identity, ticket
## authorization, inventory, payment receipt or competitive score travels.
const WHEELS: Array[StringName] = [&"", &"high", &"low"]
const MAX_STAMPS: int = 1023
const FORMAT: int = 1


static func stamp(stamps: int, chapter: int) -> int:
	return (stamps >> (2 * (chapter - 1))) & 3


static func finish(stamps: int, chapter: int, stats: Dictionary, shutter: bool) -> int:
	var mark: int = 1
	match chapter:
		1:
			if roundi(float(stats.get("damage_taken", 1000))) <= 60:
				mark = 3
		2:
			match str(stats.get("valve_order", "")):
				"high,low": mark = 1
				"low,high": mark = 2
				_: return stamps
		3:
			if int(stats.get("cart_disables", 0)) == 0:
				mark = 3
		4:
			mark = 1 if shutter else 2
		5:
			if stats.get("core_route", "") == "wing" and int(stats.get("rail_catches", 0)) == 0:
				mark = 3
		_: return stamps
	return stamps | (mark << (2 * (chapter - 1)))


static func valid(stamps: int) -> bool:
	if stamps < 0 or stamps > MAX_STAMPS:
		return false
	for chapter: int in [1, 3, 5]:
		if stamp(stamps, chapter) == 2:
			return false
	return true


## The leading digit versions the format. Two check digits catch typing
## mistakes, including adjacent transpositions. This is a local convenience.
static func encode(stamps: int, wheel: StringName) -> String:
	var digit: int = WHEELS.find(wheel)
	if digit < 0 or not valid(stamps):
		return ""
	var payload: int = FORMAT * 10000 + 3 * stamps + digit
	return "%05d%02d" % [payload, 98 - (payload * 100) % 97]


static func decode(code: String) -> int:
	if code.length() != 7 or not code.is_valid_int():
		return -1
	var number: int = code.to_int()
	@warning_ignore("integer_division")
	var packed: int = number / 100 - FORMAT * 10000
	if packed < 0 or packed > 3 * MAX_STAMPS + 2:
		return -1
	@warning_ignore("integer_division")
	var stamps: int = packed / 3
	if encode(stamps, WHEELS[packed % 3]) != code:
		return -1
	return packed
