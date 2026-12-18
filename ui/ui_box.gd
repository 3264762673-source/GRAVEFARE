@tool
extends StyleBox
## 有厚度的面板与按钮底。可放进 Theme，用于 Button 各状态、PanelContainer、ProgressBar 等。
##
## 为什么是这个结构（给改这里的 agent）：
## - 质感主要来自「光从上方来」：表面上亮下暗、顶边一道亮线、底下一圈更深的厚度边、贴地投影。
##   眼睛把「上亮下暗、底边更厚」读成有体积的实体；四周等宽的描边只会读成贴纸轮廓，显得平。
## - 平涂的层（外轮廓、厚度边、平涂表面）交给 StyleBoxFlat 画，边缘用引擎自带的羽化抗锯齿。
##   不要自己用多边形或 draw_* 画圆角：Compatibility 渲染器下多边形没有抗锯齿，圆角会出台阶状毛刺。
## - 带渐变或亮线的表面用 SVG 栅格化（引擎内置 ThorVG，自带抗锯齿），按实际高度出图，只做水平九宫格
##   拉伸，所以渐变严格线性。不要用 StyleBoxFlat 的 border_blend 模拟渐变：边框一宽，下方圆角会被压方，
##   胶囊两端正中还会出豁口；也不要用只有上边框的 StyleBoxFlat 画亮线：两端收成零宽时会留下孤立亮点。
## - inset 为真时是凹槽（进度条底槽、输入框）：暗边在顶部内侧，读成往里凹。

@export var radius := 16.0 ## 圆角；不小于短边一半时是胶囊或圆
@export var face_top := Color.WHITE ## 表面上沿颜色
@export var face_bottom := Color.WHITE ## 表面下沿颜色；与 face_top 不同时是竖向渐变
@export var depth := 0.0 ## 底部厚度边的高度（像素），0 为平面
@export var sink := 0.0 ## 表面被按下的距离（0..depth），按下状态用
@export var side_color := Color(0, 0, 0, 0) ## 厚度边颜色；透明时由 face_bottom 压暗得到
@export var outline_color := Color(0, 0, 0, 0) ## 外轮廓，包住表面和厚度边
@export var outline_width := 0.0
@export var ring_color := Color(0, 0, 0, 0) ## 表面内侧再描一圈细线（双层边框的装饰）
@export var ring_inset := 3.0
@export var highlight_color := Color(1, 1, 1, 0) ## 顶部内侧亮线
@export var highlight_width := 1.5
@export var shadow_color := Color(0, 0, 0, 0)
@export var shadow_size := 0.0
@export var shadow_offset := Vector2(0, 2)
@export var inset := false

## 渐变表面的贴图缓存，键是半径、高度、栅格倍数和两端颜色。宽度靠九宫格拉伸，不进键。
static var _faces := {}

var _layers := [StyleBoxFlat.new(), StyleBoxFlat.new(), StyleBoxFlat.new(), StyleBoxFlat.new(), StyleBoxFlat.new()]


static func clear_cache() -> void:
	_faces.clear()


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	var r := minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
	var ow := outline_width if outline_color.a > 0.0 else 0.0
	var side := side_color if side_color.a > 0.0 else face_bottom.darkened(0.22)
	var d := 0.0 if inset else depth
	var s := clampf(sink, 0.0, d)
	# 1. 外形：投影 + 外轮廓色（没有外轮廓时就是厚度边颜色）。按下时整体上沿随表面下沉。
	var body := rect.grow_individual(0, -s, 0, 0)
	var outer: StyleBoxFlat = _flat(0, r, outline_color if ow > 0.0 else side)
	outer.shadow_color = shadow_color
	outer.shadow_size = int(shadow_size)
	outer.shadow_offset = shadow_offset
	outer.draw(to_canvas_item, body)
	# 2. 厚度边：外轮廓以内。
	if ow > 0.0:
		_flat(1, maxf(r - ow, 0.0), side).draw(to_canvas_item, body.grow(-ow))
	# 3. 表面：底部让出厚度边。
	var face_rect := rect.grow_individual(-ow, -(ow + s), -ow, -(ow + d - s))
	var face_r := minf(maxf(r - ow, 0.0), minf(face_rect.size.x, face_rect.size.y) * 0.5)
	if face_top == face_bottom and highlight_color.a <= 0.0:
		_flat(2, face_r, face_bottom).draw(to_canvas_item, face_rect)
	else:
		_draw_svg_face(to_canvas_item, face_rect, face_r)
	# 4. 凹槽：顶部内侧一道向下淡出的暗边。
	if inset and depth > 0.0:
		var groove: StyleBoxFlat = _flat(3, face_r, Color(side, 0.0))
		groove.draw_center = false
		groove.border_color = side
		groove.border_blend = true
		groove.border_width_top = int(depth)
		groove.draw(to_canvas_item, face_rect)
	# 5. 内圈细线（顶部亮线在 _draw_svg_face 里和表面一起画）。
	if ring_color.a > 0.0:
		var ring: StyleBoxFlat = _flat(4, maxf(face_r - ring_inset, 0.0), Color(0, 0, 0, 0))
		ring.draw_center = false
		ring.border_color = ring_color
		ring.set_border_width_all(1)
		ring.draw(to_canvas_item, face_rect.grow(-ring_inset))


