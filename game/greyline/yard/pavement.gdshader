shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/hemisphere.gdshaderinc"
// Wet, worn sorting lanes. The three colour bands share the same concrete
// and the grit in its low spots. No reflection viewport or depth sampler.
uniform sampler2D aggregate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pores : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D runoff : filter_linear_mipmap, repeat_enable;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world.xz;
	vec2 tile = p / 4.65;
	vec3 stone = texture(aggregate, tile).rgb;
	vec2 grit = texture(pores, tile).rg - 0.5;
	float age = texture(runoff, p * vec2(.041, .079)).r;
	vec4 wear = weather_at(p);
	float wet = smoothstep(.39, .71, age - .48*grit.x + .27*(wear.x-.5)) * (1.-.8*wear.z);
	// Saw cuts and old ochre lines run around the three straight sections.
	vec2 grid = abs(fract(p / vec2(3.0, 5.0)) - 0.5) * vec2(3.0, 5.0);
	vec2 footprint = max(fwidth(p), vec2(.002));
	vec2 seam = 1.0 - smoothstep(vec2(.012), vec2(.046) + footprint * .42, grid);
	seam *= min(vec2(1.0), .091 / footprint);
	float joint = 1.0 - max(seam.x, seam.y);
	float seat = smoothstep(-31.0, -11.0, p.y) * (1.0 - smoothstep(11.0, 31.0, p.y));
	float edge = abs(abs(p.x - 12.0 * seat) - 2.21);
	float stripe = 1.0 - smoothstep(.046, .089, edge);
	float dash = (1.0 - smoothstep(.039, .081, abs(edge - .228))) * step(.61, fract(p.y * .54));
	float distance_gain = 1.0 - smoothstep(16.0, 47.0, length(VERTEX));
	float paint = smoothstep(.15,.57,wear.x+.33*grit.x) * max(stripe, dash) * distance_gain * smoothstep(.19, .44, age + .18 * grit.y);
	vec3 dry = vec3(.39, .408, .45) * stone;
	vec3 damp = vec3(.17, .213, .252) * stone;
	float mud = smoothstep(.27,.79, .72*wear.y + .28*age + grit.x*.49);
	dry = mix(dry, stone * vec3(.54,.31,.17), mud * .82);
	vec3 ground = mix(dry, damp, wet);
	ground = mix(ground, vec3(.65, .427, .154), paint * (.65 + grit.y));
	float sky = station_light(p);
	ground = eroded_paving(ground, wear, wet, 1.-sky);
	// Only soften the toe in cavities already shadowed by the freight.
	float sheltered = max(0.0, .73 - sky);
	sky += .66 * sheltered * sheltered;
	ALBEDO = ground * sky * mix(1.0, .33 + .67 * joint, distance_gain);
	ROUGHNESS = mix(.78 + .14 * mud, .16, wet) + .07 * grit.y;
	SPECULAR = .51;
	// Resolve small pits under close work lights but spare the long street.
	vec3 lift = mat3(VIEW_MATRIX) * vec3(grit.x, 0.0, grit.y);
	NORMAL = normalize(NORMAL + lift * distance_gain * (.56 - .34 * wet));
	// The folded luminaires leave long broken marks along a wet deck.
	vec3 ray = normalize(world - CAMERA_POSITION_WORLD);
	vec3 reflection = reflect(ray, normalize(vec3(grit.x * .087, 1.0, grit.y * .15)));
	float grazing = clamp(1.0 + ray.y, 0.0, 1.0);
	vec2 ahead = p + reflection.xz * 8.0 / max(.16, reflection.y);
	float rows = abs(fract(ahead.x / 6.0) - 0.5);
	float sliver = 1.0 - smoothstep(.008, .081, rows);
	float streak = wet * sliver * distance_gain * grazing * grazing;
	EMISSION = mix(vec3(.135, .235, .271), vec3(.39, .21, .081), step(0.5, fract(ahead.x / 12.0))) * streak;
	EMISSION += vec3(.046, .085, .094) * wet * grazing * distance_gain;
	// A narrow strip of open sky reflects even in the train shadow.
	EMISSION += ground * vec3(.085, .14, .158) * (.66 + wet * .34);
	EMISSION *= mix(.27, 1.0, sky);
	// Cool bounce inside the tightest cover. Leave the open road untouched.
	EMISSION += vec3(.014, .018, .021) * (1.0 - sky) * (1.0 - sky);
}
