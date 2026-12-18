extends RefCounted
## Internal. Decodes the verified GLB's images off-thread and uploads each on a
## separate budgeted turn. A serialized worker parses the detached glTF state
## using those textures. Godot creates rendering nodes only on the main thread.

static var _parser_lock := Mutex.new()

class ImageSet extends RefCounted:
	var bytes: PackedByteArray
	var images: Array[Image] = []
	var worker_safe := true
	var has_animations := false

class Import extends RefCounted:
	var document: GLTFDocument
	var state: GLTFState

static func decode(path: String, digest: String) -> ImageSet:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > CharacterAssetLoader.MAX_BYTES:
		return null
	var bytes := file.get_buffer(file.get_length())
	# The import consumes this exact buffer, including on a cold or corrupt cache.
	if not CharacterAssetLoader.verify(bytes, digest):
		return null
	var json_length := bytes.decode_u32(12)
	var data: Dictionary = JSON.parse_string(bytes.slice(20, 20 + json_length).get_string_from_utf8())
	var bin_start := 28 + json_length
	var result := ImageSet.new()
	result.has_animations = not data.get("animations", []).is_empty()
	# The legacy material conversion reads textures back from the renderer.
	# Validated wardrobe assets do not use it, but keep the compatibility path
	# on the main thread if an input declares the extension only on a material.
	for material: Variant in data.get("materials", []):
		if material is Dictionary and material.get("extensions") is Dictionary \
				and material.extensions.has("KHR_materials_pbrSpecularGlossiness"):
			result.worker_safe = false
	for entry: Dictionary in data.get("images", []):
		var view: Dictionary = data.bufferViews[int(entry.bufferView)]
		var start := bin_start + int(view.get("byteOffset", 0))
		var encoded := bytes.slice(start, start + int(view.byteLength))
		var image := Image.new()
		var status: Error
		match entry.mimeType:
			"image/png":
				status = image.load_png_from_buffer(encoded)
			"image/jpeg":
				status = image.load_jpg_from_buffer(encoded)
			"image/webp":
				status = image.load_webp_from_buffer(encoded)
			_:
				return null
		if status != OK or image.is_empty():
			return null
		image.resource_name = String(entry.get("name", ""))
		result.images.append(image)
	# Preserve the original BIN chunk and material/texture indices. The parser
	# reads the already-uploaded textures from GLTFState instead of opening images.
	data.erase("images")
	var json := JSON.stringify(data, "", false, true).to_utf8_buffer()
	while json.size() % 4 != 0:
		json.append(0x20)
	var header := bytes.slice(0, 20)
	header.encode_u32(8, 20 + json.size() + bytes.size() - bin_start + 8)
	header.encode_u32(12, json.size())
	header.append_array(json)
	header.append_array(bytes.slice(bin_start - 8))
	result.bytes = header
	return result

static func begin_import(bytes: PackedByteArray, textures: Array[Texture2D], animations: bool) -> Import:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.create_animations = animations
	state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	state.set_images(textures)
	# Append creates per-import CPU resources and may queue material updates.
	# It neither decodes/uploads textures nor constructs renderable scene nodes.
	_parser_lock.lock()
	var status := document.append_from_buffer(bytes, "", state)
	_parser_lock.unlock()
	if status != OK:
		return null
	var prepared := Import.new()
	prepared.document = document
	prepared.state = state
	return prepared
