## Typed result of platform-room browsing and membership operations.
## Check ok before consuming room or items. Failure may retain a created target.
class_name GameRoomResult
extends SdkResult

## Confirmed membership or a known created target on partial failure.
var room: GameRoomInfo
## Detached directory page; empty for mutations.
var items: Array[GameRoomInfo] = []
## Opaque next cursor; empty on the final page.
var next_cursor := ""
## True when the backend reports another page.
var has_more := false

## Creates a terminal failure without manufacturing membership.
static func failure(code: String, message: String, status: int = 409) -> GameRoomResult:
	return GameRoomResult.new(status, SdkError.new(code, message))

## Preserves a lower-level error and status without exposing its wire payload.
static func from_result(value: SdkResult) -> GameRoomResult:
	return GameRoomResult.new(value.status_code, value.error)

## Deeply detaches records and error details from service-owned state.
func copy() -> GameRoomResult:
	var value := GameRoomResult.new(status_code, error)
	value.room = room.copy() if room != null else null
	for item: GameRoomInfo in items: value.items.append(item.copy())
	value.next_cursor = next_cursor
	value.has_more = has_more
	return value
