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

# Quality-selected copies are generated from the approved source clips. Keep
# their byte counts, dimensions and hashes here so a partial or stale pack is
# rejected before the decoder starts.
const QUALITY_CLIPS := {
	"after_two_taps_high": {"bytes": 13985135, "size": Vector2i(1280, 720), "sha256": "c01ba6da56611db09d61e5d1953262001fd197af70bad91d442f46012750153c"},
	"after_two_taps_medium": {"bytes": 5195173, "size": Vector2i(960, 540), "sha256": "35572700b47fdf0b7330b6ccb158bdd5a4e15587511cfe10051e3677a0e75d7f"},
	"after_two_taps_low": {"bytes": 1715893, "size": Vector2i(640, 360), "sha256": "85c152838c567b45fa5014f4d42b418de040c965970469b4e2904581adeb6848"},
	"transit12_high": {"bytes": 13327086, "size": Vector2i(1280, 720), "sha256": "0b0cfd659e9ab70b7034f2f7ac2507a0b9d7b87fb1333a8c145bd9ef4d3f8a84"},
	"transit12_medium": {"bytes": 4809038, "size": Vector2i(960, 540), "sha256": "6993dfd4acca702b3fd17f29008dc79c9f461439fdf8fbaacd219c98fbbfd129"},
	"transit12_low": {"bytes": 1645515, "size": Vector2i(640, 360), "sha256": "7593493dcd72be974334b55fb9d4d95c8023d62fd307bde1ccc1e62933a90ad1"},
	"transit12_tail_high": {"bytes": 616921, "size": Vector2i(1280, 720), "sha256": "0efa721e738d394e7b863cf39157cf5741fdab7b7c02cd9f424542610ac24fc1"},
	"transit12_tail_medium": {"bytes": 276921, "size": Vector2i(960, 540), "sha256": "ba763dfee1f8a91a56d218f961b3cec7f2dc06e058c92be217baf698d10326c4"},
	"transit12_tail_low": {"bytes": 115817, "size": Vector2i(640, 360), "sha256": "988d96c3f147e1270531f1bf4ea26ec204fd592e1c4576932dfe9ebfef35fb1e"},
	"transit23_high": {"bytes": 10510708, "size": Vector2i(1280, 720), "sha256": "ab7e26688df8f445dbe9ab84c568211691985dd4e5b29358603b8620467f206a"},
	"transit23_medium": {"bytes": 3779841, "size": Vector2i(960, 540), "sha256": "ff12acdc536b61e58a7c9234d9bf307ded1892fa0a459179fd9a1eeb50d97de3"},
	"transit23_low": {"bytes": 1307824, "size": Vector2i(640, 360), "sha256": "cae6f481d587e8d4e9970695095a6488f45d2a550117f054f5823603a01d0abc"},
	"transit23_tail_high": {"bytes": 367953, "size": Vector2i(1280, 720), "sha256": "eefba5728cad12c94c4f978c3984dab273ab96ebc54e1ec24936894960ba6991"},
	"transit23_tail_medium": {"bytes": 160987, "size": Vector2i(960, 540), "sha256": "68a8f1a44bfb12f7f2dbbea6d0cf307ca5d58177bf1b00f692ad90577c9c79a9"},
	"transit23_tail_low": {"bytes": 61553, "size": Vector2i(640, 360), "sha256": "4c1f37b659bde57f565e04384bb8c5ff466a4644aeaf59f9a5801a26eef7bc92"},
	"transit34_high": {"bytes": 9100879, "size": Vector2i(1280, 720), "sha256": "1026f499a9dbb6d276a375ed431826ff20df39149f69dfa50fc2fc5589d26c4c"},
	"transit34_medium": {"bytes": 3172866, "size": Vector2i(960, 540), "sha256": "94b8e2647072f76e195bc95a6b1183280c176bdf7e19a7a2f4964e5a306368b1"},
	"transit34_low": {"bytes": 966470, "size": Vector2i(640, 360), "sha256": "1fb3cecebf37d42d26e5a2e4f32772ace46bccc4f3b71ef75e21ab18e7a73468"},
	"transit34_tail_high": {"bytes": 291471, "size": Vector2i(1280, 720), "sha256": "2bd8a25763f87a1631e4365f0f54e38c56163e48d5e502ad80924fd3e49cf6c4"},
	"transit34_tail_medium": {"bytes": 123964, "size": Vector2i(960, 540), "sha256": "6c71747ad0bc104e7dd0cd7add83da670c1023eaf483d1fc183f78a894c3be3c"},
	"transit34_tail_low": {"bytes": 44141, "size": Vector2i(640, 360), "sha256": "4ce3d5ffc64ba0859b13ffcf1232f5d1a1bb6f886aca0e488004646e53c29e67"},
	"transit45_high": {"bytes": 10175995, "size": Vector2i(1280, 720), "sha256": "19dce3227b4d766c4d2067a17a11545dde205db3299010c25af7759e76e33a71"},
	"transit45_medium": {"bytes": 3594901, "size": Vector2i(960, 540), "sha256": "04b778c992cf09080c6baac77436d480bda4b9d129e6a89623ec39096c2359bf"},
	"transit45_low": {"bytes": 1295962, "size": Vector2i(640, 360), "sha256": "8080c02a7f653f43ca5daa60e25078e5d1722afd41ec92f56a569177de678e24"},
	"transit45_tail_high": {"bytes": 371135, "size": Vector2i(1280, 720), "sha256": "18055bda27ada3a59a689fe0eb58dbd98fd823b531de8461a8174fc045884deb"},
	"transit45_tail_medium": {"bytes": 163231, "size": Vector2i(960, 540), "sha256": "a71a9156f707fafe0a9c4863dedab98453248a819bf3fc93a09b6c15805ff44b"},
	"transit45_tail_low": {"bytes": 63525, "size": Vector2i(640, 360), "sha256": "4795a8951540e07f2f8590683506dbf627326a3e73bc011a1d4da037e2fbddd2"},
}


static func variant(clip: String, tier: StringName) -> String:
	var candidate := "%s_%s" % [clip, String(tier)]
	return candidate if QUALITY_CLIPS.has(candidate) else clip


static func metadata(clip: String) -> Dictionary:
	if CLIPS.has(clip):
		return CLIPS[clip]
	return QUALITY_CLIPS.get(clip, {})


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
