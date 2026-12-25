extends RefCounted
## Internal. Validation for the parts appearance sent through CharacterChannel.

const MAX_GLB_BYTES := 64 * 1024 * 1024
const SLOTS := ["body", "hair", "top", "bottom", "footwear", "accessory"]
const STYLE_KEYS := ["hair_color", "skin_color", "skin_mask", "mouth_strength", "mouth_mask", "weights", "hair_reference", "skin_reference", "expression_texture", "material_textures"]

static func valid(parts: Variant, style: Variant) -> bool:
	if not parts is Dictionary or not parts.has("body") or parts.size() > SLOTS.size():
		return false
	for slot: Variant in parts:
		var part: Variant = parts[slot]
		if slot not in SLOTS or not part is Dictionary or part.size() != 2 or not valid_asset(part.get("asset"), "glb"):
			return false
		var meshes: Variant = part.get("meshes")
		if not meshes is Array or meshes.size() > 32:
			return false
		for mesh: Variant in meshes:
			if not mesh is String or mesh.is_empty() or mesh.length() > 128:
				return false
	if not style is Dictionary or style.size() > STYLE_KEYS.size():
		return false
	for key: Variant in style:
		if key not in STYLE_KEYS:
			return false
	for key: String in ["hair_color", "skin_color", "skin_reference"]:
		if style.has(key):
			var color: Variant = style[key]
			if not color is String or color.length() != 7 or not color.begins_with("#") or not color.substr(1).is_valid_hex_number():
				return false
	for key: String in ["skin", "mouth"]:
		if style.has(key + "_mask") and not valid_asset(style[key + "_mask"], "png"):
			return false
	if style.has("skin_color") != style.has("skin_mask") or style.has("mouth_strength") != style.has("mouth_mask"):
		return false
	if style.has("mouth_strength") and not _unit_value(style.mouth_strength):
		return false
	if style.has("skin_color") != style.has("skin_reference"):
		return false
	if style.has("hair_color") != style.has("hair_reference") or (style.has("hair_reference") and not valid_asset(style.hair_reference, "json")):
		return false
	if style.has("expression_texture") and not valid_asset(style.expression_texture, "webp"):
		return false
	var textures: Variant = style.get("material_textures", {})
	if not textures is Dictionary or textures.size() > 8:
		return false
	for name: Variant in textures:
		if not name is String or name.is_empty() or name.length() > 128 or not valid_asset(textures[name], "webp"):
			return false
	var weights: Variant = style.get("weights", {})
	if not weights is Dictionary or weights.size() > 32:
		return false
	for name: Variant in weights:
		if not name is String or name.is_empty() or name.length() > 128 or not _unit_value(weights[name]):
			return false
	return true

static func valid_asset(raw: Variant, format: String) -> bool:
	if not raw is Dictionary or raw.get("format") != format or raw.size() != (4 if raw.has("brotli") else 3):
		return false
	var url: Variant = raw.get("url")
	var digest: Variant = raw.get("sha256")
	if not url is String or not digest is String or url.to_utf8_buffer().size() > 2048:
		return false
	if not url.begins_with("https://") and not url.begins_with("http://127.0.0.1:") and not url.begins_with("http://localhost:"):
		return false
	var authority: String = url.split("://", true, 1)[-1].split("/", true, 1)[0].split("?", true, 1)[0]
	if authority.is_empty() or "@" in authority or "#" in url or " " in url:
		return false
	for index in url.length():
		var point: int = url.unicode_at(index)
		if point < 32 or (point >= 127 and point <= 159):
			return false
	if not _valid_digest(digest):
		return false
	if raw.has("brotli"):
		return format == "glb" and valid_brotli(raw.brotli, url)
	return true


static func is_local_authority(authority: String) -> bool:
	var lower := authority.to_lower()
	return lower == "127.0.0.1" or lower.begins_with("127.0.0.1:") \
		or lower == "localhost" or lower.begins_with("localhost:") \
		or lower == "[::1]" or lower.begins_with("[::1]:")


static func valid_brotli(raw: Variant, original_url: String) -> bool:
	if not raw is Dictionary or raw.size() != 4 or not raw.get("url") is String or not raw.get("sha256") is String:
		return false
	if not _valid_digest(raw.sha256) or not _valid_size(raw.get("size_bytes")) or not _valid_size(raw.get("decoded_bytes")):
		return false
	if raw.size_bytes >= raw.decoded_bytes:
		return false
	var origin := original_url.get_slice("/", 0) + "//" + original_url.get_slice("/", 2) + "/"
	return raw.url.begins_with(origin) and valid_asset({"url": raw.url, "sha256": raw.sha256, "format": "glb"}, "glb")


static func _valid_digest(digest: String) -> bool:
	return digest.length() == 64 and digest.is_valid_hex_number() and digest == digest.to_lower()


static func _valid_size(value: Variant) -> bool:
	return (value is int or value is float) and value >= 1 and value <= MAX_GLB_BYTES and value == floor(value)

static func _unit_value(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= 0 and value <= 1
