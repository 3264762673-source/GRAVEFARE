shader_type spatial;
render_mode unshaded, fog_disabled;

// The water, metal and lamp lenses share one opaque pass. COLOR.rgb gives
// hand-picked sRGB pigments, COLOR.a separates lens, enamel and tread.
uniform float morning : hint_range(0, 1) = 0.0;
uniform float reply : hint_range(0, 1) = 0.5;
uniform float seconds = 0.0;
uniform vec3 source = vec3(1.77, 1.82, 1.012);
uniform bool shore_plates = false;
uniform sampler2D surface_texture : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
varying vec3 local;
varying vec3 world_normal;

void vertex() {
	local = VERTEX;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

float hash21(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1183, 0.1057, 0.0973));
	q += dot(q, q.yzx + 23.21);
	return fract((q.x + q.y) * q.z);
}

float patina(vec2 p) {
	vec2 cell = floor(p);
	vec2 k = fract(p);
	k = k * k * (3.0 - 2.0 * k);
	return mix(mix(hash21(cell), hash21(cell + vec2(1.0, 0.0)), k.x),
		mix(hash21(cell + vec2(0.0, 1.0)), hash21(cell + vec2(1.0)), k.x), k.y);
}

// A raindrop spreads into a ring and fades as the film settles.
// The director is the sole clock, even when paused mid-motion.
float ringlet(vec2 p) {
	vec2 cell = floor(p);
	float key = hash21(cell);
	float beat = fract(seconds * 1.43 + key * 17.0);
	vec2 center = vec2(0.34 + 0.32 * key, 0.35 + 0.3 * fract(key * 11.0));
	float radius = length(fract(p) - center);
	float edge = abs(radius - beat * 0.302);
	return (1.0 - smoothstep(0.008, 0.053, edge)) * (1.0 - beat);
}

