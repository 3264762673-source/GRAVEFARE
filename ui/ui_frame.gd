@tool
extends StyleBox
## 贴图边框：一张九宫格图（四角原样，四边和中间拉伸或平铺）。雕花边框、羊皮纸、金属框这类
## 参数画不出来的质感用它；平涂、渐变、厚度边这类干净风格仍然用 UiBox。
##
## 为什么这样画（给改这里的 agent）：
## - 贴图来自出图工具，分辨率和屏幕不对应。StyleBoxTexture 按贴图像素 1:1 画角，没法缩放，
##   所以这里按「界面单位 × 屏幕缩放倍数」把贴图重采样到屏幕像素，再用 1/倍数 的变换画回来，
##   和 UiBox 画 SVG 表面一个做法：贴图像素和屏幕像素一比一，任何分辨率下边缘都清晰。
## - margin 是贴图像素里四角装饰的范围（左、上、右、下），由切图工具量出；scale 是
##   「一个贴图像素等于多少界面单位」，决定边框在界面上有多粗。
## - 控件比两个角加起来还小时，四角按比例缩小，不会互相压住。

@export var texture: Texture2D
@export var margin := Vector4.ZERO ## 贴图像素：左、上、右、下
@export var scale := 1.0 ## 一个贴图像素等于多少界面单位
@export var tile := false ## 四边和中间平铺而不是拉伸（有重复花纹的边）
@export var fixed := false ## 横边中间有装饰、不能横向拉伸：控件宽度应等于 natural_width()
@export var draw_center := true
@export var modulate := Color.WHITE
@export var offset := Vector2.ZERO ## 整体平移，按下状态用

## 重采样后的贴图缓存，键是贴图、缩放和屏幕倍数。
static var _scaled := {}


static func clear_cache() -> void:
	_scaled.clear()


## 贴图按 scale 显示时的原始宽度（界面单位）。
func natural_width() -> float:
	return texture.get_width() * scale if texture else 0.0


## 不覆写 _get_minimum_size：最小尺寸只按内边距算（StyleBox 的默认行为），不按四角。圆形头像框整张
## 都是角，按角算会把控件撑到贴图原尺寸；控件比角小时这里会等比缩小四角。
func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if texture == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var k := _screen_scale()
	var f := scale * k
	var source := _texture_for(f)
	var m := margin * f
	# 角比控件还大时按比例缩小，左右、上下各自算。
	var fit := Vector2(minf(1.0, rect.size.x * k / maxf(m.x + m.z, 0.001)), minf(1.0, rect.size.y * k / maxf(m.y + m.w, 0.001)))
	var target := Rect2((rect.position + offset) * k, rect.size * k)
	var mode := RenderingServer.NINE_PATCH_TILE_FIT if tile else RenderingServer.NINE_PATCH_STRETCH
	if fit.x < 1.0 or fit.y < 1.0:
		# 四角整体缩小：先在放大的坐标里画，再用更小的变换缩回来。
		var shrink := minf(fit.x, fit.y)
		target = Rect2(target.position / shrink, target.size / shrink)
		RenderingServer.canvas_item_add_set_transform(to_canvas_item, Transform2D(0.0, Vector2.ONE * shrink / k, 0.0, Vector2.ZERO))
	else:
		RenderingServer.canvas_item_add_set_transform(to_canvas_item, Transform2D(0.0, Vector2.ONE / k, 0.0, Vector2.ZERO))
	RenderingServer.canvas_item_add_nine_patch(to_canvas_item, target, Rect2(), source.get_rid(), Vector2(m.x, m.y), Vector2(m.z, m.w), mode, mode, draw_center, modulate)
	RenderingServer.canvas_item_add_set_transform(to_canvas_item, Transform2D.IDENTITY)


func _texture_for(f: float) -> Texture2D:
	var key := "%d:%.3f" % [texture.get_rid().get_id(), f]
	var cached: Texture2D = _scaled.get(key)
	if cached:
		return cached
	var image := texture.get_image()
	if image.is_compressed():
		image.decompress()
	var size := Vector2i(maxi(1, roundi(image.get_width() * f)), maxi(1, roundi(image.get_height() * f)))
	if size != image.get_size():
		image.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	cached = ImageTexture.create_from_image(image)
	_scaled[key] = cached
	return cached


## 画布到屏幕的缩放（canvas_items 拉伸、高分屏），取整到 1..4。和 UiBox 一致。
static func _screen_scale() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return 1.0
	var visible := tree.root.get_visible_rect().size
	if visible.y <= 0.0:
		return 1.0
	return clampf(roundf(float(tree.root.size.y) / visible.y), 1.0, 4.0)