## 渐变或带亮线的表面：SVG 圆角矩形按实际高度栅格化，左右两段圆角原样，中间一列横向拉伸。
## 亮线是沿边的一道描边，裁在表面里，透明度从顶部往下淡出，所以在两端自然消失。
## 按屏幕缩放倍数出图，再用 1/倍数 的变换画回来，贴图像素和屏幕像素一比一，边缘清晰。
func _draw_svg_face(to_canvas_item: RID, face_rect: Rect2, face_r: float) -> void:
	if face_rect.size.x <= 0.0 or face_rect.size.y <= 0.0:
		return
	var k := _screen_scale()
	var corner := ceilf(face_r)
	var height := maxf(roundf(face_rect.size.y), 1.0)
	var width := 2.0 * corner + 2.0
	var key := "%d:%d:%d:%s:%s:%s:%.1f" % [corner, height, k, face_top.to_html(), face_bottom.to_html(), highlight_color.to_html(), highlight_width]
	var texture: Texture2D = _faces.get(key)
	if texture == null:
		var shape := 'width="%d" height="%d" rx="%.2f" ry="%.2f"' % [width, height, face_r, face_r]
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d"><defs>' % [width, height]
		svg += '<linearGradient id="g" x1="0" y1="0" x2="0" y2="1">'
		svg += '<stop offset="0" stop-color="#%s" stop-opacity="%.4f"/>' % [face_top.to_html(false), face_top.a]
		svg += '<stop offset="1" stop-color="#%s" stop-opacity="%.4f"/>' % [face_bottom.to_html(false), face_bottom.a]
		svg += '</linearGradient>'
		svg += '<linearGradient id="h" x1="0" y1="0" x2="0" y2="1">'
		svg += '<stop offset="0" stop-color="#%s" stop-opacity="%.4f"/>' % [highlight_color.to_html(false), highlight_color.a]
		svg += '<stop offset="%.3f" stop-color="#%s" stop-opacity="0"/>' % [clampf(face_r / height, 0.15, 0.5), highlight_color.to_html(false)]
		svg += '</linearGradient><clipPath id="c"><rect %s/></clipPath></defs>' % shape
		svg += '<rect %s fill="url(#g)"/>' % shape
		if highlight_color.a > 0.0:
			svg += '<rect %s fill="none" stroke="url(#h)" stroke-width="%.2f" clip-path="url(#c)"/>' % [shape, highlight_width * 2.0]
		svg += '</svg>'
		var image := Image.new()
		image.load_svg_from_string(svg, k)
		texture = ImageTexture.create_from_image(image)
		_faces[key] = texture
	var margin := Vector2(corner * k, 0)
	RenderingServer.canvas_item_add_set_transform(to_canvas_item, Transform2D(0.0, Vector2.ONE / k, 0.0, Vector2.ZERO))
	RenderingServer.canvas_item_add_nine_patch(to_canvas_item, Rect2(face_rect.position * k, face_rect.size * k), Rect2(), texture.get_rid(), margin, margin)
	RenderingServer.canvas_item_add_set_transform(to_canvas_item, Transform2D.IDENTITY)


## 画布到屏幕的缩放（canvas_items 拉伸、高分屏），取整到 1..4。
static func _screen_scale() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return 1.0
	var visible := tree.root.get_visible_rect().size
	if visible.y <= 0.0:
		return 1.0
	return clampf(roundf(float(tree.root.size.y) / visible.y), 1.0, 4.0)


func _flat(index: int, r: float, color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = _layers[index]
	style.bg_color = color
	style.draw_center = true
	style.border_blend = false
	style.set_border_width_all(0)
	style.shadow_size = 0
	style.set_corner_radius_all(int(r))
	style.corner_detail = 12
	style.anti_aliasing = true
	return style
