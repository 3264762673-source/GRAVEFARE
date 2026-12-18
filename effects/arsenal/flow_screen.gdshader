shader_type canvas_item;
// Thin hard-edged frame on the screen border, pixel-stepped so it matches the game's flat look.
uniform vec4 tint : source_color = vec4(1.0, 0.7, 0.2, 1.0);
uniform float alpha : hint_range(0.0, 1.0) = 0.0;
uniform float thickness = 0.06;
uniform float steps = 4.0;

void fragment() {
	vec2 d = min(UV, 1.0 - UV);
	float edge = min(d.x * 1.0, d.y * 1.7);
	float band = clamp(1.0 - edge / thickness, 0.0, 1.0);
	band = floor(band * steps) / steps;
	COLOR = vec4(tint.rgb, band * alpha);
}
