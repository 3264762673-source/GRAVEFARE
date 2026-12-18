extends RefCounted
## Style tokens for the MOBILE hero-squad HUD (SQ-HUD), fed to `ui/squad_style.gd:build()`.
##
## Source: `docs/art/d34_target_mobile_02.png` (1424x800). Colours measured with `ui_art.gd sample`
## and structure read from `ui_art.gd crops`:
##   - HP green #55C41E (party/status bars, sample median #4faf18..#55c012)
##   - shield blue #2F9AED (status shield bar, sample median #2f9aed)
##   - gold #FCD01B (portrait rings and the main attack key; sample brightest of the top-centre band)
##   - dark disc / chips: translucent near-black over the scene (design §9: 半透明深色圆底、金色描边主键、
##     青色技能图标、绿生命／蓝护盾胶囊条)
##   - skill cyan #46D8FF is design §9's "青色技能图标" (the icon reads cyan-blue in the crop; exact
##     stroke colour is estimated). Sizes are the design §9 slot table in 1280x720 interface units.
## Fonts reuse the project's Noto Sans SC / ZCOOL faces installed for the classic chapters.

const SquadStyle = preload("res://ui/squad_style.gd")

const TOKENS := {
	"font_body": "res://assets/fonts/noto-sans-sc/font.ttf",
	"font_bold": "res://assets/fonts/noto-sans-sc/font.ttf",
	"font_display": "res://assets/fonts/zcool-qingke-huangyou/font.ttf",

	"text": Color("#ffffff"),
	"text_muted": Color("#c3cbd4"),
	"signal": Color("#fcd01b"),
	"gold": Color("#fcd01b"),
	"danger": Color("#e2442f"),
	"hp": Color("#55c41e"),
	"shield": Color("#2f9aed"),
	"skill": Color("#46d8ff"),
	"gradient_green": Color("#57ba13"),
	"gradient_blue": Color("#2c84eb"),
	"gradient_orange": Color("#f5913a"),
	"gradient_red": Color("#e2442f"),

	"panel": Color("#101218d9"),
	"panel_edge": Color("#fcd01b59"),
	"panel_radius": 12.0,
	"panel_pad": 10.0,
	"chip": Color("#0c0e13d9"),
	"chip_edge": Color("#ffffff26"),
	"chip_radius": 10.0,
	"capsule": Color("#0c0e13e6"),
	"ghost": Color("#0c0e1366"),
	"groove": Color("#05070ccc"),
	"groove_edge": Color("#ffffff1f"),
	"hairline": 1.0,

	"disc": Color("#101218e6"),
	"ring": Color("#fcd01b"),
	"ring_width": 2.0,
	"key_block": Color("#f2f2f2"),
	"key_ink": Color("#141414"),

	"bar_height": 22.0,
	"skill_size": 76.0,
	"attack_size": 128.0,
	"badge_size": 30.0,

	"size_title": 28,
	"size_number": 30,
	"size_body": 24,
	"size_caption": 20,
	"size_button": 26,
}


static func theme() -> Theme:
	return SquadStyle.build(TOKENS)
