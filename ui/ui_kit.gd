extends RefCounted
## 游戏 UI 骨架：按 ui_style.gd 的 TOKENS 生成主题，并提供常用部件和布局函数。
##
## 用法：
##   const UiKit = preload("res://ui/ui_kit.gd")
##   var hud := UiKit.hud(self)                                  # 已套主题、铺满屏幕的根节点
##   var corner := UiKit.pin(UiKit.hbox(hud), Control.PRESET_TOP_RIGHT)
##   UiKit.icon_button(corner, "pause", _on_pause)
##   var card := UiKit.pin(UiKit.panel(hud), Control.PRESET_TOP_LEFT)
##   UiKit.label(card, "0", "Hero")
##
## 写 UI 前先读（给 agent）。怎么从目标图量配色和厚度、贴图边框怎么出、键盘怎么验，
## 见 game-3d-development Skill 的 references/ui.md。
## 1. M0 首次可玩可用默认 TOKENS 和可读字体，先搭最简布局；缺字提前处理。
##    M2 画面对照时再打开目标图，把颜色、字体角色、圆角、厚度边、投影和字号填进 ui_style.gd。写成一句「深色金边面板」再照着做，会丢掉投影、
##    渐变、厚度和字重，做出来的就是平的程序员 UI。
## 2. 立体感来自光照结构，不来自描边：表面上亮下暗、底下一道更深的厚度边、贴地的一圈投影。
##    四周等宽的描边只会读成贴纸轮廓。没有描边就让 *_outline 保持透明。
##    厚度是层级手段，不是每个部件都要做成 3D：主操作最厚，普通按钮次之，暂停、设置这类工具按钮
##    很薄或没有，分别填 primary_depth / button_depth / icon_depth / panel_depth；投影同理，
##    可按角色填 *_shadow（没写就用 shadow）。数值从目标图的边缘剖面量，不要凭感觉给；
##    厚度边和投影的亮度要贴近背后画面，部件才和画面融在一起，投影一深，UI 就浮在画面上。
## 3. 钉在屏幕边角的用 pin()，横向铺开的用 pin_wide()，跟着场景物体走的（名牌、气泡、头顶数值）
##    用 world_anchor.gd。不要把整套 UI 按基准分辨率等比缩放后居中：屏幕更宽或更高时四角会缩进，
##    手摆的 2D 位置也会和 3D 物体错开。
## 4. 字号只用主题里的几档（Hero/Display/Title/Number/正文/Caption），一屏最多三四档。
##    需要新的层级时改 TOKENS，不要在各处写不同的 font_size。
## 5. 设计要求、但目标图里没画的信息（角色、状态、上一步操作）放进已有部件里（小标签、面板的一行），
##    不要在画面上另起散落的文字。同屏文字量以目标图为准。
## 6. 图标用 icon()/icon_button()/badge()，不要用字体里的 ♪、Ⅱ、× 这类字符：字体未必有这个字，
##    风格也和 UI 不一致。
## 7. 文字直接浮在 3D 画面上时用 scene_* 颜色（根主题默认如此）；放进 panel() 的文字自动换成面板字色。
##    浮字要和背后的画面拉开对比，靠 scene_text_shadow 的阴影或描边保证可读。
## 8. 按钮至少 TOKENS.touch_min 见方（手机触控：短边 720 的基准画面下约 80，即 44pt）。不要给 Button 手写 StyleBox。
## 9. 一局里的特殊部件（名牌、计分卡、能量条外框）先用这里的部件组合；要新外观时用 surface()
##    按 TOKENS 做一个 StyleBox，改几个属性后 add_theme_stylebox_override，不要回到纯色 StyleBoxFlat，
##    也不要自己用 draw_* 或多边形画圆角（Compatibility 渲染器下边缘会有锯齿）。
## 10. 目标图里的边框有雕花、纹理、金属件这类参数画不出来的质感时，不要用颜色和厚度去凑：用出图工具
##    出 UI 素材图，切成九宫格，在 TOKENS.frames 里指向切出来的 frames.json（出图提示词和切图工具见
##    game-3d-development Skill 的 references/ui.md）。写了贴图边框的部件（panel、dialog、button、slot、
##    bar、portrait…）自动换成贴图，没写的照旧按配色画。
## 11. 键盘和手柄：HUD 根节点禁用焦点，游戏中按空格、回车不会误触屏幕按钮；背包、对话选项、弹窗这类
##    要用方向键选的界面放进 menu() 或 modal()，它们显示时把焦点给 default_focus 或第一个可用的按钮，
##    隐藏时还回去；可以叠放，只有最上层接焦点和 Esc。页签用 Q / E 切。菜单打开期间要停掉游戏自己的输入。
##    焦点框的颜色是 TOKENS.focus。
##
## 主题里的变体（theme_type_variation）：
##   Label：Hero（大数字）、Display（标题展示字，强调色）、Title、Number、Caption、Accent、TagLabel、
##          Count（格子角上的数量、快捷键）、PlateLabel（标题牌上的字）
##   Button：默认（次按钮）、PrimaryButton、DangerButton（丢弃、删除这类破坏性操作）、SmallButton、
##           IconButton、SlotButton（物品格、技能格）
##   PanelContainer：默认（有厚度的面板）、PanelActive（强调边，当前回合、选中）、FlatPanel（无厚度，
##                   用于面板里再分区）、Tag（小标签）、Badge（圆形徽章）、ModalPanel（弹窗）、
##                   DialogPanel（对话框）、PortraitFrame（头像框）、BarFrame（带边框的条）、
##                   TitlePlate（骑在面板上沿的标题牌，用 titled()）
##   ProgressBar、HSlider：凹槽底 + 主色填充；TabContainer、滚动条、Tooltip 也已套主题

const UiBox = preload("res://ui/ui_box.gd")
const UiFrame = preload("res://ui/ui_frame.gd")
const UiMenu = preload("res://ui/ui_menu.gd")
const Style = preload("res://ui/ui_style.gd")
const PILL := 999.0
## 图标按显示尺寸的这个倍数栅格化，画布放大（canvas_items 拉伸、高分屏）时仍然清晰。
const ICON_OVERSAMPLE := 3.0

static var _theme: Theme
static var _surface_theme: Theme
static var _fonts := {}
static var _icons := {}
static var _frames: Variant = null

## 风格文件没写时用的语义色。血、蓝、经验、稀有度这些颜色玩家有固定预期，换风格时一般只调明暗。
const DEFAULT_COLORS := {
	"hp": Color("#d8434b"),
	"mp": Color("#3f86e0"),
	"xp": Color("#e3b341"),
	"positive": Color("#5cbf61"),
	"danger": Color("#e0503f"),
	"rarity_common": Color("#c9c4b8"),
	"rarity_uncommon": Color("#5cbf61"),
	"rarity_rare": Color("#3f8de0"),
	"rarity_epic": Color("#a65ee0"),
	"rarity_legendary": Color("#f0952c"),
}
## 切图工具切出的部件。
const FRAME_PARTS := ["panel", "dialog", "button", "slot", "bar", "portrait", "plate", "primary", "danger"]
## 部件没有自己的贴图时，依次借用这些部件的贴图。
const FRAME_FALLBACK := {
	"modal": ["panel"],
	"dialog": ["panel"],
	"tooltip": ["panel"],
	"primary": ["button"],
	"danger": ["button"],
	"small": ["button"],
	"icon": ["button"],
	"tab": ["button"],
}


## 清掉缓存的主题、字体和图标。hud() 建的根节点退出场景树时自动调用；
## 否则静态缓存会拖到进程退出，引擎报 "resources still in use at exit"。
static func release() -> void:
	_theme = null
	_surface_theme = null
	_fonts.clear()
	_icons.clear()
	_frames = null
	UiBox.clear_cache()
	UiFrame.clear_cache()


static func token(key: String) -> Variant:
	return Style.TOKENS[key]


## 可选 token：风格文件没写就用 fallback 那一项的值。
static func token_or(key: String, fallback: String) -> Variant:
	return Style.TOKENS.get(key, Style.TOKENS[fallback])


## 语义色（hp、mp、xp、positive、danger、rarity_*）：风格文件没写就用 DEFAULT_COLORS。
static func color(key: String) -> Color:
	return Style.TOKENS.get(key, DEFAULT_COLORS.get(key, token("accent")))


# ---------- 字体 ----------

## 可变字体（一个文件含全部字重，文件名常带 [wght]）按角色设的字重，风格文件可以用 font_weight_<角色> 改。
## 不设就用文件自己的默认字重：Google Fonts 的 NotoSansSC[wght].ttf 默认是 100，中文细如发丝。
## 静态字体（Regular、Bold 各一个文件）没有字重轴，不受影响：要粗体就把 Bold 文件填进 font_bold。
const FONT_WEIGHTS := {"body": 400, "bold": 700, "display": 700, "serif": 500}


