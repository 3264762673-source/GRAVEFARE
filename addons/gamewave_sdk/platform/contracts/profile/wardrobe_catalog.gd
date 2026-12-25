extends RefCounted
## Internal. Converts an official wardrobe and its matching catalog to a CharacterDescription.
## Both the runtime and the Web viewer use this code. Fetching and caching belong to the caller.

const Parts := preload("./avatar_parts.gd")

const MODEL_SLOTS := ["body", "hair", "top", "bottom", "footwear", "accessory"]
const STYLE_SLOTS := ["hair_color", "skin_tone", "expression"]

var version := ""
var _assets: Dictionary = {}
var _files: Dictionary = {}
var _fixture_origin := ""
var _mirror_hosts := PackedStringArray()


func _init(fixture_origin := "", mirror_hosts := PackedStringArray()) -> void:
	_fixture_origin = fixture_origin
	_mirror_hosts = mirror_hosts


func load_catalog(catalog: Dictionary) -> bool:
	var tag: Variant = catalog.get("version")
	if not tag is String or tag.is_empty() or not catalog.get("assets") is Array or not catalog.get("files") is Dictionary:
		return false
	var assets := {}
	for asset: Variant in catalog.assets:
		if asset is Dictionary and asset.get("id") is String:
			assets[asset.id] = asset
	if assets.is_empty():
		return false
	_assets = assets
	_files = catalog.files
	version = tag
	return true


func contains_selections(selections: Dictionary) -> bool:
	for slot: Variant in selections:
		if slot in MODEL_SLOTS or slot in STYLE_SLOTS or slot == "outfit":
			var id: Variant = selections[slot]
			if not id is String or (not id.is_empty() and not _assets.has(id)):
				return false
	return true

func describe(selections: Dictionary, prefer_s3 := true) -> CharacterDescription:
	if not contains_selections(selections):
		return null
	var outfit: Variant = selections.get("outfit", "")
	if not outfit is String:
		return null
	if not outfit.is_empty():
		var asset := _asset("outfit", outfit)
		var file := _file(asset.get("file"), "glb", prefer_s3)
		return CharacterDescription.from_wire({"kind": "glb", "model_id": outfit, "asset": file})
	var parts := {}
	for slot: String in MODEL_SLOTS:
		var id: Variant = selections.get(slot, "")
		if not id is String:
			return null
		if slot == "accessory" and id.is_empty():
			continue
		var asset := _asset(slot, id)
		var file := _file(asset.get("file"), "glb", prefer_s3)
		if file.is_empty():
			return null
		var configuration: Variant = asset.get("config", {})
		if not configuration is Dictionary:
			return null
		parts[slot] = {"asset": file, "meshes": configuration.get("mesh_nodes", [])}
	var style := _style(selections, prefer_s3)
	if style == null:
		return null
	return CharacterDescription.from_wire({"kind": "parts", "model_id": "gw.parts.v1", "parts": parts, "style": style})

func _style(selections: Dictionary, prefer_s3: bool) -> Variant:
	var style := {}
	for slot: String in STYLE_SLOTS:
		var id: Variant = selections.get(slot, "")
		if not id is String:
			return null
		if id.is_empty() and slot == "expression":
			continue
		var asset := _asset(slot, id)
		if not asset.get("config") is Dictionary:
			return null
		var config: Dictionary = asset.config
		match slot:
			"hair_color":
				if config.has("color"):
					style.hair_color = config.color
					style.hair_reference = _file(config.get("reference"), "json", prefer_s3)
			"skin_tone":
				if id != "skin-tone-original":
					style.skin_color = config.get("color")
					var neutral := _asset("skin_tone", "skin-tone-original")
					var neutral_config: Variant = neutral.get("config")
					if not neutral_config is Dictionary:
						return null
					style.skin_reference = neutral_config.get("color")
					style.skin_mask = _file(config.get("mask"), "png", prefer_s3)
			"expression":
				if config.get("supported_body", selections.get("body")) != selections.get("body"):
					return null
				style.weights = config.get("weights", {})
				if config.has("albedo_texture"):
					style.expression_texture = _file(config.albedo_texture, "webp", prefer_s3)
				if config.get("material_albedo_textures") is Dictionary:
					var textures := {}
					for name: Variant in config.material_albedo_textures:
						textures[name] = _file(config.material_albedo_textures[name], "webp", prefer_s3)
					style.material_textures = textures
				var strength: Variant = config.get("mouth_strength", 0)
				if not strength is float and not strength is int:
					return null
				if strength > 0:
					style.mouth_strength = strength
					style.mouth_mask = _file(config.get("mouth_mask"), "png", prefer_s3)
	return style

func _asset(slot: String, id: String) -> Dictionary:
	var asset: Dictionary = _assets.get(id, {})
	return asset if asset.get("slot") == slot else {}

func _file(path: Variant, format: String, prefer_s3: bool) -> Dictionary:
	if not path is String:
		return {}
	return resolve_file(_files.get(path), format, prefer_s3, _fixture_origin, _mirror_hosts)


