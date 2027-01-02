extends RefCounted
## Approved Ogg Theora files. The same bytes are played from the local
## project and from the SDK's reassembled reels.

const CLIPS := {
	"after_two_taps": {
		"bytes": 3383550,
		"size": Vector2i(512, 288),
		"sha256": "7c7ca5dc365d8d5aa01fba3ffbdd43a77b91dcb8d89a7811059e55d2aa7de6bd",
	},
	"transit12": {
		"bytes": 3487145,
		"size": Vector2i(576, 324),
		"sha256": "9dc7fe1e75c3fb567e18c1e80a03c087495243be1a14f5be5e222ae19ff9e81a",
	},
	"transit12_tail": {
		"bytes": 204089,
		"size": Vector2i(576, 324),
		"sha256": "c8b183b72ebbf23aa8d5b28ec61369f1eea1eff8bfc59c2df5f42460470f18a0",
	},
	"transit23": {
		"bytes": 3651878,
		"size": Vector2i(736, 414),
		"sha256": "aaa3669503cae026522cd94e4d7da4a5f134f9bd16c0841a5bf92672111b502a",
	},
	"transit23_tail": {
		"bytes": 158788,
		"size": Vector2i(736, 414),
		"sha256": "c6a4ae97ba570295f224c6de20a5bac5ef0cca6f86e5be9bd72e7813f7eadbea",
	},
	"transit34": {
		"bytes": 3475201,
		"size": Vector2i(832, 468),
		"sha256": "0eb5d280d8f9ac287515213bc26f53b74339e2de7eec0a7f45376845cb8801ba",
	},
	"transit34_tail": {
		"bytes": 143228,
		"size": Vector2i(832, 468),
		"sha256": "58ed7f268b1fc32c414a863e12992b52b0463f14e2cd407a041ebb9d1825e857",
	},
	"transit45": {
		"bytes": 3643322,
		"size": Vector2i(768, 432),
		"sha256": "9a321b1eb4f4f93a932bfba54230f5307ed99b35bb4704b4fb3e8f28a7b9daf5",
	},
	"transit45_tail": {
		"bytes": 166002,
		"size": Vector2i(768, 432),
		"sha256": "fb389fa5bf974e51b6a0e9b51a52b666dfa0171ae3f98d04def232fda071c320",
	},
}

const CINEMA_DIR := "res://assets/client/greyline/cinema/"
const CinemaTiers = preload("res://game/greyline/transit/cinema_tiers.gd")
static var _bundled_registered := false
## Optional video insertion point. Register a supplied file and its integrity
## metadata before playback. Without a registration every tier falls back to
## the approved base clip, so the game remains playable with the current pack.
static var _variants: Dictionary[String, Dictionary] = {}


static func register_variant(clip: String, tier: StringName, path: String, bytes: int, size: Vector2i, sha256: String) -> void:
	if clip.is_empty() or tier not in [&"high", &"medium", &"low"] or path.is_empty() or bytes <= 0 or size.x <= 0 or size.y <= 0 or sha256.length() != 64:
		return
	_variants["%s_%s" % [clip, String(tier)]] = {"path": path, "bytes": bytes, "size": size, "sha256": sha256}

static func register_bundled_variants() -> void:
	if _bundled_registered:
		return
	_bundled_registered = true
	for row: Dictionary in CinemaTiers.ENTRIES:
		register_variant(row.clip, row.tier, row.path, row.bytes, row.size, row.sha256)


# Only the mounted native Android package can opt in to 1080p. A graphics
# setting, requested profile or browser user agent is not a delivery profile.
static func delivery_tier(android: bool, profile: Variant) -> StringName:
	if android and profile is String and profile in ["mobile-mid", "mobile-high"]:
		return &"high"
	return &"low"


static func variant(clip: String, tier: StringName, delivery: Node = null) -> String:
	var candidate := "%s_%s" % [clip, String(tier)]
	var entry: Dictionary = _variants.get(candidate, {})
	if entry.is_empty():
		return clip
	var resolved: String = delivery.movie(entry.path) if delivery != null else entry.path
	return candidate if not resolved.is_empty() and FileAccess.file_exists(resolved) else clip


static func path(clip: String) -> String:
	var entry: Dictionary = _variants.get(clip, {})
	return entry.path if not entry.is_empty() else CINEMA_DIR + clip + ".ogv"


static func metadata(clip: String) -> Dictionary:
	if CLIPS.has(clip):
		return CLIPS[clip]
	return _variants.get(clip, {})


static func valid(clip: String, path: String) -> bool:
	var meta := metadata(clip)
	if meta.is_empty() or path.is_empty() or not FileAccess.file_exists(path):
		return false
	var source := FileAccess.open(path, FileAccess.READ)
	if source == null:
		return false
	var header: bool = (
			source.get_length() == meta.bytes
			and source.get_buffer(4).get_string_from_ascii() == "OggS"
	)
	source.close()
	return header and FileAccess.get_sha256(path) == meta.sha256


static func stream(clip: String, path: String) -> VideoStream:
	if not ClassDB.can_instantiate(&"VideoStreamTheora") or not valid(clip, path):
		return null
	# The isolated Host can expose user:// to FileAccess without a ResourceLoader
	# for runtime-created OGV files. The decoder reads that virtual path directly.
	var video := ClassDB.instantiate(&"VideoStreamTheora") as VideoStream
	if video != null:
		video.file = path
	return video