## role：body、bold、display。角色没写字体时用 font_body，都没写用引擎默认字体（没有中文）；
## 不论哪种，缺字都依次落到 TOKENS.font_fallback，所以中文字体放进 font_fallback 三个角色都能补字。
static func font(role: String) -> Font:
	if _fonts.has(role):
		return _fonts[role]
	var weight: int = Style.TOKENS.get("font_weight_" + role, FONT_WEIGHTS.get(role, 400))
	var base: Font = _font_file(token("font_" + role))
	if base == null and role != "body":
		base = _font_file(token("font_body"))
	var variation := FontVariation.new()
	variation.base_font = base if base else ThemeDB.get_project_theme().default_font
	variation.variation_opentype = _weight_axis(variation.base_font, weight)
	if role == "serif":
		# Cormorant Garamond defaults to old-style figures (1 reads like I); HUD counts need lining.
		variation.opentype_features = {"lnum": 1}
	var fallbacks: Array[Font] = []
	for fallback_path in token("font_fallback"):
		var fallback := _font_file(fallback_path)
		if fallback:
			fallbacks.append(_weighted(fallback, weight))
	var theme: Theme = ThemeDB.get_project_theme()
	if theme != null and theme.default_font != null:
		fallbacks.append(theme.default_font)
	variation.fallbacks = fallbacks
	preload("res://client/ui_fonts.gd").disable_system_fallback(variation)
	_fonts[role] = variation
	return variation


## 字体有字重轴时返回 {wght: 字重}（夹在字体支持的范围内），没有返回空字典。
static func _weight_axis(base: Font, weight: int) -> Dictionary:
	var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
	var axes := base.get_supported_variation_list()
	if not axes.has(tag):
		return {}
	var limits: Vector3i = axes[tag]
	return {tag: clampi(weight, limits.x, limits.y)}


## 补字字体也按角色的字重：中文多半来自补字字体，只给基础字体设字重，中文照样是文件的默认字重。
static func _weighted(base: Font, weight: int) -> Font:
	var axis := _weight_axis(base, weight)
	if axis.is_empty():
		return base
	var variation := FontVariation.new()
	variation.base_font = base
	variation.variation_opentype = axis
	return variation


## 读字体文件。写了路径却读不到（拼错、没导入）时报警告：不然会安静地退回默认字体，中文显示成方块。
static func _font_file(path: String) -> Font:
	if path.is_empty():
		return null
	if not ResourceLoader.exists(path):
		push_warning("UiKit: 字体 %s 读不到（路径不对或没导入），退回默认字体" % path)
		return null
	return load(path)


# ---------- 图标 ----------

## 24 格的 SVG 片段，颜色写 "C"。需要新图标就在这里加一条，保持线宽和圆角一致。
const ICONS := {
	"pause": '<rect x="6.2" y="5" width="4.3" height="14" rx="2.15" fill="C"/><rect x="13.5" y="5" width="4.3" height="14" rx="2.15" fill="C"/>',
	"play": '<path d="M8 5.5v13l10.5-6.5z" fill="C" stroke="C" stroke-width="1.5" stroke-linejoin="round"/>',
	"speaker": '<path d="M4 9.2h3.6L12.4 5v14l-4.8-4.2H4z" fill="C" stroke="C" stroke-width="1.2" stroke-linejoin="round"/><path d="M15.6 8.6a4.8 4.8 0 0 1 0 6.8M18.4 5.9a8.6 8.6 0 0 1 0 12.2" stroke="C" stroke-width="2" fill="none" stroke-linecap="round"/>',
	"speaker_off": '<path d="M4 9.2h3.6L12.4 5v14l-4.8-4.2H4z" fill="C" stroke="C" stroke-width="1.2" stroke-linejoin="round"/><path d="M16 9.5l5 5M21 9.5l-5 5" stroke="C" stroke-width="2" fill="none" stroke-linecap="round"/>',
	"help": '<path d="M8.8 9.2a3.2 3.2 0 1 1 4.6 2.9c-.9.5-1.4 1.2-1.4 2.2v.7" stroke="C" stroke-width="2.3" fill="none" stroke-linecap="round"/><circle cx="12" cy="18.6" r="1.35" fill="C"/>',
	"info": '<circle cx="12" cy="12" r="8.5" fill="none" stroke="C" stroke-width="2"/><circle cx="12" cy="8" r="1.3" fill="C"/><path d="M12 11v6" stroke="C" stroke-width="2" stroke-linecap="round"/>',
	"close": '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11" stroke="C" stroke-width="2.4" stroke-linecap="round"/>',
	"back": '<path d="M14.5 5.5L8 12l6.5 6.5" stroke="C" stroke-width="2.4" fill="none" stroke-linecap="round" stroke-linejoin="round"/>',
	"restart": '<path d="M18.5 12a6.5 6.5 0 1 1-2-4.7" stroke="C" stroke-width="2.3" fill="none" stroke-linecap="round"/><path d="M17.5 3.8v4.4h-4.4" stroke="C" stroke-width="2.3" fill="none" stroke-linecap="round" stroke-linejoin="round"/>',
	"settings": '<path d="M5 7h14M5 12h14M5 17h14" stroke="C" stroke-width="1.8" stroke-linecap="round"/><circle cx="9" cy="7" r="2.2" fill="C"/><circle cx="15" cy="12" r="2.2" fill="C"/><circle cx="8" cy="17" r="2.2" fill="C"/>',
	"bolt": '<path d="M13.5 3L6 13.2h5.2L10 21l8-10.6h-5.3z" fill="C" stroke="C" stroke-width="1.4" stroke-linejoin="round"/>',
	"star": '<path d="M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.8L12 16.8l-5.2 2.8 1-5.8-4.3-4.1 5.9-.8z" fill="C" stroke="C" stroke-width="1.2" stroke-linejoin="round"/>',
	"heart": '<path d="M12 20s-7.5-4.6-7.5-10A4.3 4.3 0 0 1 12 7.2 4.3 4.3 0 0 1 19.5 10C19.5 15.4 12 20 12 20z" fill="C"/>',
	"dot": '<circle cx="12" cy="12" r="8" fill="C"/>',
	# Game icons (BRAINROT.EXE): weapon silhouettes for the chapter-2 status bar and touch buttons,
	# and the access-card slot.
	"wpn_pistol": '<path d="M3 7h15l1 1v3h-8l-1 1v1.5l-2 4.5H4.5l1.5-5H4L3 11z" fill="C"/>',
	"wpn_axe": '<path d="M6 21l9-9" stroke="C" stroke-width="2.4" stroke-linecap="round"/><path d="M12 6c3-3 7-3 9 0-2 1-3 3-3 6-3-1-5-3-6-6z" fill="C"/>',
	"wpn_rifle": '<path d="M1 10h13l1-1h6v2h-3l-1 2h-3l-1 3h-2l1-3H8l-2 5H4l1-5H1z" fill="C"/>',
	"wpn_shotgun": '<path d="M1 10h15l2-1h5v2h-4l-2 1h-4v2H8l-1-1H5l-1 4H2l1-4H1z" fill="C"/>',
	"wpn_revolver": '<path d="M2 8h14l2-1h4v3h-4l-1 2h-3l-1 2.5-2 4H6l1.6-4.5L6 12H2z" fill="C"/><circle cx="12" cy="10.5" r="2.4" fill="none" stroke="C" stroke-width="1.2"/>',
	"wpn_dbs": '<path d="M1 9h17l2-1h3v2h-3l-2 1H8l-1 2H5l-1 5H2l1-5H1z" fill="C"/><path d="M1 12.4h17" stroke="C" stroke-width="1" opacity=".5"/>',
	"wpn_chaingun": '<path d="M1 9h5v6H1z M6 8h6v8H6z" fill="C"/><path d="M12 9h10v1.4H12z M12 11.3h10v1.4H12z M12 13.6h10V15H12z" fill="C"/>',
	"wpn_plasma": '<path d="M2 11h10l2-2h6v6h-6l-2-2H5l-1 5H2z" fill="C"/><circle cx="19" cy="12" r="1.6" fill="none" stroke="C" stroke-width="1.2"/>',
	"wpn_rail": '<path d="M1 12h20l2-1.2v2.4L21 12z" fill="C"/><path d="M4 8h10M4 16h10M8 8v8M12 8v8" stroke="C" stroke-width="1.6" fill="none"/>',
	"wpn_rocket": '<path d="M2 9h12l5 3-5 3H2z" fill="C"/><path d="M14 9l3-3h3l-2 3.2M14 15l3 3h3l-2-3.2" stroke="C" stroke-width="1.4" fill="none" stroke-linejoin="round"/>',
	"wpn_grenade": '<circle cx="12" cy="14" r="6.2" fill="C"/><path d="M10 7.2h4l1-3h-6z" fill="C"/><path d="M16 5l3-2" stroke="C" stroke-width="1.6" stroke-linecap="round"/>',
	"wpn_chainsaw": '<path d="M3 10h6l1 3-1 4H4z" fill="C"/><path d="M10 11h12v4H10z" fill="none" stroke="C" stroke-width="1.6"/><path d="M12 11v-1.6M14.5 11v-1.6M17 11v-1.6M19.5 11v-1.6M12 15v1.6M14.5 15v1.6M17 15v1.6M19.5 15v1.6" stroke="C" stroke-width="1.4"/>',
	"flow_blood": '<path d="M12 3s-6 7-6 11a6 6 0 0 0 12 0c0-4-6-11-6-11z" fill="C"/>',
	"flow_marksman": '<circle cx="12" cy="12" r="7.5" fill="none" stroke="C" stroke-width="2"/><path d="M12 2v5M12 17v5M2 12h5M17 12h5" stroke="C" stroke-width="2" stroke-linecap="round"/>',
	"flow_barrage": '<path d="M5 5l6 7-6 7M13 5l6 7-6 7" stroke="C" stroke-width="2.6" fill="none" stroke-linecap="round" stroke-linejoin="round"/>',
	"flow_demolition": '<path d="M12 3l2 5 5-2-2 5 5 2-5 2 2 5-5-2-2 5-2-5-5 2 2-5-5-2 5-2-2-5 5 2z" fill="C"/>',
	"keycard": '<rect x="3" y="5" width="18" height="14" rx="2" fill="none" stroke="C" stroke-width="2"/><rect x="6" y="9" width="7" height="2" fill="C"/><rect x="6" y="13" width="10" height="2" fill="C"/>',
	"lock": '<rect x="5" y="10" width="14" height="10" rx="2" fill="none" stroke="C" stroke-width="2"/><path d="M8 10V7.5a4 4 0 0 1 8 0V10" fill="none" stroke="C" stroke-width="2"/><circle cx="12" cy="15" r="1.6" fill="C"/>',
	"fire": '<circle cx="12" cy="12" r="7" fill="none" stroke="C" stroke-width="2"/><path d="M12 2v6M12 16v6M2 12h6M16 12h6" stroke="C" stroke-width="2" stroke-linecap="round"/>',
	"jump": '<path d="M12 4l7 7h-4v8H9v-8H5z" fill="C"/>',
	"kick": '<path d="M5 4h4v8l9 3v4H5z" fill="C"/>',
	"reload": '<path d="M18.5 12a6.5 6.5 0 1 1-2-4.7" stroke="C" stroke-width="2.3" fill="none" stroke-linecap="round"/><path d="M17.5 3.8v4.4h-4.4" stroke="C" stroke-width="2.3" fill="none" stroke-linecap="round" stroke-linejoin="round"/>',
	"aim": '<circle cx="12" cy="12" r="8" fill="none" stroke="C" stroke-width="2"/><circle cx="12" cy="12" r="2.2" fill="C"/>',
	"swap": '<path d="M4 8h13l-3-3M20 16H7l3 3" stroke="C" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/>',
	"hand": '<path d="M8 21v-9l-2-2V6h2v4h1V4h2v6h1V3h2v7h1V5h2v9l-2 7z" fill="C"/>',
	"occult_garlic": '<path d="M12 5c-1 4-6 5-6 10a6 6 0 0 0 12 0c0-5-5-6-6-10z" fill="none" stroke="C" stroke-width="1.8"/><path d="M12 11v9M8 10l2 3M16 10l-2 3" stroke="C" stroke-width="1.5" fill="none" stroke-linecap="round"/>',
	"occult_water": '<path d="M12 3s-6 7-6 11a6 6 0 0 0 12 0c0-4-6-11-6-11z" fill="none" stroke="C" stroke-width="1.8"/><path d="M8 15c1 2 3 3 5 2" stroke="C" stroke-width="1.8" fill="none" stroke-linecap="round"/>',
	"occult_tome": '<path d="M12 6C9 4 6 4 3 5v13c3-1 6-1 9 1 3-2 6-2 9-1V5c-3-1-6-1-9 1v13" fill="none" stroke="C" stroke-width="1.7" stroke-linejoin="round"/><path d="M12 8v5M9.5 10.5h5" stroke="C" stroke-width="1.5"/>',
	"occult_bolt": '<path d="M12 2l4 7-2 3 2 3-4 7-4-7 2-3-2-3z" fill="none" stroke="C" stroke-width="1.7" stroke-linejoin="round"/><circle cx="12" cy="12" r="2" fill="C"/>',
}


