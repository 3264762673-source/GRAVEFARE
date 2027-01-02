extends RefCounted
## 这局游戏的 UI 外观，ui_kit.gd 按它生成主题。换风格只改这里。
##
## 来源：第一章目标图 A（docs/art/target_01.png）。颜色取自 design.md「画面参数」第一章表（ui_art.gd
## sample 量出：面板 #0A0E18 约 80% 不透明、青色细描边 #49F4FF、生命条 #F8161F、暴走条 #F603F6、数字
## #F0F9FB、强调青 #45E6FA）。特征：悬浮式 HUD，深色半透明平面板 + 1–2 像素青色描边，几乎无厚度和投影，
## 直角偏小圆角。厚度、圆角、字号是按图估的（未逐项 profile），M2 精修时再量。
## 字体：正文 Noto Sans SC（font_cli 安装），标题 ZCOOL QingKe HuangYou，HUD 读数与短文案用
## Cormorant Garamond（拉丁数字，OFL）+ Noto Serif SC（中文，font_cli 安装）。Noto Sans SC 保留给
## 菜单正文和长文本。
## 第二章状态栏取自目标图 B（docs/art/target_02.png，1424×800，ui_art.gd sample/profile 量出）：
## 状态栏从 y≈649 起，高约 19%（基准 720 下 136）；枪铁色斜面外框亮边 #494947～#525351、中段 #313130、
## 内凹缝 #070806；格子内底中位 #1C1C1B；标签浅灰 #D9D8D5；数字琥珀黄 #FBDC57；超频条红 #E56E4F。
## 第二章只给状态栏用，键名以 c2_ 开头，由 game/hud/hud.gd 读取。

