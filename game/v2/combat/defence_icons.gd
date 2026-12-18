extends RefCounted
## SVG icons for the V2 defence controls (shield = block/parry, arrow = dodge), shared by the
## touch buttons and the DefenceIndicator. Same 24x24 line style as ui/ui_kit.gd ICONS.

const SHIELD := (
		'<path d="M12 2.8 4.6 5.6v5.6c0 4.6 3.1 8.4 7.4 10 4.3-1.6 7.4-5.4 7.4-10V5.6z" fill="C" fill-opacity="0.35" stroke="C" stroke-width="1.9" stroke-linejoin="round"/><path d="M12 6.4v11.6" stroke="C" stroke-width="1.6" stroke-linecap="round"/>'
)
const DODGE := (
		'<path d="M4 15.5h9.5" stroke="C" stroke-width="2" stroke-linecap="round" stroke-dasharray="1.6 2.6"/><path d="M12.5 8.5 19 15.5l-6.5 0" stroke="C" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/><circle cx="8.5" cy="7.5" r="2.4" fill="C"/>'
)

static var _cache: Dictionary = {}


static func texture(icon_name: String, px: int, color: Color = Color.WHITE) -> Texture2D:
	var key := "%s:%d:%s" % [icon_name, px, color.to_html()]
	if _cache.has(key):
		return _cache[key]
	var body: String = SHIELD if icon_name == "shield" else DODGE
	var svg := (
			'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">%s</svg>'
			% body.replace('"C"', '"#%s"' % color.to_html(false))
	)
	var image := Image.new()
	image.load_svg_from_string(svg, maxf(px, 8) * 2.0 / 24.0)
	image.generate_mipmaps()
	var tex := ImageTexture.create_from_image(image)
	_cache[key] = tex
	return tex
