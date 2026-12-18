class_name GlitchGlyphs
extends RefCounted
## Glyph table of the baked mojibake atlas (textures/glyph_atlas.png). Atlas cell i + 1 holds
## GLYPHS[i]; cell 0 is blank. The bake tool (tools/bake_glyph_atlas.gd) reads the same table,
## so edit it here and rebake. Cells run left to right, top to bottom, ATLAS_COLS per row.

const ATLAS_COLS := 16
const ATLAS_ROWS := 10
const CELL_PX := 48

## Classic GBK/UTF-8 mojibake: drawn with ZCOOL QingKe HuangYou where it has the glyph,
## otherwise Noto Sans SC (bold variation).
const CJK := "锟斤拷烫屯葺锘鏂欢涓浣犲銆锛鈥閿绋嬪鐨鏄浜鏈杩瑕鍒缁鎵灏浠鏃锝鈹鈽瀛鍥鍔閫鎬璁绗缃瑙鑷鍛哄屾湪绾跨鎰跺鎴戠殑囦枃ソ熸枻鎷簭鍙戦"
const SYMBOLS := "□■▓▒░█◆◇※◎●○△▲▼▽☆★?¿#%&@$!<>/\\|=+*^~"
const LATIN := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const GLYPHS := CJK + SYMBOLS + LATIN

## Phrases the scroller head favours (the target art shows 锟斤拷 / 烫烫烫 / □□□ / ?????).
const PHRASES: Array[String] = [
	"锟斤拷", "烫烫烫", "屯屯屯", "□□□", "???", "▓▒░", "葺葺葺", "锘鏂欢",
	"浣犲ソ", "鎴戠殑", "0xF", "???", "※※※", "ERR", "404",
]


## Atlas index (1-based) of a character, or 0 (blank) when it is not in the table.
static func index_of(c: String) -> int:
	var i: int = GLYPHS.find(c)
	return i + 1 if i >= 0 else 0


static func cjk_index(rng: RandomNumberGenerator) -> int:
	return 1 + rng.randi_range(0, CJK.length() - 1)


static func symbol_index(rng: RandomNumberGenerator) -> int:
	return 1 + CJK.length() + rng.randi_range(0, SYMBOLS.length() - 1)


static func latin_index(rng: RandomNumberGenerator) -> int:
	return 1 + CJK.length() + SYMBOLS.length() + rng.randi_range(0, LATIN.length() - 1)


## Any non-blank glyph, weighted towards CJK mojibake.
static func random_index(rng: RandomNumberGenerator) -> int:
	var r: float = rng.randf()
	if r < 0.62:
		return cjk_index(rng)
	if r < 0.9:
		return symbol_index(rng)
	return latin_index(rng)


## Atlas indices of a string, padded with blanks or cut to `width`.
static func encode(text: String, width: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(width)
	for i: int in mini(width, text.length()):
		out[i] = index_of(text.substr(i, 1))
	return out
