extends RefCounted

## Bundled CG tier files copied from the reviewed export package.
## Paths, dimensions and hashes stay explicit so Cinema.valid() can reject a
## partial or substituted file before it reaches the decoder.

const ENTRIES := [
	{"clip": "transit12", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit12_high.ogv", "bytes": 31197361, "size": Vector2i(1920, 1080), "sha256": "29b1a878f978a0fd7c8bf0aeeae6adf7b3627fc10109e5e38284195e97c1746b"},
	{"clip": "transit12_tail", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit12_high_tail.ogv", "bytes": 1596718, "size": Vector2i(1920, 1080), "sha256": "782e506de4f205f17c1a211cfbb972c6c90c810c9e72f8040cedcbd7b2e72d6c"},
	{"clip": "transit12", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit12_medium.ogv", "bytes": 15739566, "size": Vector2i(1280, 720), "sha256": "77d3e3b4f0f91de16c4f4ece6e7509d9d4dfdaf807f235854745281e47590b1a"},
	{"clip": "transit12_tail", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit12_medium_tail.ogv", "bytes": 852347, "size": Vector2i(1280, 720), "sha256": "463ed8ec6c0fa07574e17c9a7e42408f14f3c576b3f5abfef6c892740b5b6517"},
	{"clip": "transit12", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit12_low.ogv", "bytes": 8476604, "size": Vector2i(854, 480), "sha256": "dd38526655f03eda48bdee2976ef3ba825d4981fa5cf06aaeca0623a17cccdbb"},
	{"clip": "transit12_tail", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit12_low_tail.ogv", "bytes": 453792, "size": Vector2i(854, 480), "sha256": "ee4ebb228471a0d3926969720a94e48c5fdafd315a3843d1fd2c37a41ef005f2"},
	{"clip": "transit23", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit23_high.ogv", "bytes": 19390204, "size": Vector2i(1920, 1080), "sha256": "820bc4fe33501975912dd1e0c2d2e9f8b94d8f1e5acb74dfedc502365e3e3a66"},
	{"clip": "transit23_tail", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit23_high_tail.ogv", "bytes": 826498, "size": Vector2i(1920, 1080), "sha256": "330bd19e41c86c6337feb9e1098cbb459b3d4026fa4d8279bf3ef09f2dbcfbee"},
	{"clip": "transit23", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit23_medium.ogv", "bytes": 10077309, "size": Vector2i(1280, 720), "sha256": "87bd3531e73cfd39aa715924cf736f1819659f2d0dcf9ceb96c09e48440a9821"},
	{"clip": "transit23_tail", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit23_medium_tail.ogv", "bytes": 431996, "size": Vector2i(1280, 720), "sha256": "a436513fc77610b12614690d43f3a16d7156e52f7fd68e214ca4f2b395ee8539"},
	{"clip": "transit23", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit23_low.ogv", "bytes": 5518368, "size": Vector2i(854, 480), "sha256": "f756f9ab7b51e2b4ed6fad2d88005468ba9a16901b8df73d220718d1ac005fc8"},
	{"clip": "transit23_tail", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit23_low_tail.ogv", "bytes": 230729, "size": Vector2i(854, 480), "sha256": "831ed0e76f9ac8a3573714f243e6e9f87cefecdf5ee24ce51d5e4e92e3820728"},
	{"clip": "transit34", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit34_high.ogv", "bytes": 20746810, "size": Vector2i(1920, 1080), "sha256": "38a1e83abad99a604767519121f2859051c4dcea9481c1c53b4e3bdfa3e29c66"},
	{"clip": "transit34_tail", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit34_high_tail.ogv", "bytes": 612615, "size": Vector2i(1920, 1080), "sha256": "fbdc050bd6e40eb09173ec716936c57b7a739a33c52bad276257d58f0b5b8c9e"},
	{"clip": "transit34", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit34_medium.ogv", "bytes": 9388137, "size": Vector2i(1280, 720), "sha256": "72f1284780baf041b29c65c62e196333b101ea866b20493a51fdc9fba6846b19"},
	{"clip": "transit34_tail", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit34_medium_tail.ogv", "bytes": 322790, "size": Vector2i(1280, 720), "sha256": "cfc3379c131fabf5c5e1ed815f195a99f0f3f06fce977511da391b7637c813e5"},
	{"clip": "transit34", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit34_low.ogv", "bytes": 4331012, "size": Vector2i(854, 480), "sha256": "aa3818d459485bd323d78e953e563e04df1e872df070215702619de82beb52ed"},
	{"clip": "transit34_tail", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit34_low_tail.ogv", "bytes": 173538, "size": Vector2i(854, 480), "sha256": "8c1249190149d624d9b517264e4b9f556530f9192ea47c15977ee0abf1fe5d08"},
	{"clip": "transit45", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit45_high.ogv", "bytes": 21598754, "size": Vector2i(1920, 1080), "sha256": "3ba0ec350e2a0d611483c8de554a4f0774389eae8e7748ae306a7376b5dbbbf4"},
	{"clip": "transit45_tail", "tier": &"high", "path": "res://assets/client/greyline/cinema/transit45_high_tail.ogv", "bytes": 698373, "size": Vector2i(1920, 1080), "sha256": "0b88a18bba64dc93017933eb3fe0e717051ec39b49d84782e25b51fc7d53f1ad"},
	{"clip": "transit45", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit45_medium.ogv", "bytes": 9903198, "size": Vector2i(1280, 720), "sha256": "5cf9f0b31c286c0ca239a5a29622aa131abaed04fe42cf138260bf248ffad19e"},
	{"clip": "transit45_tail", "tier": &"medium", "path": "res://assets/client/greyline/cinema/transit45_medium_tail.ogv", "bytes": 382298, "size": Vector2i(1280, 720), "sha256": "bdcf11e007094d22162051f59f694ba82ff91c8b0de8cacf65c048125286ac96"},
	{"clip": "transit45", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit45_low.ogv", "bytes": 4923240, "size": Vector2i(854, 480), "sha256": "b76fcbde8b7f5471220b04f5d9ab6669550e5063749948b042d940a59cfb3a39"},
	{"clip": "transit45_tail", "tier": &"low", "path": "res://assets/client/greyline/cinema/transit45_low_tail.ogv", "bytes": 212789, "size": Vector2i(854, 480), "sha256": "46d0c3a93c2a08db4d8be94de6660a66fdb065e9d29fbfb0b932622dc611dd8a"},
]