## 按名字取图标，px 是显示尺寸。SVG 在运行时按 px × ICON_OVERSAMPLE 栅格化，不经过导入；
## 放进 Button 时由主题的 icon_max_width 缩回显示尺寸，放进 TextureRect 时用 icon_rect()。
static func icon(name: String, px := -1, color: Variant = null) -> Texture2D:
	var size: int = token("icon_size") if px <= 0 else px
	var tint: Color = color if color is Color else token("text")
	var key := "%s:%d:%s" % [name, size, tint.to_html()]
	if _icons.has(key):
		return _icons[key]
	var body: String = ICONS[name]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">%s</svg>' % body.replace('"C"', '"#%s"' % tint.to_html(false))
	var image := Image.new()
	image.load_svg_from_string(svg, size * ICON_OVERSAMPLE / 24.0)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_icons[key] = texture
	return texture


## 独立摆放的图标（徽章里、文字旁）。
static func icon_rect(parent: Node, name: String, px := -1, color: Variant = null) -> TextureRect:
	var size: int = token("icon_size") if px <= 0 else px
	var node := TextureRect.new()
	node.texture = icon(name, size, color)
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	node.custom_minimum_size = Vector2(size, size)
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node


# ---------- 样式 ----------

## 按 TOKENS 做一块表面。kind：surface（面板、次按钮）、primary（主按钮、填充）、accent（徽章、标签）。
## role 决定厚度和投影取哪一档：panel、button、primary、icon。
## 返回的 UiBox 可以再改属性（radius、depth、outline_color…）后用于 add_theme_stylebox_override。
static func surface(kind := "surface", radius := -1.0, depth := -1.0, role := "panel") -> UiBox:
	var style := UiBox.new()
	if kind == "danger" and not Style.TOKENS.has("danger_top"):
		# 风格文件没写 danger_* 时，按语义色 danger 配一套，外轮廓和亮线沿用主按钮的。
		var c := color("danger")
		style.face_top = c.lightened(0.12)
		style.face_bottom = c.darkened(0.12)
		style.side_color = c.darkened(0.4)
		style.outline_color = token("primary_outline")
		style.highlight_color = token("primary_highlight")
	else:
		style.face_top = token(kind + "_top")
		style.face_bottom = token(kind + "_bottom")
		style.side_color = token(kind + "_side")
		style.outline_color = token(kind + "_outline")
		style.highlight_color = token(kind + "_highlight")
	style.outline_width = token("outline_width")
	style.radius = token("radius") if radius < 0.0 else radius
	style.depth = token_or(role + "_depth", "button_depth") if depth < 0.0 else depth
	style.shadow_color = token_or(role + "_shadow", "shadow")
	style.shadow_size = token("shadow_size")
	style.shadow_offset = token("shadow_offset")
	return style


## 凹槽：进度条和滑条的底。
static func groove(radius := PILL) -> UiBox:
	var style := UiBox.new()
	style.face_top = token("groove")
	style.face_bottom = token("groove")
	style.side_color = token("groove_shadow")
	style.depth = 3.0
	style.inset = true
	style.radius = radius
	return style


## 贴图边框。TOKENS.frames 是切图工具写的 frames.json 路径（或同结构的字典），
## TOKENS.frame_overrides 可以按部件改 scale 等字段。部件没有贴图时按 FRAME_FALLBACK 借用，都没有返回 null。
## 借用的部件也能单独覆盖：{"tab": {"scale": 0.3}} 只让页签的边框变细，不影响按钮。
static func frame(part: String) -> UiFrame:
	var specs := _frame_specs()
	for name in [part] + FRAME_FALLBACK.get(part, []):
		if specs.has(name):
			var spec: Dictionary = specs[name]
			if name != part:
				spec = spec.duplicate()
				spec.merge(Style.TOKENS.get("frame_overrides", {}).get(part, {}), true)
			var style := UiFrame.new()
			style.texture = load(spec.texture)
			var m: Array = spec.margin
			style.margin = Vector4(m[0], m[1], m[2], m[3])
			style.scale = float(spec.get("scale", 1.0))
			style.tile = bool(spec.get("tile", false))
			style.fixed = bool(spec.get("fixed", false))
			var pad: Array = spec.get("padding", m)
			style.content_margin_left = pad[0] * style.scale
			style.content_margin_top = pad[1] * style.scale
			style.content_margin_right = pad[2] * style.scale
			style.content_margin_bottom = pad[3] * style.scale
			return style
	return null


