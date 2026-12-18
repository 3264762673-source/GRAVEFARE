@tool
extends Control
## Layered metal ring frame for round HUD elements (SQ-HUD2): soft drop shadow, a bright outer
## gold band lit from the top, a dark inner groove and a thin inner highlight. Used on the mobile
## action buttons, the PC skill discs and the party portraits. Draws only the ring; the centre stays
## clear so the button / disc / portrait underneath shows through. Presentation only.

@export var outer_light: Color = Color("#fff0a8")
@export var outer_dark: Color = Color("#9a6a12")
@export var groove: Color = Color(0.03, 0.03, 0.05, 0.92)
@export var inner_highlight: Color = Color(1, 1, 1, 0.28)
@export var shadow: Color = Color(0, 0, 0, 0.42)
@export var shadow_offset: Vector2 = Vector2(0, 3)
@export var band_width: float = 4.0
@export var groove_width: float = 2.5
## Extra ring drawn outside the rect edge (pixels); 0 keeps the ring inside the control.
@export var bleed: float = 0.0
## Draw the inner highlight as a full circle (thin dark ring + light inner rim look) instead of a top arc.
@export var inner_full: bool = false
## Fill the disc inside the ring with a radial gradient (centre -> edge); off by default so the
## parent's own background shows through.
@export var fill_inner: bool = false
@export var inner_center: Color = Color("#3a2a1c")
@export var inner_edge: Color = Color("#0e0906")
## Soft coloured glow just outside the band (alpha 0 = off), e.g. cyan on the small skill keys.
@export var glow: Color = Color(0, 0, 0, 0)
## Bright specular arc on the upper-left of the band (alpha 0 = off).
@export var specular: Color = Color(1, 1, 1, 0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Radius of the outer edge of the gold band.
func outer_radius() -> float:
	return minf(size.x, size.y) * 0.5 + bleed


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r_out: float = outer_radius()
	if r_out <= band_width + groove_width + 1.0:
		return
	var r_band: float = r_out - band_width * 0.5
	if fill_inner:
		var r_fill: float = r_out - band_width
		var rings: int = 14
		for k in rings:
			var t: float = float(k) / float(rings - 1)
			draw_circle(c, r_fill * (1.0 - t * 0.92), inner_edge.lerp(inner_center, t))
	if glow.a > 0.0:
		for k in 3:
			draw_arc(c, r_out + 1.0 + k * 1.5, 0.0, TAU, 64, Color(glow, glow.a * (1.0 - k * 0.3)), 2.0, true)
	# Drop shadow: a dark ring under the band, offset downward.
	draw_arc(c + shadow_offset, r_band, 0.0, TAU, 64, shadow, band_width + 2.0, true)
	# Outer band: colour follows the angle, bright at 12 o'clock, dark at 6 o'clock.
	var steps: int = 48
	for i in steps:
		var a0: float = TAU * float(i) / float(steps)
		var a1: float = TAU * float(i + 1) / float(steps) + 0.01
		var mid: float = (a0 + a1) * 0.5
		var lit: float = (1.0 - sin(mid)) * 0.5  # 1 at the top (angle -PI/2), 0 at the bottom.
		draw_arc(c, r_band, a0, a1, 3, outer_dark.lerp(outer_light, lit), band_width, true)
	if specular.a > 0.0:
		draw_arc(c, r_band, PI * 1.08, PI * 1.42, 16, specular, maxf(band_width * 0.45, 1.0), true)
	# Dark groove inside the band, then a thin highlight on its inner edge.
	var r_groove: float = r_out - band_width - groove_width * 0.5
	if groove_width > 0.0:
		draw_arc(c, r_groove, 0.0, TAU, 64, groove, groove_width, true)
	var r_in: float = r_groove - maxf(groove_width, 0.0) * 0.5 - 0.5
	if inner_full:
		draw_arc(c, r_in, 0.0, TAU, 64, inner_highlight, 1.5, true)
	else:
		draw_arc(c, r_in, PI * 1.1, PI * 1.9, 24, inner_highlight, 1.0, true)