void fragment() {
	vec3 eye = normalize(mat3(INV_VIEW_MATRIX) * VIEW);
	vec3 n = normalize(world_normal);
	vec3 half_sky = normalize(mix(vec3(-0.77, 0.84, 0.46), vec3(0.21, 0.78, 0.86), morning));
	vec3 sky = mix(vec3(0.53, 0.78, 1.0), vec3(1.0, 0.77, 0.52), morning);
	vec3 fill = mix(vec3(0.19, 0.29, 0.43), vec3(0.42, 0.37, 0.37), morning);
	vec3 bounce = vec3(0.53, 0.29, 0.16);
	float lamp = 1.0 - step(0.08, COLOR.a);
	float gloss = 1.0 - COLOR.a;
	vec2 uv = vec2(local.x - local.z * 0.71, local.y + local.z * 0.57);
	float stain = patina(uv * vec2(8.0, 4.0));
	// Fade scratches before they become subpixel in a camera move.
	vec2 scored = uv * vec2(17.0, 89.0);
	vec2 pitch = fwidth(scored);
	float coverage = 1.0 - smoothstep(0.45, 1.35, max(pitch.x, pitch.y));
	float brush = (patina(scored) - 0.5) * 0.84 * coverage;
	float salt = smoothstep(0.73, 0.95, stain + 0.25 * brush);
	vec3 paint = mix(COLOR.rgb, vec3(0.57, 0.27, 0.15), 0.42 * salt);
	// Only the South Bank approach uses riveted plates. Keep the copper
	// lens, pooled water, clock and reflections independent of the pigment.
	if (shore_plates) {
		vec3 face = abs(n);
		vec2 plate = face.y > max(face.x, face.z) ? local.xz : (face.x > face.z ? local.zy : local.xy);
		float finish = dot(texture(surface_texture, plate * 0.64).rgb, vec3(0.25, 0.60, 0.15));
		paint *= 0.56 + 0.44 * clamp(finish / (OUTPUT_IS_SRGB ? 0.273 : 0.062), 0.32, 1.63);
	}
	float floor_tile = step(0.92, COLOR.a);
	float wave = 0.0;
	if (floor_tile > 0.0) {
		vec2 deck = local.xz;
		float oil = patina(deck * vec2(4.0, 2.36)) + stain * 0.31;
		float pool = smoothstep(0.53, 0.74, oil + brush * 0.055);
		wave = ringlet(deck * 2.09) * (1.0 - morning) * pool;
		gloss = mix(0.16, 0.78, pool);
		paint = mix(paint, vec3(0.081, 0.097, 0.132), pool * 0.61);
		n = normalize(n + vec3(brush, 0.0, stain - 0.5) * (0.075 + 0.33 * wave));
	}
	float edge = pow(1.0 - clamp(dot(n, eye), 0.0, 1.0), 3.0);
	vec3 lookup = reflect(-eye, n);
	float key = max(dot(n, half_sky), 0.0);
	float rough = (stain - 0.5) * 0.027 + brush * 0.044;
	float surface = lookup.y + rough;
	float stripe = smoothstep(0.23, 0.32, surface) * (1.0 - smoothstep(0.37, 0.48, surface));
	float wire = 1.0 - smoothstep(0.009, 0.045, abs(surface - 0.12));
	float cloud = smoothstep(-0.39, -0.31, surface) * (1.0 - smoothstep(-0.28, -0.1, surface));
	float lip = 1.0 - smoothstep(0.011, 0.054, abs(n.y + rough - 0.92));
	float spec = pow(max(0.0, dot(lookup, half_sky)), 42.0);
	float horizon = smoothstep(-0.085, 0.29, lookup.y);
	float sunlight = 0.45 * key + 0.18 * max(n.y, 0.0);
	vec3 diffuse = fill + sunlight * sky + bounce * max(0.0, -n.z) * 0.51;
	float facing = 0.16 + 0.84 * max(0.0, -n.z);
	vec3 color = paint * diffuse * (0.59 + 0.46 * stain + 0.22 * brush);
	color *= mix(vec3(0.89, 0.95, 1.0), vec3(0.83, 0.85, 0.9), morning);
	vec3 reflection = mix(sky, vec3(0.97, 0.88, 0.71), morning * 0.57);
	vec3 sheen = mix(bounce * 0.43, reflection, horizon) * (0.046 + 0.58 * stripe + 0.36 * edge);
	sheen += reflection * (0.5 * lip + 0.34 * wire) + bounce * cloud * facing * 0.62;
	sheen *= 1.0 - floor_tile * 0.32;
	color += (sheen + sky * (spec * 0.74 + wave * 0.47)) * gloss * (0.83 + brush * 0.34);
	// Local bounce from the signal falls off along the actual metalwork.
	vec3 offset = source - CAMERA_POSITION_WORLD + eye * length(VERTEX);
	float glow = 1.0 - smoothstep(0.08, 0.75, length(offset));
	float lit = max(0.0, dot(n, normalize(offset)));
	color += vec3(0.32, 0.139, 0.047) * glow * reply * (lit + 0.16);
	// Compact lamp glasses stay legible through storm blue and morning gold.
	if (lamp > 0.0) {
		vec3 glass = COLOR.rgb * 0.91;
		if (COLOR.a < 0.02) {
			vec2 lens = local.xy / 0.089;
			float radius = length(lens);
			float flute = sin(radius * 31.0 + 0.85);
			float fire = (1.0 - smoothstep(0.05, 1.11, radius)) + 0.13 * flute;
			float spark = 1.0 - smoothstep(0.03, 0.4, length(lens - vec2(0.27, 0.25)));
			vec3 hot = mix(vec3(0.85, 0.23, 0.04), vec3(1.0, 0.88, 0.55), clamp(fire + 0.29, 0.0, 1.0));
			glass = hot * (0.48 + 0.78 * reply) + vec3(0.45, 0.43, 0.36) * spark;
		}
		color = glass;
	}
	float range = length(VERTEX);
	float mist = smoothstep(5.6, 16.0, range);
	color = mix(color, mix(vec3(0.18, 0.31, 0.42), vec3(0.42, 0.43, 0.49), morning), mist * 0.63);
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(max(color, vec3(0.0)), vec3(2.2));
}
