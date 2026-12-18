extends SceneTree
## Bakes effects/glitch_head/textures/glyph_atlas.png from GlitchGlyphs.GLYPHS with the project's
## licensed fonts (ZCOOL QingKe HuangYou first, Noto Sans SC bold for missing glyphs; both OFL,
## see assets/fonts/*/licenses). Channels: R = sharp glyph coverage, G = soft glow (blurred), B = 0.
## Needs rendering (not --headless):
##   engine-cli check run --project <game> --script <game>/effects/glitch_head/tools/bake_glyph_atlas.gd --label FX-02

const OUT_PATH := "res://effects/glitch_head/textures/glyph_atlas.png"
const ZCOOL := "res://assets/fonts/zcool-qingke-huangyou/font.ttf"
const NOTO := "res://assets/fonts/noto-sans-sc/font.ttf"
const FONT_SIZE := 38
const GLOW_RADIUS := 3

var _out: String = OS.get_environment("CHECK_OUT")
var _glyphs_script: GDScript = load("res://effects/glitch_head/glitch_glyphs.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var glyphs: String = _glyphs_script.get(&"GLYPHS")
	var cols: int = _glyphs_script.get(&"ATLAS_COLS")
	var rows: int = _glyphs_script.get(&"ATLAS_ROWS")
	var cell: int = _glyphs_script.get(&"CELL_PX")
	var data: Dictionary = {"count": glyphs.length(), "capacity": cols * rows - 1}
	var dupes: String = ""
	for i: int in glyphs.length():
		if glyphs.find(glyphs[i]) != i:
			dupes += glyphs[i]
	data["duplicates"] = dupes
	if glyphs.length() > cols * rows - 1 or not dupes.is_empty():
		_finish(false, data)
		return
	var zcool: FontFile = load(ZCOOL) as FontFile
	var noto_base: FontFile = load(NOTO) as FontFile
	var noto := FontVariation.new()
	noto.base_font = noto_base
	var wght: int = TextServerManager.get_primary_interface().name_to_tag("wght")
	noto.variation_opentype = {wght: 800}
	var vp := SubViewport.new()
	vp.size = Vector2i(cols * cell, rows * cell)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var canvas := Control.new()
	canvas.size = Vector2(vp.size)
	vp.add_child(canvas)
	var log_data: Dictionary = {"missing": "", "from_noto": ""}
	canvas.draw.connect(func() -> void:
		for i: int in glyphs.length():
			var ch: String = glyphs[i]
			var font: Font = zcool
			if not zcool.has_char(ch.unicode_at(0)):
				font = noto
				log_data["from_noto"] += ch
				if not noto_base.has_char(ch.unicode_at(0)):
					log_data["missing"] += ch
			var idx: int = i + 1
			var cell_pos := Vector2((idx % cols) * cell, (idx / cols) * cell)
			var sz: Vector2 = font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
			var ascent: float = font.get_ascent(FONT_SIZE)
			var descent: float = font.get_descent(FONT_SIZE)
			var x: float = cell_pos.x + (cell - sz.x) * 0.5
			var y: float = cell_pos.y + (cell - (ascent + descent)) * 0.5 + ascent
			canvas.draw_string(font, Vector2(x, y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color.WHITE)
	)
	canvas.queue_redraw()
	for k: int in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var src: Image = vp.get_texture().get_image()
	src.convert(Image.FORMAT_RGBA8)
	var w: int = src.get_width()
	var h: int = src.get_height()
	var cover := PackedFloat32Array()
	cover.resize(w * h)
	for y: int in h:
		for x: int in w:
			cover[y * w + x] = src.get_pixel(x, y).a
	var glow: PackedFloat32Array = _blur(_blur(cover, w, h, GLOW_RADIUS), w, h, GLOW_RADIUS)
	var outimg := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y: int in h:
		for x: int in w:
			var a: float = cover[y * w + x]
			var g: float = clampf(glow[y * w + x] * 1.8, 0.0, 1.0)
			outimg.set_pixel(x, y, Color(a, g, 0.0))
	var err: int = outimg.save_png(ProjectSettings.globalize_path(OUT_PATH))
	outimg.save_png(_out.path_join("glyph_atlas_preview.png"))
	data["missing"] = log_data["missing"]
	data["from_noto"] = log_data["from_noto"]
	data["save_error"] = err
	data["size"] = [w, h]
	_finish(err == OK and String(log_data["missing"]).is_empty(), data)


## Separable box blur (one horizontal and one vertical pass) of a w*h coverage buffer.
func _blur(buf: PackedFloat32Array, w: int, h: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(w * h)
	var out := PackedFloat32Array()
	out.resize(w * h)
	var norm: float = 1.0 / float(2 * r + 1)
	for y: int in h:
		for x: int in w:
			var s: float = 0.0
			for k: int in range(-r, r + 1):
				s += buf[y * w + clampi(x + k, 0, w - 1)]
			tmp[y * w + x] = s * norm
	for y: int in h:
		for x: int in w:
			var s: float = 0.0
			for k: int in range(-r, r + 1):
				s += tmp[clampi(y + k, 0, h - 1) * w + x]
			out[y * w + x] = s * norm
	return out


func _finish(ok: bool, data: Dictionary) -> void:
	var f := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok": ok, "data": data}))
	f.close()
	quit()
