extends RefCounted
## Style tokens for the PC hero-squad HUD (SQ-HUD), fed to `ui/squad_style.gd:build()`.
##
## Source: design.md §9 「电脑版 HUD（学《明日方舟：终末地》）」 — neutral grey terminal, near-black
## #141414 at ~70% opacity, mid-grey #8A8A8A labels, bright #F2F2F2 text, the only signal yellow
## #FCEA00 (interactive/selected/progress), countdown orange #FC6C00, buff green #BCE41D, cyan HP.
## SQ-VIS measured on `docs/art/d34_target_pc_01.png`: skill disc #0B1113, charge ring #FCBF06,
## shield bar #1166B4, HP bar #59E6F1, key badge white #E8E8E8. Cut corners, bracket corners and the
## left colour bar are shapes the block authoring adds; Sizes are the SQ-VIS PC slot table in
## 1280x720 interface units.

const SquadStyle = preload("res://ui/squad_style.gd")

const TOKENS := {
	"font_body": "res://assets/fonts/noto-sans-sc/font.ttf",
	"font_bold": "res://assets/fonts/noto-sans-sc/font.ttf",
	"font_display": "res://assets/fonts/noto-sans-sc/font.ttf",

	"text": Color("#f2f2f2"),
	"text_muted": Color("#8a8a8a"),
	"signal": Color("#fcea00"),
	"gold": Color("#fcbf06"),
	"danger": Color("#e2442f"),
	"countdown": Color("#fc6c00"),
	"buff": Color("#bce41d"),
	"hp": Color("#59e6f1"),
	"shield": Color("#1166b4"),
	"skill": Color("#f2f2f2"),
	"gradient_green": Color("#57ba13"),
	"gradient_blue": Color("#2c84eb"),
	"gradient_orange": Color("#fc6c00"),
	"gradient_red": Color("#e2442f"),

	"panel": Color("#141414b8"),
	"panel_edge": Color("#ffffff1a"),
	"panel_radius": 0.0,
	"panel_pad": 10.0,
	"chip": Color("#141414cc"),
	"chip_edge": Color("#ffffff24"),
	"chip_radius": 4.0,
	"capsule": Color("#141414e0"),
	"ghost": Color("#14141499"),
	"groove": Color("#0b1113e6"),
	"groove_edge": Color("#ffffff14"),
	"hairline": 1.0,

	"disc": Color("#0b1113e6"),
	"ring": Color("#f2f2f2"),
	"ring_width": 1.0,
	"key_block": Color("#e8e8e8"),
	"key_ink": Color("#141414"),

	"bar_height": 18.0,
	"skill_size": 52.0,
	"attack_size": 76.0,
	"badge_size": 22.0,

	"size_title": 26,
	"size_number": 28,
	"size_body": 22,
	"size_caption": 18,
	"size_button": 22,
}


static func theme() -> Theme:
	return SquadStyle.build(TOKENS)