static func _frame_specs() -> Dictionary:
	if _frames is Dictionary:
		return _frames
	var source: Variant = Style.TOKENS.get("frames", {})
	var parts := {}
	if source is String and FileAccess.file_exists(source):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(source))
		if data is Dictionary:
			parts = data.get("parts", {}).duplicate(true)
	elif source is String and not source.is_empty():
		push_warning("UiKit: TOKENS.frames 指向的 %s 不存在，全部按配色画" % source)
	elif source is Dictionary:
		parts = source.duplicate(true)
	var overrides: Dictionary = Style.TOKENS.get("frame_overrides", {})
	for name in overrides:
		if parts.has(name):
			parts[name].merge(overrides[name], true)
		elif not FRAME_PARTS.has(name) and not FRAME_FALLBACK.has(name):
			push_warning("UiKit: frame_overrides 里的 %s 不是贴图部件，没有效果" % name)
	for name in parts.keys():
		# 切图后没导入时贴图读不到，画出来是空的：报警告，这个部件退回按配色画。
		if not ResourceLoader.exists(parts[name].texture):
			push_warning("UiKit: 贴图边框 %s 读不到（切图后要运行 engine-cli check import），%s 按配色画" % [parts[name].texture, name])
			parts.erase(name)
	_frames = parts
	return parts


## 贴图部件上的字色：内底颜色来自切图（frames.json 的 interior）。同一提示词出两次，按钮、头像框的
## 内底可能一张浅一张深，所以对比度不够（低于 3:1）时自动换成深色字或浅色字（TOKENS.text_dark / text_light）。
static func ink(part: String, preferred: Color) -> Color:
	var specs := _frame_specs()
	for name in [part] + FRAME_FALLBACK.get(part, []):
		if specs.has(name):
			if not specs[name].has("interior"):
				return preferred
			var ground := Color(specs[name].interior)
			if _contrast(preferred, ground) >= 3.0:
				return preferred
			var dark: Color = Style.TOKENS.get("text_dark", Color("#2b1d12"))
			var light: Color = Style.TOKENS.get("text_light", Color("#fff8ec"))
			return dark if _contrast(dark, ground) >= _contrast(light, ground) else light
	return preferred


## WCAG 对比度：亮度要先转到线性空间再算，直接用 sRGB 值会高估中间调（木头、皮革这类颜色）。
static func _contrast(a: Color, b: Color) -> float:
	var la := a.srgb_to_linear().get_luminance() + 0.05
	var lb := b.srgb_to_linear().get_luminance() + 0.05
	return maxf(la, lb) / minf(la, lb)


## 内边距。UiBox 由 _margins 按厚度边算；贴图边框取「切图量出的边框厚度」和 h/v 中较大的一个：
## 两者相加的话，边框厚的风格里小按钮的图标会被挤没。
static func _pad(style: StyleBox, h: float, v: float) -> StyleBox:
	if style is UiBox:
		return _margins(style, h, v)
	style.content_margin_left = maxf(style.content_margin_left, h)
	style.content_margin_right = maxf(style.content_margin_right, h)
	style.content_margin_top = maxf(style.content_margin_top, v)
	style.content_margin_bottom = maxf(style.content_margin_bottom, v)
	return style


## 部件的外观：有贴图边框用贴图，否则用 fallback（按配色画的 UiBox）。
static func _part(part: String, fallback: StyleBox, h: float, v: float) -> StyleBox:
	var textured := frame(part)
	return _pad(textured if textured else fallback, h, v)


## 键盘、手柄的焦点框：控件外面一圈 TOKENS.focus 色的细环。整圈描边的 StyleBoxFlat 抗锯齿正常
## （只有上边框时两端才会留亮点，见 ui_box.gd）。
static func focus_ring(radius: float) -> StyleBoxFlat:
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = Style.TOKENS.get("focus", token("active_outline"))
	ring.set_border_width_all(3)
	ring.set_expand_margin_all(4)
	ring.set_corner_radius_all(int(minf(radius, 64.0) + 4.0))
	ring.corner_detail = 12
	ring.anti_aliasing = true
	return ring


static func _margins(style: UiBox, h: float, v: float) -> UiBox:
	style.content_margin_left = h
	style.content_margin_right = h
	style.content_margin_top = v
	style.content_margin_bottom = v + style.depth - style.sink
	return style


static func _label_type(t: Theme, type: String, font_role: String, size: int, color: Color) -> void:
	if type != "Label":
		t.set_type_variation(type, "Label")
	t.set_font("font", type, font(font_role))
	t.set_font_size("font_size", type, size)
	t.set_color("font_color", type, color)
	t.set_color("font_shadow_color", type, token("scene_text_shadow"))
	t.set_constant("shadow_offset_x", type, 0)
	t.set_constant("shadow_offset_y", type, 2)
	t.set_constant("shadow_outline_size", type, 3)


## 一种按钮的全部状态：常态有厚度；悬停提亮；按下时表面下沉、厚度变薄、文字跟着下移。
## part 有贴图边框时改用贴图：悬停提亮、按下压暗并下移 1 像素、禁用变灰。
static func _button_type(t: Theme, type: String, kind: String, role: String, radius: float, h: float, v: float, text_color: Color, size: int, part := "") -> void:
	if type != "Button":
		t.set_type_variation(type, "Button")
	var textured := frame(part) if part != "" else null
	if textured:
		_frame_button_states(t, type, _pad(textured, h, v))
		text_color = ink(part, text_color)
	else:
		_box_button_states(t, type, _margins(surface(kind, radius, -1.0, role), h, v), v)
	t.set_stylebox("focus", type, focus_ring(radius))
	t.set_font("font", type, font("bold"))
	t.set_font_size("font_size", type, size)
	t.set_constant("icon_max_width", type, token("icon_size"))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(state, type, text_color)
	t.set_color("font_disabled_color", type, Color(text_color, 0.45))
	for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		t.set_color(state, type, Color.WHITE)
	t.set_color("icon_disabled_color", type, Color(1, 1, 1, 0.45))


static func _frame_button_states(t: Theme, type: String, normal: UiFrame) -> void:
	t.set_stylebox("normal", type, normal)
	var hover: UiFrame = normal.duplicate()
	hover.modulate = Color(1.12, 1.12, 1.12)
	t.set_stylebox("hover", type, hover)
	var pressed: UiFrame = normal.duplicate()
	pressed.modulate = Color(0.84, 0.84, 0.84)
	pressed.offset = Vector2(0, 1)
	pressed.content_margin_top += 1
	pressed.content_margin_bottom -= 1
	t.set_stylebox("pressed", type, pressed)
	t.set_stylebox("hover_pressed", type, pressed)
	var disabled: UiFrame = normal.duplicate()
	disabled.modulate = Color(0.62, 0.62, 0.62, 0.7)
	t.set_stylebox("disabled", type, disabled)


