extends SceneTree
## Isolated cold station probe. Use test_stream_foundry.py --station-concurrency N.
## Timings include texture decoding, submission and a synchronized frame.
## They are not a GPU-only transfer timer.

var sdk: Node
var active := 0
var failed := false


func _initialize() -> void:
	run.call_deferred()


func request(id: String) -> void:
	active += 1
	var result = await sdk.ensure(id)
	active -= 1
	if not result.ok or result.network_bytes < 1:
		failed = true
	print("COLD_PACK ", JSON.stringify({"id": id, "ok": result.ok, "source": result.cache_source,
			"end": Time.get_ticks_msec(), "network_ms": result.network_ms, "bytes": result.network_bytes,
			"verify_decode_ms": result.verify_decode_ms, "write_ms": result.file_write_ms,
			"mount_ms": result.mount_ms, "total_ms": result.elapsed_ms}))


func mark(stage: String) -> void:
	print("COLD_STAGE ", JSON.stringify({"stage":stage,"ms":Time.get_ticks_msec(),
			"unix_ms":roundi(Time.get_unix_time_from_system()*1000),"heap_max":OS.get_static_memory_peak_usage(),
			"static": OS.get_static_memory_usage(),"texture":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)}))


func run() -> void:
	var url := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--resource-packs-url="):
			url = a.trim_prefix("--resource-packs-url=")
	sdk = load("res://addons/gamewave_sdk/assets/resource_packs.gd").new()
	root.add_child(sdk)
	Engine.max_fps = 30
	var n := int(OS.get_environment("STATION_CONCURRENCY"))
	var chunk := int(OS.get_environment("STATION_CHUNK_BYTES"))
	var cat: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resource-packs/manifest.json"))
	if not url.begins_with("http://127.0.0.1:") or sdk.configure(cat, url, {
			"max_concurrent_downloads": n, "download_chunk_size": chunk}) != OK:
		quit(2)
		return
	var textures := []
	var todo := []
	var chapter := []
	for p in cat.packs:
		if "--include-entry" in OS.get_cmdline_user_args() and p.id.get_slice("_", 0) in ["field", "showcase", "map1"]:
			chapter.append(p.id)
		if p.id.begins_with("station_"):
			todo.append(p.id)
			for f in p.files:
				if f.ends_with(".png.import") or f.ends_with(".jpg.import"):
					textures.append(f.trim_suffix(".import"))
	await RenderingServer.frame_post_draw
	mark("start")
	while not todo.is_empty() or active > 0:
		while active < n and not todo.is_empty():
			request(todo.pop_front())
		await process_frame
	mark("mounted")
	var held := []
	var load_us := 0
	RenderingServer.force_sync()
	var t := Time.get_ticks_usec()
	for path in textures:
		var a := Time.get_ticks_usec()
		var texture: Texture2D = load(path)
		if texture == null or texture.get_width() <= 0:
			failed = true
			continue
		held.append(texture)
		load_us += Time.get_ticks_usec()-a
		var sprite := Sprite2D.new()
		sprite.scale = Vector2(0.1,0.1)
		sprite.texture = texture
		sprite.position = Vector2(60 + held.size()%10 * 55,60 + (held.size()/10)%6 * 36)
		root.add_child(sprite)
	var sync_start := Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	RenderingServer.force_sync()
	var sync_us := Time.get_ticks_usec() - sync_start
	mark("textures")
	print("TX_JOB ", JSON.stringify({"count":textures.size(),"load_us":load_us,"draw_and_sync_us":sync_us,"total_us":Time.get_ticks_usec()-t}))
	failed = failed or held.is_empty() or held.size() != textures.size()
	if not chapter.is_empty():
		mark("field_start")
		while not chapter.is_empty() or active > 0:
			while active < n and not chapter.is_empty():
				request(chapter.pop_front())
			await process_frame
		mark("field_mounted")
	print("STATION_PROBE_RESULT ok=", not failed)
	quit(1 if failed else 0)
