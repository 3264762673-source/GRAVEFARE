shader_type spatial;
render_mode unshaded, skip_vertex_transform, shadows_disabled, cull_disabled, depth_draw_never;

#include "res://effects/grey_blast/flight.gdshaderinc"

uniform float deck_drop = 0.66;

// The local clock honours both the combat presentation hold and pause.
// x is seconds, y is the radius in metres, z rolls the plume, w limits range.
uniform vec4 burst = vec4(0.0, 3.5, 0.0, 30.0);
uniform float flare : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D convection : filter_linear_mipmap, repeat_enable;
uniform vec4 salts : source_color = vec4(0.61, 0.81, 0.86, 1.0);
uniform vec4 copper : source_color = vec4(1.0, 0.455, 0.115, 1.0);

varying vec4 ink;
varying vec4 pattern;
varying vec2 eddy;
varying vec3 inward;

vec2 roll(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

void vertex() {
	float kind = floor(UV2.x);
	float seed = fract(UV2.x);
	float rise = UV2.y;
	float t = burst.x;
	float k = clamp(burst.y * 0.285714, 0.58, 1.27);
	vec3 aim = VERTEX - vec3(UV * 0.03125, 0.0);
	aim.xz = roll(aim.xz, burst.z * TAU);
	vec3 point = vec3(0.0);
	vec2 half_size = vec2(0.0);
	float alpha = 1.0;
	float heat = 0.0;
	float life = 0.0;
	float spin = 0.0;
	vec3 shade = copper.rgb;
	float phase = t;
	float r = fract(seed * 24.527 + rise * 15.612 + burst.z);
	float drift = 0.0;
	float distance_to_eye = length(MODELVIEW_MATRIX[3].xyz);
	float near = smoothstep(1.08, 4.8, distance_to_eye);

	if (kind < 0.5) {
		// A low, interrupted sheet runs out to the existing damage radius.
		life = clamp(t * 3.7, 0.0, 1.0);
		float q = 1.0 - life;
		float radius = mix(0.12, min(6.0, burst.y), 1.0 - q * q * q);
		float width = 0.035 + q * 0.17;
		point = aim * max(0.0, radius + UV.y * width * k);
		point.y += -max(0.0, deck_drop - 0.067) + 0.046 * q * sin(rise * 12.0 * TAU);
		shade = mix(vec3(1.0, 0.83, 0.55), salts.rgb, smoothstep(0.0, 0.20, t));
		alpha = deck_drop < 0.0 ? 0.0 : q * q * mix(0.58, 0.91, near);
	} else if (kind < 1.5) {
		// A very brief folded aperture in the ruptured shell.
		life = clamp(t * 8.9, 0.0, 1.0);
		half_size = vec2(0.65 + 0.49 * life, 0.28 + 0.37 * life) * k;
		heat = 1.0 - life;
		spin = (burst.z - 0.5) * 0.8;
		shade = mix(copper.rgb, vec3(1.0, 0.935, 0.67), heat);
		alpha = (1.0 - life * life) * mix(0.77, 1.0, near) * flare;
	} else if (kind < 3.5) {
		// Two families of lobes. Hot vents follow the ribs, the lower
		// pressure mist decelerates and rises as the vapour cools.
		bool jet = kind < 2.5;
		float delay = jet ? (seed - 0.5) * 0.033 : 0.038 + seed * 0.060;
		phase = max(0.0, t - delay);
		float lifetime = (jet ? 0.24 : 0.47) + 0.135 * rise;
		life = clamp(phase / lifetime, 0.0, 1.0);
		float pressure = 1.0 - exp(-phase * (jet ? 12.8 : 8.2));
		float radius = (0.13 + pressure * (0.23 + r * 0.87)) * k;
		point = aim * radius;
		float loft = jet ? (rise * 1.27 - 0.37) : (-0.46 + rise * 0.37);
		point.y += pressure * loft * k + phase * phase * (jet ? 1.28 : 2.2);
		point.xz += vec2(-aim.z, aim.x) * (seed - 0.5) * 0.56 * life;
		float inflate = 0.37 + pressure * (0.45 + 0.36 * seed);
		inflate *= mix(0.79, 1.0, near);
		half_size = jet ? vec2(0.25 + life * 0.05, (0.56 + 0.31 * r) - life * 0.36) : vec2(0.37, 0.42);
		half_size *= k * inflate * (0.84 + rise * 0.31);
		heat = (1.0 - smoothstep(0.01, jet ? 0.18 : 0.14, phase)) * (jet ? 1.0 : 0.42);
		aim.y = loft + 1.4 * phase;
		spin = (seed - 0.5) * life * 2.8;
		drift = (seed - 0.5) * 0.65;
		float cool = 0.5 * rise + 0.35 * pressure;
		shade = mix(mix(vec3(0.39, 0.33, 0.31), salts.rgb, cool), copper.rgb, heat);
		alpha = smoothstep(0.0, jet ? 0.021 : 0.05, phase) * (1.0 - smoothstep(0.12, 1.0, life));
		alpha *= (jet ? 0.97 : 0.58) * mix(0.63, 1.0, near);
	} else {
		// Ceramic splinters tumble. Smaller incandescent beads follow their
		// velocity vector. Both arc down with a single damped floor rebound.
		bool chip = kind < 4.5;
		float delay = 0.044 * seed;
		phase = max(0.0, t - delay);
		life = clamp(phase / ((chip ? 0.46 : 0.26) + rise * 0.23), 0.0, 1.0);
		float speed = (chip ? 2.8 : 5.2) + (chip ? 2.5 : 5.3) * r;
		float launch = (rise * 6.9 - 2.0) * k;
		float drag = chip ? 1.2 : 2.1;
		float drop = deck_drop < 0.0 ? -1.0 : max(0.0, deck_drop - 0.031);
		vec4 arc = deck_flight(drop, launch, phase, chip);
		float speed_gain = exp(-arc.w * drag);
		point = aim * k * (0.18 + speed * (1.0 - speed_gain) / drag);
		point.y = arc.x;
		aim.xz *= speed * k * speed_gain * arc.z;
		aim.y = arc.y;
		float tumble = seed * TAU + (9.5 + r * 12.0) * arc.w;
		spin = chip ? tumble : 0.0;
		half_size = chip ? vec2(0.013 + 0.023 * abs(cos(tumble)), 0.065) : vec2(0.010, 0.124 * (1.0 - life) * arc.z + 0.013);
		half_size *= k * (0.57 + 0.81 * seed);
		heat = 1.0 - smoothstep(0.0, chip ? 0.19 : 0.42, phase);
		shade = chip ? mix(vec3(0.14, 0.112, 0.12), copper.rgb, heat) : mix(copper.rgb, vec3(1.0, 0.94, 0.63), heat);
		alpha = smoothstep(0.0, 0.013, phase) * (1.0 - smoothstep(0.43, 1.0, life));
		if (deck_drop < 0.0) alpha *= smoothstep(-1.5, -1.28, point.y);
	}
	// Cool the pressure front and ceramic pieces without losing their motion.
	// Save the short white aperture and flying embers for full flash.
	if (kind < 0.5) {
		shade = mix(vec3(0.31, 0.34, 0.38), shade, flare);
		alpha *= mix(0.48, 1.0, flare);
	} else if (kind > 1.5) {
		shade = mix(mix(vec3(0.16, 0.15, 0.14), shade, 0.22), shade, flare);
		heat *= flare;
		if (kind > 4.5) {
			alpha *= flare;
		}
	}
	vec3 eye = (MODELVIEW_MATRIX * vec4(point, 1.0)).xyz;
	inward = vec3(0.0);
	alpha *= 1.0 - smoothstep(0.74 * burst.w, burst.w, distance_to_eye);
	alpha *= smoothstep(0.19, 0.83, -eye.z);
	if (kind > 0.5) {
		vec3 velocity = (MODELVIEW_MATRIX * vec4(aim, 0.0)).xyz;
		vec2 direction = kind > 3.5 ? projected_flight(velocity, eye) : velocity.xy;
		vec2 axis = vec2(0.0, 1.0);
		if (kind >= 1.5 && dot(direction, direction) > 0.0001) {
			axis = normalize(direction);
		}
		axis = roll(axis, spin);
		if (kind > 1.5 && kind < 3.5) {
			vec3 source = MODELVIEW_MATRIX[3].xyz - eye;
			source /= max(0.1, length(source));
			inward = vec3(dot(source.xy, vec2(axis.y, -axis.x)), dot(source.xy, axis), source.z);
		} else if (kind > 4.5 && seed > 0.61) {
			float pixel = 2.0 * max(0.0, -eye.z) / max(1.0, VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
			half_size.x = max(half_size.x, min(0.019, 0.69 * pixel * flare));
		}
		// Bound projected card sizes when dashing through a burst.
		float clearance = smoothstep(1.0, 2.3, distance_to_eye);
		float bound = max(0.0, -eye.z) * mix(0.126, 0.29, clearance);
		half_size *= min(1.0, bound / max(0.001, max(half_size.x, half_size.y)));
		alpha *= mix(0.54, 1.0, clearance);
		vec2 corner = UV * half_size;
		eye.xy += axis * corner.y + vec2(axis.y, -axis.x) * corner.x;
	}
	// Retired cards collapse before rasterisation.
	bool retired = kind < 0.5 ? (life >= 1.0 || deck_drop < 0.0) : alpha < 0.003;
	VERTEX = retired ? vec3(0.0, 0.0, -1.0) : eye;
	ink = vec4(shade, alpha);
	pattern = vec4(kind, heat, rise, near);
	eddy = UV * (0.32 + 0.12 * seed) + vec2(seed * 8.0 + phase * drift, rise - phase * 0.52);
}

void fragment() {
	float kind = pattern.x;
	float heat = pattern.y;
	float r2 = dot(UV, UV);
	float cover = ink.a;
	vec3 pigment = ink.rgb;
	if (kind < 0.5) {
		float noise = texture(convection, vec2(pattern.z * 6.0, UV.y * 0.33 + burst.x)).r;
		float track = abs(UV.y + 0.15 * (noise - 0.5));
		cover *= (1.0 - smoothstep(0.04, 0.65, track)) * smoothstep(0.18, 0.58, noise);
	} else if (kind < 1.5) {
		float star = max(1.0 - smoothstep(0.0, 0.55, r2), exp(-15.0 * abs(UV.y)) * (1.0 - UV.x * UV.x));
		cover *= star;
		pigment *= 1.0 + 0.4 * star;
	} else if (kind < 3.5) {
		float cell = texture(convection, eddy).r;
		float grain = texture(convection, eddy.yx * 2.45 + vec2(cell * 0.19, burst.x * 0.15)).r;
		float cloud = 0.64 * cell + 0.36 * grain;
		float taper = kind < 2.5 ? mix(3.6, 0.92, UV.y * 0.5 + 0.5) : 1.0;
		vec2 drift_uv = UV + (vec2(cell, grain) - 0.5) * 0.74;
		float edge = dot(drift_uv * vec2(taper, 1.0), drift_uv) + (0.51 - cloud) * 2.68;
		float body = smoothstep(0.02, 0.72, 0.66 - edge);
		float rim = 1.0 - smoothstep(0.0, 0.235, abs(0.42 - edge));
		float feather = 1.0 - smoothstep(0.52, 1.0, r2);
		cover *= feather * (body * 0.79 + rim * 0.21) * smoothstep(0.04, 0.61, cloud + 0.04);
		pigment *= 0.48 + cloud + 0.12 * UV.y;
		// Hot pockets illuminate the inner folds. The outer rolling edge
		// cools first, retaining a dark silhouette against lit masonry.
		float fold = smoothstep(0.24, 0.76, cloud + 0.24 * (cell - grain));
		float cavity = body * (1.0 - fold);
		// The nearer face of a fold can hide its own bright interior.
		// Reuse the two convection reads and the real depth of each lobe.
		float front = max(0.0, 1.0 - 1.45 * dot(drift_uv, drift_uv));
		float facing = dot(vec3(drift_uv * 1.28, front), inward);
		float lit = smoothstep(-0.65, 0.72, facing + (fold - 0.5) * 0.37);
		pigment *= (0.58 + 0.45 * fold) * (0.81 + 0.33 * lit);
		pigment += vec3(0.75, 0.31, 0.09) * heat * (cavity + 0.38 * rim) * (0.65 + 0.71 * lit);
		pigment += vec3(0.44, 0.26, 0.13) * heat * heat * body;
		pigment += vec3(0.25, 0.21, 0.17) * rim * (0.16 + 0.84 * flare);
	} else if (kind < 4.5) {
		vec2 bevel = vec2(UV.x + 0.24 * UV.y, UV.y - 0.28 * UV.x);
		float shape = max(abs(bevel.y), abs(bevel.x) + 0.56 * abs(UV.y - 0.23));
		cover *= 1.0 - smoothstep(0.65, 0.96, shape);
		pigment += vec3(0.98, 0.82, 0.58) * step(0.31, bevel.x) * (0.45 * flare + 0.55 * heat);
		pigment *= 1.0 - 0.38 * step(0.23, bevel.y);
	} else {
		cover *= 1.0 - smoothstep(0.05, 1.0, r2);
		float lead = smoothstep(-0.91, 0.61, UV.y);
		pigment *= mix(vec3(0.81, 0.46, 0.29), vec3(1.4), lead);
	}
	// The sight line reopens after the first glint, including through smoke.
	vec2 centre = (SCREEN_UV - 0.5) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0);
	float inner = smoothstep(0.025, mix(0.116, 0.057, pattern.w), length(centre));
	float reopen = smoothstep(.018, .094, burst.x);
	if (kind > 1.5 && kind < 3.5) {
		reopen = smoothstep(.012, .082, burst.x);
	}
	cover *= mix(1.0, inner, reopen);
	ALBEDO = pigment;
	ALPHA = clamp(cover, 0.0, 1.0);
}