static func _box_button_states(t: Theme, type: String, normal: UiBox, v: float) -> void:
	t.set_stylebox("normal", type, normal)
	var hover: UiBox = normal.duplicate()
	hover.face_top = hover.face_top.lightened(0.08)
	hover.face_bottom = hover.face_bottom.lightened(0.08)
	t.set_stylebox("hover", type, hover)
	var pressed: UiBox = normal.duplicate()
	pressed.sink = maxf(pressed.depth - 1.0, 0.0)
	pressed.shadow_size = pressed.shadow_size * 0.4
	pressed.shadow_offset = pressed.shadow_offset * 0.3
	pressed.face_top = pressed.face_top.darkened(0.05)
	pressed.face_bottom = pressed.face_bottom.darkened(0.05)
	pressed.content_margin_top = v + pressed.sink
	pressed.content_margin_bottom = v + pressed.depth - pressed.sink
	t.set_stylebox("pressed", type, pressed)
	t.set_stylebox("hover_pressed", type, pressed)
	var disabled: UiBox = normal.duplicate()
	disabled.face_top = Color(disabled.face_top, disabled.face_top.a * 0.55)
	disabled.face_bottom = Color(disabled.face_bottom, disabled.face_bottom.a * 0.55)
	disabled.side_color = Color(disabled.side_color, disabled.side_color.a * 0.55)
	disabled.highlight_color = Color(0, 0, 0, 0)
	disabled.shadow_color = Color(0, 0, 0, 0)
	t.set_stylebox("disabled", type, disabled)


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font("body")
	t.default_font_size = token("size_body")
	var accent: Color = token("accent")
	var scene_text: Color = token("scene_text")

	# 根主题里的文字按「浮在 3D 画面上」配色；放进 panel() 的文字由 surface_theme() 改成面板字色。
	_label_type(t, "Label", "body", token("size_body"), scene_text)
	_label_type(t, "Hero", "display", token("size_hero"), scene_text)
	_label_type(t, "Display", "display", token("size_display"), accent)
	_label_type(t, "Title", "bold", token("size_title"), scene_text)
	_label_type(t, "Number", "display", token("size_number"), scene_text)
	_label_type(t, "Caption", "body", token("size_caption"), token("scene_text_muted"))
	_label_type(t, "Accent", "bold", token("size_body"), accent)
	# HUD v2: Cormorant Garamond numbers with Noto Serif SC fallback for Chinese labels.
	_label_type(t, "Serif", "serif", token("size_serif_label"), scene_text)
	_label_type(t, "SerifNumber", "serif", token("size_serif_number"), scene_text)
	_label_type(t, "SerifHero", "serif", token("size_serif_hero"), scene_text)
	t.set_constant("shadow_outline_size", "Serif", 2)
	t.set_constant("shadow_outline_size", "SerifNumber", 3)
	t.set_constant("shadow_outline_size", "SerifHero", 3)
	# D43-UI V2 HUD roles: one label family (serif reads, bold objective) with four explicit
	# steps, so the vitals/ammo/objective zones no longer share Title/Hero/Caption sizes with
	# the rest of the game.
	_label_type(t, "HudCaption", "serif", token("size_hud_caption"), token("scene_text_muted"))
	_label_type(t, "HudValue", "serif", token("size_hud_value"), scene_text)
	_label_type(t, "HudHero", "serif", token("size_hud_hero"), scene_text)
	_label_type(t, "HudObjective", "bold", token("size_hud_objective"), scene_text)
	for hud_type in ["HudCaption", "HudValue", "HudHero", "HudObjective"]:
		t.set_color("font_outline_color", hud_type, Color(0, 0, 0, 0.85))
		t.set_constant("outline_size", hud_type, 5)
		t.set_constant("shadow_outline_size", hud_type, 3)
	_label_type(t, "TagLabel", "bold", token("size_caption") - 2, token("text_on_accent"))
	t.set_constant("shadow_outline_size", "TagLabel", 0)
	t.set_color("font_shadow_color", "TagLabel", Color(0, 0, 0, 0))
	# 格子角上的数量、快捷键：小号粗体，深色描边保证压在图标上也看得清。
	_label_type(t, "Count", "bold", token("size_caption"), Color.WHITE)
	t.set_color("font_outline_color", "Count", Color(0, 0, 0, 0.85))
	t.set_constant("outline_size", "Count", 4)
	t.set_color("font_shadow_color", "Count", Color(0, 0, 0, 0))

	var br: float = token("button_radius")
	_button_type(t, "Button", "surface", "button", br, 26, 8, token("text"), token("size_button"), "button")
	_button_type(t, "PrimaryButton", "primary", "primary", br, 30, 8, token("text_on_primary"), token("size_button"), "primary")
	_button_type(t, "DangerButton", "danger", "primary", br, 30, 8, token_or("text_on_danger", "text_on_primary"), token("size_button"), "danger")
	_button_type(t, "SmallButton", "surface", "button", br, 18, 4, token("text"), token("size_body"), "small")
	_button_type(t, "IconButton", "surface", "icon", token("icon_radius"), 10, 8, token("text"), token("size_title"), "icon")
	_slot_type(t)

	var panel_style := _part("panel", surface("surface"), 20, 14)
	t.set_stylebox("panel", "PanelContainer", panel_style)
	var active: StyleBox = panel_style.duplicate()
	if active is UiBox:
		active.outline_color = token("active_outline")
		active.outline_width = maxf(active.outline_width, 2.0)
	else:
		active.modulate = Color(1.15, 1.12, 1.05)
	t.set_type_variation("PanelActive", "PanelContainer")
	t.set_stylebox("panel", "PanelActive", active)
	var flat := _margins(surface("surface", -1.0, 0.0), 16, 10)
	flat.shadow_color = Color(0, 0, 0, 0)
	t.set_type_variation("FlatPanel", "PanelContainer")
	t.set_stylebox("panel", "FlatPanel", flat)
	var tag := _margins(surface("accent", PILL, 0.0), 9, 1)
	tag.outline_color = Color(0, 0, 0, 0)
	tag.shadow_color = Color(0, 0, 0, 0)
	t.set_type_variation("Tag", "PanelContainer")
	t.set_stylebox("panel", "Tag", tag)
	var badge_style := _margins(surface("accent", PILL, 2.0), 0, 0)
	t.set_type_variation("Badge", "PanelContainer")
	t.set_stylebox("panel", "Badge", badge_style)
	var modal_box := surface("surface", float(token("radius")) + 6.0)
	modal_box.face_top = Color(modal_box.face_top, 1.0)
	modal_box.face_bottom = Color(modal_box.face_bottom, 1.0)
	modal_box.shadow_size = float(token("shadow_size")) * 2.5
	t.set_type_variation("ModalPanel", "PanelContainer")
	t.set_stylebox("panel", "ModalPanel", _part("modal", modal_box, 32, 26))
	t.set_type_variation("DialogPanel", "PanelContainer")
	t.set_stylebox("panel", "DialogPanel", _part("dialog", modal_box.duplicate(), 28, 18))
	var tooltip := _part("tooltip", modal_box.duplicate(), 14, 10)
	t.set_stylebox("panel", "TooltipPanel", tooltip)
	t.set_font("font", "TooltipLabel", font("body"))
	t.set_font_size("font_size", "TooltipLabel", token("size_caption"))
	t.set_color("font_color", "TooltipLabel", token("text"))
	# 头像框：贴图边框里的头像留在内边距以内；没有贴图时是强调色圆环。
	var portrait_box := surface("accent", PILL, 2.0)
	portrait_box.face_top = token("surface_bottom")
	portrait_box.face_bottom = token("surface_bottom")
	t.set_type_variation("PortraitFrame", "PanelContainer")
	t.set_stylebox("panel", "PortraitFrame", _part("portrait", _margins(portrait_box, 4, 4), 0, 0))
	# 带边框的条：外框在这里，里面的 ProgressBar 只画填充（见 bar()）。
	t.set_type_variation("BarFrame", "PanelContainer")
	t.set_stylebox("panel", "BarFrame", _part("bar", _margins(groove(), 3, 3), 0, 0))
	# 标题牌：有 plate 贴图用贴图（字色 text_on_plate，没写用面板正文色），没有就是强调色的小牌子。
	var plate_frame := frame("plate")
	t.set_type_variation("TitlePlate", "PanelContainer")
	t.set_stylebox("panel", "TitlePlate", _part("plate", _margins(surface("accent", float(token("radius")) * 0.6, 2.0), 22, 6), 26, 8))
	var plate_text: Color = Style.TOKENS.get("text_on_plate", token("text") if plate_frame else token("text_on_accent"))
	if plate_frame:
		plate_text = ink("plate", plate_text)
	_label_type(t, "PlateLabel", "display", token("size_title"), plate_text)
	t.set_color("font_shadow_color", "PlateLabel", Color(0, 0, 0, 0))

	var fill := surface("primary", PILL, 0.0)
	fill.outline_color = Color(0, 0, 0, 0)
	fill.shadow_color = Color(0, 0, 0, 0)
	t.set_stylebox("background", "ProgressBar", groove())
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_font("font", "ProgressBar", font("bold"))
	# 轨道加一圈面板描边：凹槽色贴近背景时，只剩把手看得见，玩家不知道能拖多远。
	# 用最上层的内圈细线，不用 outline：outline 是垫在最底下的整块，半透明的凹槽叠上去会被它染亮。
	var track := groove()
	track.ring_color = token("surface_outline")
	track.ring_inset = 0.0
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	t.set_stylebox("slider", "HSlider", track)
	var slider_fill: UiBox = fill.duplicate()
	slider_fill.content_margin_top = 5
	slider_fill.content_margin_bottom = 5
	t.set_stylebox("grabber_area", "HSlider", slider_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", slider_fill)
	t.set_icon("grabber", "HSlider", icon("dot", 30, token("primary_top")))
	t.set_icon("grabber_highlight", "HSlider", icon("dot", 34, token("primary_top").lightened(0.2)))
	t.set_constant("center_grabber", "HSlider", 1)
	t.set_stylebox("focus", "HSlider", focus_ring(PILL))
	_tab_type(t)
	_scroll_type(t)

	t.set_font("normal_font", "RichTextLabel", font("body"))
	t.set_font("bold_font", "RichTextLabel", font("bold"))
	t.set_font_size("normal_font_size", "RichTextLabel", token("size_body"))
	t.set_font_size("bold_font_size", "RichTextLabel", token("size_body"))
	t.set_color("default_color", "RichTextLabel", scene_text)
	t.set_constant("line_separation", "RichTextLabel", 6)
	_theme = t
	return t


## 物品格、技能格：凹进去的方格。有贴图边框时用 slot 贴图；选中（按下）时提亮，焦点框照常。
static func _slot_type(t: Theme) -> void:
	t.set_type_variation("SlotButton", "Button")
	var r := float(token("radius")) * 0.6
	var well := UiBox.new()
	well.face_top = token("groove")
	well.face_bottom = token("groove")
	well.side_color = token("groove_shadow")
	well.outline_color = token("surface_outline")
	well.outline_width = token("outline_width")
	well.depth = 3.0
	well.inset = true
	well.radius = r
	var normal := _part("slot", well, 4, 4)
	t.set_stylebox("normal", "SlotButton", normal)
	var hover: StyleBox = normal.duplicate()
	var pressed: StyleBox = normal.duplicate()
	if normal is UiFrame:
		hover.modulate = Color(1.15, 1.15, 1.15)
		pressed.modulate = Color(1.3, 1.25, 1.1)
	else:
		hover.face_top = hover.face_top.lightened(0.12)
		hover.face_bottom = hover.face_bottom.lightened(0.12)
		pressed.outline_color = token("active_outline")
		pressed.outline_width = maxf(pressed.outline_width, 2.0)
	t.set_stylebox("hover", "SlotButton", hover)
	t.set_stylebox("pressed", "SlotButton", pressed)
	t.set_stylebox("hover_pressed", "SlotButton", pressed)
	t.set_stylebox("disabled", "SlotButton", normal)
	t.set_stylebox("focus", "SlotButton", focus_ring(r))
	t.set_constant("icon_max_width", "SlotButton", 0)  # 图标铺满格子的内边距以内，不按按钮图标的上限


## 页签：选中的页签用按钮外观，没选中的压暗；页签下的内容区不画底，由外面的面板负责。
## 页签条没有最小高度可设，高度来自字高加上下内边距，所以内边距按 touch_min 算：手机上和按钮一样好点。
static func _tab_type(t: Theme) -> void:
	var r := float(token("button_radius"))
	var text_height := font("bold").get_height(token("size_body"))
	var v := maxf(6.0, ceilf((float(token("touch_min")) - text_height) / 2.0))
	var selected := _part("tab", surface("surface", minf(r, 14.0), 0.0, "button"), 18, v)
	var unselected: StyleBox = selected.duplicate()
	if unselected is UiFrame:
		unselected.modulate = Color(0.6, 0.6, 0.6, 0.9)
	else:
		unselected.face_top = Color(unselected.face_top.darkened(0.25), unselected.face_top.a * 0.7)
		unselected.face_bottom = Color(unselected.face_bottom.darkened(0.25), unselected.face_bottom.a * 0.7)
		unselected.highlight_color = Color(0, 0, 0, 0)
		unselected.shadow_color = Color(0, 0, 0, 0)
	var hovered: StyleBox = unselected.duplicate()
	if hovered is UiFrame:
		hovered.modulate = Color(0.8, 0.8, 0.8)
	for type in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", type, selected)
		t.set_stylebox("tab_unselected", type, unselected)
		t.set_stylebox("tab_hovered", type, hovered)
		t.set_stylebox("tab_disabled", type, unselected)
		t.set_stylebox("tab_focus", type, focus_ring(minf(r, 14.0)))
		t.set_font("font", type, font("bold"))
		t.set_font_size("font_size", type, token("size_body"))
		var tab_text: Color = ink("tab", token("text")) if selected is UiFrame else token("text")
		t.set_color("font_selected_color", type, tab_text)
		t.set_color("font_unselected_color", type, Color(tab_text, 0.55) if selected is UiFrame else token("text_muted"))
		t.set_color("font_hovered_color", type, tab_text)
		t.set_constant("h_separation", type, 6)
	t.set_stylebox("panel", "TabContainer", StyleBoxEmpty.new())
	t.set_stylebox("tabbar_background", "TabContainer", StyleBoxEmpty.new())


## 滚动条：凹槽 + 主色胶囊滑块，和进度条一套。
static func _scroll_type(t: Theme) -> void:
	for type in ["VScrollBar", "HScrollBar"]:
		var track := groove()
		track.depth = 2.0
		track.set_content_margin_all(3)
		var grab := surface("primary", PILL, 0.0)
		grab.outline_color = Color(0, 0, 0, 0)
		grab.shadow_color = Color(0, 0, 0, 0)
		grab.set_content_margin_all(5)
		var grab_hot: UiBox = grab.duplicate()
		grab_hot.face_top = grab_hot.face_top.lightened(0.15)
		grab_hot.face_bottom = grab_hot.face_bottom.lightened(0.15)
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("grabber", type, grab)
		t.set_stylebox("grabber_highlight", type, grab_hot)
		t.set_stylebox("grabber_pressed", type, grab_hot)


## 面板内部的文字颜色。只覆盖文字色，其余项 Godot 会继续往上在根主题里找。
## 每个 Label 变体都要在这里写明：Godot 在同一个主题里会把「变体、基础类型 Label」一起查，
## 这里只写 Label 的话，Accent、Display、TagLabel、Count 都会被面板正文色截走，根主题里的颜色轮不到。
static func surface_theme() -> Theme:
	if _surface_theme:
		return _surface_theme
	var t := Theme.new()
	var text: Color = token("text")
	var colors := {
		"Label": text, "Hero": text, "Title": text, "Number": text, "TooltipLabel": text,
		"Caption": token("text_muted"), "Display": token("accent"), "Accent": token("accent"),
		"TagLabel": token("text_on_accent"), "Count": Color.WHITE,
		"PlateLabel": ink("plate", Style.TOKENS.get("text_on_plate", text)) if frame("plate") else Style.TOKENS.get("text_on_plate", token("text_on_accent")),
	}
	# 风格文件可以按变体改面板里的字色，例如 "panel_colors": {"Display": Color("#6c4732")}。
	colors.merge(Style.TOKENS.get("panel_colors", {}), true)
	for type in colors:
		t.set_color("font_color", type, colors[type])
	for type in ["Label", "Hero", "Display", "Title", "Number", "Caption", "Accent", "TagLabel", "Count"]:
		t.set_color("font_shadow_color", type, token("text_shadow"))
	t.set_color("default_color", "RichTextLabel", text)
	_surface_theme = t
	return t


# ---------- 布局 ----------

## 建铺满屏幕、已套主题的根节点。owner 本身是 CanvasLayer 时直接挂在它下面，否则新建一层，
## 新建的这层跟着 owner 显隐（见 _follow_owner_visibility）。
## 根节点不拦截点击。手机上按系统安全区收边（刘海、手势条）；其他平台铺满窗口。
## 根节点下第一个子节点是 world(hud) 层：跟着 3D 物体走的名牌、血条、气泡放这里，永远画在面板和菜单下面。
static func hud(owner: Node, layer := 1) -> Control:
	var canvas: Node = owner
	if not owner is CanvasLayer:
		canvas = CanvasLayer.new()
		canvas.layer = layer
		owner.add_child(canvas)
		_follow_owner_visibility(canvas, owner)
	var root := Control.new()
	root.name = "Hud"
	root.theme = theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# HUD 上的按钮不接键盘焦点：游戏中的空格、回车留给玩法。menu()/modal() 里重新打开。
	root.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)
	root.tree_exited.connect(release)
	var world_layer := Control.new()
	world_layer.name = "World"
	world_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(world_layer)
	_ensure_gamepad_actions()
	if OS.has_feature("mobile"):
		var apply := func() -> void:
			var safe := DisplayServer.get_display_safe_area()
			var window := Vector2(DisplayServer.window_get_size())
			if window.x <= 0 or window.y <= 0:
				return
			var k := root.get_viewport_rect().size / window
			root.offset_left = safe.position.x * k.x
			root.offset_top = safe.position.y * k.y
			root.offset_right = -(window.x - safe.end.x) * k.x
			root.offset_bottom = -(window.y - safe.end.y) * k.y
		root.get_viewport().size_changed.connect(apply)
		apply.call()
	return root