const TOKENS := {
	# 字体角色：正文、加粗正文、展示字（标题）、HUD 衬线（拉丁数字 + 中文补字）。路径写项目里的字体文件，
	# 缺字时依次用 fallback。
	# 留空或文件不存在时用引擎默认字体，它没有中文。
	"font_body": "res://assets/fonts/noto-sans-sc/catalog.ttf",
	"font_bold": "res://assets/fonts/noto-sans-sc/catalog.ttf",
	"font_display": "res://assets/fonts/zcool-qingke-huangyou/catalog.ttf",
	"font_serif": "res://assets/fonts/cormorant-garamond/font.ttf",
	"font_fallback": [
		"res://assets/fonts/noto-serif-sc/catalog.ttf",
		"res://assets/fonts/noto-sans-sc/catalog.ttf",
		"res://assets/fonts/notosansthai/font.ttf",
		"res://assets/fonts/notosanskr/catalog.ttf",
	],

	# 文字：text* 用在面板上，scene_* 用在直接浮于 3D 画面上的文字
	"text": Color("#f0f9fb"),
	"text_muted": Color("#9fb4c4"),
	"text_shadow": Color(0, 0, 0, 0.6),
	"scene_text": Color("#f0f9fb"),
	"scene_text_muted": Color("#b9cbd6"),
	"scene_text_shadow": Color(0, 0, 0, 0.85),
	"accent": Color("#45e6fa"),
	"text_on_primary": Color("#04121a"),
	"text_on_accent": Color("#04121a"),
	"focus": Color("#49f4ff"),  # 键盘、手柄焦点框

	# 表面：面板和次按钮，上浅下深
	"surface_top": Color("#0e1422cc"),
	"surface_bottom": Color("#0a0e18cc"),
	"surface_side": Color("#05080e"),
	"surface_outline": Color("#49f4ffb3"),
	"surface_highlight": Color(0.29, 0.96, 1.0, 0.12),
	# 主按钮
	"primary_top": Color("#5cf0ff"),
	"primary_bottom": Color("#2bc4dc"),
	"primary_side": Color("#0f5866"),
	"primary_outline": Color(0, 0, 0, 0),
	"primary_highlight": Color(1, 1, 1, 0.4),
	# 强调小件：徽章、标签
	"accent_top": Color("#f63cf6"),
	"accent_bottom": Color("#c402c4"),
	"accent_side": Color("#5a005a"),
	"accent_outline": Color(0, 0, 0, 0),
	"accent_highlight": Color(1, 1, 1, 0.4),
	"active_outline": Color("#49f4ff"),
	# 凹槽：进度条、滑条、物品格的底
	"groove": Color("#05070cd0"),
	"groove_shadow": Color("#000000c0"),

	# 形状、厚度与投影。厚度按角色分档：主按钮最厚，工具按钮最薄（ui_kit.gd 第 2 条）。
	"radius": 3.0,
	"button_radius": 4.0,
	"icon_radius": 4.0,
	"outline_width": 1.5,
	"panel_depth": 0.0,
	"button_depth": 2.0,
	"primary_depth": 3.0,
	"icon_depth": 1.0,
	"shadow": Color(0, 0, 0, 0.25),
	"shadow_size": 4.0,
	"shadow_offset": Vector2(0, 2),

	# 字号（界面单位）：按手机定，短边 720 的基准画面在手机上 1 单位约 0.54pt，正文 24 约 13pt。
	# 只做桌面的游戏可以整体调小；caption 不要和 body 设成一样大，层级会被压平。
	# D43-UI: caption/button pulled off the body size (20/26 -> 18/24) so labels, body and
	# headings read as three steps instead of two.
	"size_hero": 50,
	"size_display": 38,
	"size_title": 30,
	"size_number": 32,
	"size_body": 24,
	"size_caption": 18,
	"size_button": 24,
	"icon_size": 26,
	# HUD v2：细衬线标签、读数数字、武器列表大数字。基准画面 1280x720，值按参考图换算成界面单位。
	"size_serif_label": 20,
	"size_serif_number": 28,
	"size_serif_hero": 38,
	"size_readout": 34,
	# D43-UI HUD 字号四档：分区小标题 16 / 读数 30 / 主读数 40 / 任务目标 24。
	# 与正文 24 同屏时不再出现「Caption 和 Title 只差 8」的扁平层级。
	"size_hud_caption": 16,
	"size_hud_value": 30,
	"size_hud_hero": 40,
	"size_hud_objective": 24,
	# D43-UI HUD 分区底板：深色玻璃 + 分区色细边，保证爆炸/白闪时读数仍可读。
	"hud_zone_face_top": Color("#0a1018b0"),
	"hud_zone_face_bottom": Color("#05080cc0"),
	"hud_zone_outline": Color("#49f4ff55"),

	# 布局
	"margin": 18,
	"touch_min": 80,  # 按钮下限：手机上约 44pt；只做桌面的游戏可以减到 48

	# 语义色（第一章）
	"hp": Color("#f8161f"),
	"overclock": Color("#f603f6"),
	"positive": Color("#3dff8a"),
	"danger": Color("#ff3344"),

	# 第二章状态栏（目标图 B）
	"c2_bar_height": 136.0,
	"c2_bevel_top": Color("#525351"),
	"c2_bevel_bottom": Color("#313130"),
	"c2_bevel_side": Color("#070806"),
	"c2_cell": Color("#1c1c1b"),
	"c2_cell_outline": Color("#373835"),
	"c2_label": Color("#d9d8d5"),
	"c2_number": Color("#fbdc57"),
	"c2_overclock": Color("#e56e4f"),

	# HUD v2（docs/art/target_01_hud_v2.png / target_02_hud_v2.png，ui_art.gd sample 量出）：
	# 白色工牌 #fbfbfb、第一章色带 #074b64、第二章色带 #885820；卡片和挂绳是实物道具，读数条与
	# 武器列表底为深色半透明；第二章数字琥珀 #ecbd63，分段电池红 #d04b2f 到琥珀 #f3ba3a。
	"hud_card_face": Color("#f8f5f3"),
	"hud_card_edge": Color("#c9c2c4"),
	"hud_card_outline": Color("#fbfbfb"),
	"hud_badge_band_c1": Color("#074b64"),
	"hud_badge_band_c2": Color("#885820"),
	"hud_badge_strap_c1": Color("#2f7fbf"),
	"hud_badge_strap_c2": Color("#a3282f"),
	"hud_clip": Color("#c9cfd6"),
	"hud_readout_face": Color("#050508b3"),
	"hud_readout_line": Color("#f4f2f2"),
	"hud_battery_c1": Color("#f602cf"),
	"hud_battery_c1_bright": Color("#fb04f3"),
	"hud_battery_line": Color("#f5f3f4"),
	"hud_list_bg": Color("#100f13e6"),
	"hud_list_dim": Color(1, 1, 1, 0.45),
	"hud_notice_face": Color("#dad9da"),
	"hud_notice_ink": Color("#141414"),
	"hud_c2_number": Color("#ecbd63"),
	"hud_c2_battery_low": Color("#d04b2f"),
	"hud_c2_battery_high": Color("#f3ba3a"),
	# IMP-09 polish: layered card/readout/battery surfaces and notification type colors.
	"hud_card_top": Color("#fffdfb"),
	"hud_card_bottom": Color("#ebe4df"),
	"hud_card_side": Color("#b8b0ae"),
	"hud_card_ring": Color("#d8d0ca"),
	"hud_readout_top": Color("#0b1118e6"),
	"hud_readout_bottom": Color("#05080ce6"),
	"hud_readout_side": Color("#020305"),
	"hud_readout_outline": Color("#2d3b45"),
	"hud_battery_void": Color("#06090d"),
	"hud_battery_segment_dark": Color("#17141b"),
	"hud_battery_ready": Color("#ffb8f6"),
	"hud_list_plate_top": Color("#171a22e8"),
	"hud_list_plate_bottom": Color("#0a0c11e8"),
	"hud_list_divider": Color(1, 1, 1, 0.08),
	"hud_notice_top": Color("#f7f6f4"),
	"hud_notice_bottom": Color("#dcd9d6"),
	"hud_notice_shadow": Color(0, 0, 0, 0.42),
	"hud_notice_icon_face": Color("#fdfcfb"),
	"hud_notice_secret": Color("#a85cff"),
	"hud_notice_token": Color("#2ec7de"),
	"hud_notice_weapon": Color("#e8a93b"),
	"hud_notice_hint": Color("#4a9bff"),
	"hud_notice_locked": Color("#ff4d5a"),
	"hud_notice_default": Color("#7d8790"),
	"hud_c2_bar_top": Color("#34322d"),
	"hud_c2_bar_bottom": Color("#171614"),
	"hud_c2_bar_side": Color("#090807"),
	"hud_c2_bar_outline": Color("#5d5a53"),
	"hud_c2_cell_top": Color("#2a2823"),
	"hud_c2_cell_bottom": Color("#171612"),
	"hud_c2_cell_side": Color("#0c0b09"),
	"hud_c2_cell_outline2": Color("#403d36"),
	"hud_c2_badge_well": Color("#0b0a08"),
	"hud_c2_badge_well_outline": Color("#6d5a36"),

	# 可选项，用到时再写：
	# "frames": "res://ui/frames/<风格>/frames.json",   贴图边框（切图工具写的），写了的部件换成贴图
	# "frame_overrides": {"panel": {"scale": 0.6}},       按部件改贴图边框的字段
	# "text_on_plate": Color(...),                        标题牌上的字色
	# "panel_colors": {"Display": Color(...)},            面板里某个文字变体的颜色
	# "<role>_shadow": Color(...)                         按角色（panel、button、primary、icon）给投影
	# "font_weight_body" / "font_weight_bold" / ...       可变字体的字重，默认 400 / 700 / 700（display 同 bold）
	# "danger_top" / "danger_bottom" / ...                危险按钮的表面，不写按语义色 danger 配
	# "hp" / "mp" / "xp" / "rarity_rare" / ...            语义色，不写用 ui_kit.gd 的 DEFAULT_COLORS
}
