shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/client/greyline/armory/patina.gdshaderinc"

uniform float hand_depth = .6;
varying float altitude;

void vertex() {
	Z_CLIP_SCALE = hand_depth;
	altitude = (MODEL_MATRIX * vec4(VERTEX, 1.)).y;
}

void fragment() {
	ironworks(COLOR, UV, UV2, VERTEX, VIEW, NORMAL, ALBEDO, METALLIC, ROUGHNESS, SPECULAR, EMISSION);
	if (display_glint > .0) {
		// Restrict the old display scan to a narrow band over the metal.
		float signal = abs(fract(altitude * .86 - TIME * .43) - .5);
		float pulse = 1. - smoothstep(.005, .031 + min(fwidth(altitude),.04), signal);
		EMISSION += vec3(.072,.21,.26) * (display_glint * pulse);
	}
}