## CanvasLayer 不继承父节点的可见性：owner 是 Node3D 或 Control 时，owner.visible = false
## 只藏住 3D 世界或 owner 自己，新建的这层 HUD 照样画在最上面（真实例子：多人游戏在平台
## 大厅阶段隐藏了玩法节点，局内 HUD 却叠在大厅上）。这里让这层跟着 owner 显隐，
## 隐藏期间也停掉每帧处理，免得拿默认值继续刷新。owner 是普通 Node 时没有可见性，不处理。
static func _follow_owner_visibility(canvas: CanvasLayer, owner: Node) -> void:
	if not (owner is Node3D or owner is CanvasItem):
		return
	# 只捕获 id：HUD 层先于 owner 释放时，捕获对象本身会让引擎报 "Lambda capture ... was freed"。
	var canvas_id := canvas.get_instance_id()
	var sync := func() -> void:
		var layer_node := instance_from_id(canvas_id) as CanvasLayer
		if layer_node == null:
			return
		var shown: bool = owner.is_visible_in_tree() if owner.is_inside_tree() else owner.visible
		layer_node.visible = shown
		layer_node.process_mode = Node.PROCESS_MODE_INHERIT if shown else Node.PROCESS_MODE_DISABLED
	owner.visibility_changed.connect(sync)
	owner.tree_entered.connect(sync)
	sync.call()


