shader_type spatial;
// Water on the registry and departure platforms. Reuse the hall tiles
// at their surveyed scale on both floors of the shaft.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/hemisphere.gdshaderinc"

uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D wet_mask : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tile_m = 3.0;
uniform float wet_tile_m = 24.0;
uniform float wet_threshold : hint_range(0.0, 1.0) = 0.55;
uniform float wet_softness : hint_range(0.01, 0.5) = 0.1;
uniform float wet_darken : hint_range(0.0, 1.0) = 0.6;
uniform float wet_roughness : hint_range(0.0, 1.0) = 0.08;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;

uniform bool shaft = false;
uniform float indirect : hint_range(0.0, 1.4) = 1.0;

varying vec3 world_pos;

// Approximate the upper lamps, not an object stuck to the camera. The
// archive opening and the two floors are disjoint. The reflected footprint
// stretches as the eye approaches the flags. Chips break up grazing streaks.
float pool(vec2 offset) {
	return 1.0 / (1.0 + dot(offset, offset));
}

vec3 vault(vec3 point, vec3 eye, vec2 chip, float film) {
	bool below = point.y < -2.0;
	vec2 here = point.xz;
	vec2 ray = (point.xz - eye.xz) / max(abs(eye.y - point.y), .55);
	vec2 lamp = below ? vec2(-1.8, 1.9) : vec2(0.0, 22.0);
	vec2 atrium = below ? vec2(-1.1, -.3) : vec2(0.0, 25.6);
	vec2 ceiling = here + ray * (below ? 5.4 : 3.0) + chip * .67;
	vec2 near_lamp = here + ray * (below ? 3.0 : 1.6) + chip * 1.8;
	vec2 pane = ceiling - atrium;
	float bars = .36 + .64 * smoothstep(.04, .12, abs(fract(pane.x * 1.26) - .5));
	float glass = pool(pane * vec2(.40,.17)) * bars;
	float flame = pool((near_lamp - lamp) * vec2(2.6,.61));
	vec3 cold = vec3(.18, .32, .409);
	vec3 brass = vec3(.56,.275,.085);
	vec3 low = below ? vec3(.115,.204,.245) : vec3(.124,.169,.215);
	float wash = pool((here - lamp) * .51);
	// Light leaking through the narrow west service opening.
	float west = below ? pool((here - vec2(-10.2, .0)) * vec2(.41,.32)) : 0.0;
	vec3 spill = cold * (.36 + .59 * glass) + (below ? cold : brass) * (wash * .35 + flame);
	return (low + west * brass * .19) * (.7 + film * .3) + spill * film;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_pos.xz / tile_m;
	vec3 base = texture(surface_texture, uv).rgb * tint.rgb;
	float rough = texture(roughness_texture, uv).r;
	float mask = texture(wet_mask, world_pos.xz / wet_tile_m).r;
	// Joints (high roughness, low albedo) hold water slightly before the slab faces.
	float wet = smoothstep(wet_threshold - wet_softness, wet_threshold + wet_softness, mask + (rough - 0.6) * 0.15);
	float sky = station_light(world_pos.xz);
	vec4 wear = weather_at(world_pos.xz);
	base = eroded_paving(base, wear, wet, 1.-sky);
	wet *= 1.0 - .84*max(wear.z, smoothstep(.52,.94,wear.x));
	float silt = smoothstep(.42, .66, rough * .43 + texture(wet_mask, world_pos.zx * .23).r * .48);
	silt *= (1.0 - wet) * (1.0 - 0.6 * sky);
	base = mix(base, vec3(.33,.195,.09), silt * .61);
	rough = mix(rough, .94, silt);
	ALBEDO = base * mix(1.0, wet_darken, wet) * sky;
	ROUGHNESS = mix(rough, wet_roughness, wet);
	SPECULAR = specular_amount * mix(0.54, 1.0, sky);
	vec3 detail = texture(normal_texture, uv).rgb;
	NORMAL_MAP = detail;
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 view = normalize(eye - world_pos);
	float grazing = 1.0 - abs(view.y);
	float film = (.12 + .88 * wet) * (.10 + .9 * grazing * grazing);
	vec2 chip = (detail.rg - .5) * vec2(2.0, -2.0);
	if (shaft) {
		vec3 bounce = vault(world_pos, eye, chip, film);
		EMISSION = indirect * bounce * (base + vec3(.035)) * sky;
	} else {
		// Daybreak washes the wet seams in a cool image of the sky.
		EMISSION = vec3(.040,.073,.097) * indirect * film * sky;
	}
	NORMAL_MAP_DEPTH = normal_strength * mix(1.0, 0.2, wet);
}