## Selects an asset address from an official catalog file entry.
static func resolve_file(file: Variant, format: String, prefer_s3: bool, fixture_origin := "", mirror_hosts := PackedStringArray()) -> Dictionary:
	if not file is Dictionary or not file.get("url") is String or not file.get("sha256") is String:
		return {}
	var url: String = file.url
	if not url.begins_with("https://") and not (
			fixture_origin.begins_with("http://127.0.0.1:") and url.begins_with(fixture_origin + "/")):
		return {}
	var result := {"url": url, "sha256": file.sha256, "format": format}
	if not Parts.valid_asset(result, format): return {}
	var s3_url: Variant = file.get("s3_url")
	var s3_asset := {"url": s3_url, "sha256": file.sha256, "format": format}
	var use_s3: bool = prefer_s3 and s3_url is String and s3_url.begins_with("https://") and Parts.valid_asset(s3_asset, format)
	if use_s3 and not mirror_hosts.is_empty():
		use_s3 = s3_url.get_slice("/", 2) in mirror_hosts
	var transport: Variant = file.get("compressed")
	if format == "glb" and transport is Dictionary and transport.get("encoding") in ["br", "brotli"]:
		var brotli := {
			"url": transport.get("url"), "sha256": transport.get("sha256"),
			"size_bytes": transport.get("size_bytes"), "decoded_bytes": file.get("size_bytes"),
		}
		if Parts.valid_brotli(brotli, url):
			result.brotli = brotli
			if use_s3:
				var s3_brotli := brotli.duplicate()
				s3_brotli.url = transport.get("s3_url")
				if Parts.valid_brotli(s3_brotli, s3_url):
					result.url = s3_url
					result.brotli = s3_brotli
			return result
	var resolved_br: Variant = file.get("brotli")
	if format == "glb" and resolved_br is Dictionary:
		var brotli := {
			"url": resolved_br.get("url"),
			"sha256": resolved_br.get("sha256"),
			"size_bytes": resolved_br.get("size_bytes"),
			"decoded_bytes": resolved_br.get("decoded_bytes", file.get("size_bytes")),
		}
		if Parts.valid_brotli(brotli, url):
			result.brotli = brotli
			if use_s3:
				var s3_brotli := brotli.duplicate()
				s3_brotli.url = resolved_br.get("s3_url")
				if Parts.valid_brotli(s3_brotli, s3_url):
					result.url = s3_url
					result.brotli = s3_brotli
			return result
	if use_s3:
		result.url = s3_url
	return result


## Converts a server-resolved runtime appearance payload (Option B) into a CharacterDescription.
static func describe_resolved(raw: Variant, prefer_s3 := true, fixture_origin := "", mirror_hosts := PackedStringArray()) -> CharacterDescription:
	if not raw is Dictionary:
		return null
	var kind: Variant = raw.get("kind")
	if not kind is String:
		return null
	match kind:
		"default":
			return CharacterDescription.default_avatar()
		"glb":
			var model_id: Variant = raw.get("model_id")
			if not model_id is String or model_id.is_empty():
				return null
			var asset := resolve_file(raw.get("asset"), "glb", prefer_s3, fixture_origin, mirror_hosts)
			if asset.is_empty():
				return null
			return CharacterDescription.from_wire({"kind": "glb", "model_id": model_id, "asset": asset})
		"parts":
			var raw_parts: Variant = raw.get("parts")
			var raw_style: Variant = raw.get("style") if raw.has("style") else {}
			if not raw_parts is Dictionary or not raw_style is Dictionary:
				return null
			var parts := {}
			for slot: Variant in raw_parts:
				if not slot is String:
					return null
				var entry: Variant = raw_parts[slot]
				if not entry is Dictionary or not entry.get("meshes") is Array:
					return null
				var file := resolve_file(entry.get("asset"), "glb", prefer_s3, fixture_origin, mirror_hosts)
				if file.is_empty():
					return null
				parts[slot] = {"asset": file, "meshes": entry.meshes}
			var style := {}
			for key: Variant in raw_style:
				if not key is String:
					return null
				var val: Variant = raw_style[key]
				match key:
					"hair_reference":
						var ref := resolve_file(val, "json", prefer_s3, fixture_origin, mirror_hosts)
						if ref.is_empty():
							return null
						style[key] = ref
					"skin_mask", "mouth_mask":
						var mask := resolve_file(val, "png", prefer_s3, fixture_origin, mirror_hosts)
						if mask.is_empty():
							return null
						style[key] = mask
					"expression_texture":
						var tex := resolve_file(val, "webp", prefer_s3, fixture_origin, mirror_hosts)
						if tex.is_empty():
							return null
						style[key] = tex
					"material_textures":
						if not val is Dictionary:
							return null
						var textures := {}
						for mat_name: Variant in val:
							if not mat_name is String:
								return null
							var mat_tex := resolve_file(val[mat_name], "webp", prefer_s3, fixture_origin, mirror_hosts)
							if mat_tex.is_empty():
								return null
							textures[mat_name] = mat_tex
						style[key] = textures
					_:
						style[key] = val
			return CharacterDescription.from_wire({"kind": "parts", "model_id": "gw.parts.v1", "parts": parts, "style": style})
		_:
			return null