## 引擎默认只给方向键配了手柄十字键，确认和取消只认键盘。这里补上手柄 A（确认）和 B（取消），
## 以及页签切换的 ui_tab_prev（Q、PageUp）和 ui_tab_next（E、PageDown）。项目已经定义了这两个动作就不动。
static func _ensure_gamepad_actions() -> void:
	ensure_confirm_buttons()
	for pair in [["ui_tab_prev", [KEY_Q, KEY_PAGEUP]], ["ui_tab_next", [KEY_E, KEY_PAGEDOWN]]]:
		if InputMap.has_action(pair[0]):
			continue
		InputMap.add_action(pair[0])
		for code in pair[1]:
			var key := InputEventKey.new()
			key.physical_keycode = code
			InputMap.action_add_event(pair[0], key)


## Custom menu roots do not use hud(). Share its controller confirmation
## bindings without creating a second canvas or changing keyboard choices.
static func ensure_confirm_buttons() -> void:
	for pair in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var bound := false
		for event in InputMap.action_get_events(pair[0]):
			if event is InputEventJoypadButton and event.button_index == pair[1]:
				bound = true
		if not bound:
			var joy := InputEventJoypadButton.new()
			joy.button_index = pair[1]
			InputMap.action_add_event(pair[0], joy)


## hud() 里的最底层：WorldAnchor 加在这里，后加的面板和菜单都会盖在它上面。
static func world(hud_root: Control) -> Control:
	return hud_root.get_node("World")


## 把控件钉到父节点的边角、边中点或正中，离边留 TOKENS.margin，offset 再平移。
## 控件是锚点上的零尺寸矩形，大小始终等于内容的最小尺寸，按生长方向往里长；
## 内容变多变少（按钮显隐、文字变长）都不会把它挤离钉住的边。
## 需要固定宽度时设 custom_minimum_size，不要直接改 size。
## 要横向铺满（底部通栏的蓄力条这类）用 pin_wide()。
static func pin(control: Control, preset: Control.LayoutPreset, offset := Vector2.ZERO) -> Control:
	var margin: float = token("margin")
	control.set_anchors_preset(preset)
	var fx := control.anchor_left
	var fy := control.anchor_top
	var dx := margin if fx == 0.0 else (-margin if fx == 1.0 else 0.0)
	var dy := margin if fy == 0.0 else (-margin if fy == 1.0 else 0.0)
	control.offset_left = dx + offset.x
	control.offset_right = dx + offset.x
	control.offset_top = dy + offset.y
	control.offset_bottom = dy + offset.y
	control.grow_horizontal = Control.GROW_DIRECTION_END if fx == 0.0 else (Control.GROW_DIRECTION_BEGIN if fx == 1.0 else Control.GROW_DIRECTION_BOTH)
	control.grow_vertical = Control.GROW_DIRECTION_END if fy == 0.0 else (Control.GROW_DIRECTION_BEGIN if fy == 1.0 else Control.GROW_DIRECTION_BOTH)
	return control


## 横向铺满父节点，贴顶（top=true）或贴底，左右和上下都留 TOKENS.margin；高度跟内容走。
## max_width > 0 时在宽屏上限制宽度并居中，避免横屏时拉成一条长带。
static func pin_wide(control: Control, top: bool, max_width := 0.0) -> Control:
	var margin: float = token("margin")
	control.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
	control.offset_left = margin
	control.offset_right = -margin
	control.offset_top = margin if top else -margin
	control.offset_bottom = margin if top else -margin
	control.grow_vertical = Control.GROW_DIRECTION_END if top else Control.GROW_DIRECTION_BEGIN
	if max_width > 0.0:
		var parent := control.get_parent_control()
		var clamp := func() -> void:
			var width := parent.size.x if parent else control.get_viewport_rect().size.x
			var extra := maxf((width - 2.0 * margin - max_width) * 0.5, 0.0)
			control.offset_left = margin + extra
			control.offset_right = -margin - extra
		if parent:
			parent.resized.connect(clamp)
		else:
			control.get_viewport().size_changed.connect(clamp)
		clamp.call_deferred()
	return control


# ---------- 部件 ----------

static func label(parent: Node, text: String, variation := "", align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var node := Label.new()
	node.text = text
	node.theme_type_variation = variation
	node.horizontal_alignment = align
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node


static func button(parent: Node, text: String, variation: String, callback: Callable, min_size := Vector2.ZERO) -> Button:
	var node := Button.new()
	node.text = text
	node.theme_type_variation = variation
	# 能不能拿到键盘焦点由所在的根节点决定：HUD 下不能，menu()/modal() 下能。
	node.focus_mode = Control.FOCUS_ALL
	var touch: float = token("touch_min")
	node.custom_minimum_size = Vector2(maxf(min_size.x, touch), maxf(min_size.y, touch))
	node.pressed.connect(callback)
	parent.add_child(node)
	return node


## 方形图标按钮。换图标：node.icon = UiKit.icon("speaker_off")。
static func icon_button(parent: Node, icon_name: String, callback: Callable) -> Button:
	var node := button(parent, "", "IconButton", callback)
	node.icon = icon(icon_name)
	node.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.expand_icon = true
	return node


## 面板。里面的文字自动用面板字色（text / text_muted）。
static func panel(parent: Node, variation := "") -> PanelContainer:
	var node := PanelContainer.new()
	node.theme_type_variation = variation
	node.theme = surface_theme()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node


## D43-UI HUD 分区底板：半透明深色玻璃 + 1 像素分区色边。用 Panel 而不是 PanelContainer，
## 因为它只负责画面底色，尺寸由调用方按 HUD 锚点给（分区内容仍是原有的 VBox/HBox，
## 不会因为多包一层容器而改变 region_rect）。放在同类内容的后面添加即可压在其下。
static func hud_zone(parent: Node, radius := 3.0) -> Panel:
	var node := Panel.new()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := surface("surface", radius, 0.0, "panel")
	style.face_top = token("hud_zone_face_top")
	style.face_bottom = token("hud_zone_face_bottom")
	style.side_color = Color(0, 0, 0, 0)
	style.outline_color = token("hud_zone_outline")
	style.outline_width = 1.0
	style.highlight_color = Color(0, 0, 0, 0)
	style.shadow_color = Color(0, 0, 0, 0)
	style.shadow_size = 0.0
	node.add_theme_stylebox_override("panel", style)
	parent.add_child(node)
	return node


static func vbox(parent: Node, separation := 4) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", separation)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node


static func hbox(parent: Node, separation := 8) -> HBoxContainer:
	var node := HBoxContainer.new()
	node.add_theme_constant_override("separation", separation)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node


## 叠放容器：子节点铺在同一块区域上，后加的画在上面。徽章压在条上、角标压在卡片上都用它；
## 各子节点用 size_flags 和各自的 MarginContainer 调位置。
static func stack(parent: Node) -> MarginContainer:
	var node := MarginContainer.new()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		node.add_theme_constant_override("margin_" + side, 0)
	parent.add_child(node)
	return node


## 小标签（角色、状态、加成）。文字节点是返回值的第一个子节点。
static func tag(parent: Node, text: String) -> PanelContainer:
	var node := panel(parent, "Tag")
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label(node, text, "TagLabel", HORIZONTAL_ALIGNMENT_CENTER)
	return node


## 圆形徽章：强调色圆底 + 外圈，中间放图标（icon_name）或一两个字（text）。
## 用于能量条左端的闪电、头像字、金币数前的图标这类「标志物」。
static func badge(parent: Node, diameter: float, icon_name := "", text := "") -> PanelContainer:
	var node := panel(parent, "Badge")
	node.custom_minimum_size = Vector2(diameter, diameter)
	node.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not icon_name.is_empty():
		icon_rect(node, icon_name, int(diameter * 0.5), token("text_on_accent"))
	else:
		var mark := label(node, text, "Title", HORIZONTAL_ALIGNMENT_CENTER)
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mark.add_theme_color_override("font_color", token("text_on_accent"))
		mark.add_theme_font_size_override("font_size", int(diameter * 0.46))
	return node


## 进度条（能量、血量、蓄力）。默认不显示百分比文字。color_key 给语义色（hp、mp、xp…），不给用主色。
static func progress(parent: Node, height := 22.0, color_key := "") -> ProgressBar:
	var node := ProgressBar.new()
	node.show_percentage = false
	node.custom_minimum_size.y = height
	node.max_value = 1.0
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if color_key != "":
		node.add_theme_stylebox_override("fill", _fill(color(color_key)))
	parent.add_child(node)
	return node


static func _fill(c: Color) -> UiBox:
	var fill := surface("primary", PILL, 0.0)
	fill.face_top = c.lightened(0.18)
	fill.face_bottom = c.darkened(0.12)
	fill.outline_color = Color(0, 0, 0, 0)
	fill.shadow_color = Color(0, 0, 0, 0)
	fill.highlight_color = Color(1, 1, 1, 0.35)
	return fill


## 带外框的条（血条、蓝条、经验条）：外框是 BarFrame（有 bar 贴图就是贴图），填充缩在外框的内边距里。
## height 是填充的高度，外框按自己的厚度往外长：换风格时条里能放字的区域不变。
## 返回里面的 ProgressBar，改 value 就行；外框是它的父节点。
static func bar(parent: Node, color_key: String, height := 16.0) -> ProgressBar:
	var box := PanelContainer.new()
	box.theme_type_variation = "BarFrame"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)
	var node := progress(box, height, color_key)
	node.add_theme_stylebox_override("background", StyleBoxEmpty.new())
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return node


## 带标题牌的面板：标题牌骑在面板上沿（居中，或 align 为 LEFT 时靠左），下半截压进面板里。
## 窗口标题、对话框里的说话人名牌都用它。返回 {"root", "panel", "title", "body"}：
## 摆放（pin、pin_wide）用 root，内容加进 body（已经让出了标题牌压进来的那一截）。
## parent 要已经在场景树里（量标题牌高度要用到主题）。
static func titled(parent: Node, title: String, variation := "", align := HORIZONTAL_ALIGNMENT_CENTER) -> Dictionary:
	var root := stack(parent)
	var below := MarginContainer.new()
	below.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(below)
	var box := panel(below, variation)
	var lane := MarginContainer.new()
	lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lane.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	root.add_child(lane)
	var plate := panel(lane, "TitlePlate")
	var plate_style: StyleBox = plate.get_theme_stylebox("panel")
	# 横向不能拉伸的贴图（边中间有装饰）按原宽画，否则至少 150。
	plate.custom_minimum_size.x = plate_style.natural_width() if plate_style is UiFrame and plate_style.fixed else 150.0
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if align == HORIZONTAL_ALIGNMENT_LEFT else Control.SIZE_SHRINK_CENTER
	var text := label(plate, title, "PlateLabel", HORIZONTAL_ALIGNMENT_CENTER)
	var half := ceilf(plate.get_combined_minimum_size().y * 0.5)
	below.add_theme_constant_override("margin_top", int(half))
	if align == HORIZONTAL_ALIGNMENT_LEFT:
		lane.add_theme_constant_override("margin_left", int(float(token("radius")) + 28.0))
	var body := vbox(box, 10)
	var room := Control.new()
	room.custom_minimum_size.y = maxf(half - box.get_theme_stylebox("panel").content_margin_top * 0.5, 0.0)
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(room)
	return {"root": root, "panel": box, "title": text, "body": body}


## 头像框：圆形或方形的框里放一张头像（texture），没有头像时放一两个字（text）。
static func portrait(parent: Node, diameter: float, texture: Texture2D = null, text := "") -> PanelContainer:
	var node := panel(parent, "PortraitFrame")
	node.custom_minimum_size = Vector2(diameter, diameter)
	node.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if texture:
		var image := TextureRect.new()
		image.texture = texture
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.add_child(image)
	else:
		var mark := label(node, text, "Title", HORIZONTAL_ALIGNMENT_CENTER)
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mark.add_theme_font_size_override("font_size", int(diameter * 0.4))
		if frame("portrait"):
			mark.add_theme_color_override("font_color", ink("portrait", token("text")))
	return node


## 物品格、技能格：方形按钮，中间放图标，角上放数量（count），accent 给一圈稀有度之类的颜色。
## 放进 menu() 里时能用方向键在格子间移动；选中态用 toggle（button_pressed）。
static func slot(parent: Node, size: float, texture: Texture2D = null, count := "", accent: Variant = null) -> Button:
	var node := Button.new()
	node.theme_type_variation = "SlotButton"
	node.focus_mode = Control.FOCUS_ALL
	node.custom_minimum_size = Vector2(size, size)
	node.icon = texture
	node.expand_icon = true
	node.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(node)
	if accent is Color:
		var ring := Panel.new()
		var style := StyleBoxFlat.new()
		style.draw_center = false
		style.border_color = accent
		style.set_border_width_all(2)
		style.set_corner_radius_all(int(float(token("radius")) * 0.5))
		style.anti_aliasing = true
		ring.add_theme_stylebox_override("panel", style)
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var inset := node.get_theme_stylebox("normal", "SlotButton").content_margin_left * 0.6
		ring.offset_left = inset
		ring.offset_top = inset
		ring.offset_right = -inset
		ring.offset_bottom = -inset
		node.add_child(ring)
	if count != "":
		var mark := label(node, count, "Count", HORIZONTAL_ALIGNMENT_RIGHT)
		mark.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		mark.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		mark.grow_vertical = Control.GROW_DIRECTION_BEGIN
		mark.offset_right = -6
		mark.offset_bottom = -2
	return node


## 页签容器：子节点的 name 就是页签文字。内容区不画底，放在 panel() 或 modal 里用。
## 键盘用 Q / E（或 PageUp / PageDown）切页，切完焦点给新页的第一个控件。容器和页签条都不进方向键的
## 焦点路线：页签条紧贴在内容上方，进了路线的话，在第一行按左右键会跳到页签条上；容器本身接了焦点
## 也不认方向键，焦点会卡住。鼠标照常点页签。
static func tabs(parent: Node) -> TabContainer:
	var node := TabContainer.new()
	node.focus_mode = Control.FOCUS_NONE
	node.tab_focus_mode = Control.FOCUS_CLICK
	node.add_child(_TabKeys.new(), false, Node.INTERNAL_MODE_FRONT)
	parent.add_child(node)
	return node


## 页签的键盘切换。只在页签放在 menu()/modal() 里、且那一层是最上层时响应：放在 HUD 里的页签
## 不接 Q / E，免得吃掉玩法的按键（技能键常常就是 Q / E）。
class _TabKeys extends Node:
	const Menu = preload("res://ui/ui_menu.gd")

	func _unhandled_input(event: InputEvent) -> void:
		var tabs := get_parent() as TabContainer
		if not tabs.is_visible_in_tree() or not InputMap.has_action("ui_tab_prev") or not InputMap.has_action("ui_tab_next"):
			return
		var step := 0
		if event.is_action_pressed("ui_tab_prev"):
			step = -1
		elif event.is_action_pressed("ui_tab_next"):
			step = 1
		if step == 0:
			return
		var menu := tabs.get_parent()
		while menu and not menu.has_method("is_top"):
			menu = menu.get_parent()
		if menu == null or not menu.call("is_top"):
			return
		get_viewport().set_input_as_handled()
		if step < 0:
			tabs.select_previous_available()
		else:
			tabs.select_next_available()
		var page := tabs.get_current_tab_control()
		var target: Control = Menu.first_focusable(page) if page else null
		if target:
			target.grab_focus()


## 竖向滚动区：内容多于可见区域时出现滚动条；键盘移动焦点时自动滚到焦点所在的控件。
static func scroll(parent: Node, height: float) -> ScrollContainer:
	var node := ScrollContainer.new()
	node.custom_minimum_size.y = height
	node.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	node.follow_focus = true
	parent.add_child(node)
	return node


## 菜单根节点（背包、商店、设置、对话选项）：铺满父节点、不拦点击，里面的按钮能接键盘和手柄焦点。
## 显示时焦点给 default_focus（没设就是第一个可用的按钮或格子，跳过页签），隐藏时还回去；
## Esc / 手柄 B 关闭（close_on_cancel）。叠在别的菜单上时只有最上面的一层接焦点和 Esc。
static func menu(parent: Node) -> UiMenu:
	var node := UiMenu.new()
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(node)
	return node


## 弹窗：全屏遮罩 + 居中的 ModalPanel。遮罩拦截点击，弹窗打开时底下的按钮点不到。
## 返回 {"root": 遮罩与弹窗的容器（UiMenu）, "panel": 弹窗, "body": 放内容的 VBox}，显隐用 root。
## 弹窗关掉往往有游戏后果（继续、重开），所以 Esc 默认不自动关：接 root.cancelled 写自己的逻辑。
## 没人接时：弹窗是唯一打开的菜单就把 Esc 原样交给游戏（比如游戏自己的 Esc 暂停/继续）；
## 叠在背包这类菜单上时吞掉，不会关掉底下那层。
## width 是弹窗的最小宽度（界面单位），0 表示按内容。改宽度用这个参数，不要设 panel 的 size 或 position：
## 弹窗靠 pin 居中，直接设 size 会偏出屏幕，内容变少时也不缩回。
static func modal(parent: Control, dim := Color(0, 0, 0, 0.55), width := 0.0) -> Dictionary:
	var root := UiMenu.new()
	root.close_on_cancel = false
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(root)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var scrim := ColorRect.new()
	scrim.color = dim
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(scrim)
	var box := panel(root, "ModalPanel")
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.custom_minimum_size.x = width
	pin(box, Control.PRESET_CENTER)
	var body := vbox(box, 14)
	root.hide()
	return {"root": root, "panel": box, "body": body}
