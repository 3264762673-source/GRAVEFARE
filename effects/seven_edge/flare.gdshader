shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

// Optical depth through overlapping ellipsoids on the existing view quad.
// The lobe centres move apart during the flash. No accumulated screen history.
uniform sampler2D eddies : filter_linear_mipmap, repeat_enable;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float age : hint_range(0.0, 1.0) = 0.0;
uniform float heavy : hint_range(0.0, 1.0) = 0.0;
uniform float phase = 0.0;
uniform float peak = 1.0;
uniform bool detail = true;

varying vec2 centre;

void vertex() {
	vec3 socket = MODELVIEW_MATRIX[3].xyz;
	vec3 forward = -MODELVIEW_MATRIX[2].xyz;
	vec2 project = forward.xy - socket.xy * forward.z / min(-0.001, socket.z);
	vec2 axis = dot(project, project) > 0.00001 ? normalize(project) : vec2(0.0, 1.0);
	vec2 side = vec2(axis.y, -axis.x);
	// The offscreen mobile target can invert projection Y. Use the
	// magnitude here so the jet always points along the projected axis.
	float height = max(0.001, -socket.z) * 2.0 / abs(PROJECTION_MATRIX[1][1]);
	float extent = mix(0.49, 1.0, strength) * (1.0 + 0.14 * age);
	float width = mix(0.161, 0.214, heavy);
	float reach = mix(0.184, 0.228, heavy);
	vec2 spread = axis * (VERTEX.y + 0.232) * reach + side * VERTEX.x * width;
	float lip = mix(0.026, 0.012, heavy);
	vec3 position = socket + vec3((spread * extent + axis * lip) * height, 0.0);
	centre = position.xy / height;
	// Keep the projected anchor fixed, with enough depth clearance for
	// the front rim of the first-person housing. Depth testing stays on.
	VERTEX = position * mix(0.65, 0.86, heavy);
	Z_CLIP_SCALE = 0.6;
}

// Half the chord of a view ray through a unit sphere in local coordinates.
float chord(vec2 p) {
	return sqrt(max(0.0, 1.0 - dot(p, p)));
}

void fragment() {
	float opening = smoothstep(0.059, 0.109, length(centre));
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y - 0.268);
	vec2 drift = vec2(phase * 0.169, -age * 0.42);
	float curl = texture(eddies, p * vec2(0.43, 1.1) + drift).r - 0.5;
	float grain = texture(eddies, p.yx * vec2(2.16, 1.38) - drift + curl * 0.11).r - 0.5;
	float fold = 0.18 * curl + 0.092 * grain;
	float rise = max(0.0, p.y);
	float bend = sin(phase + rise * 8.0);
	p.x -= fold * (0.7 + rise) + bend * rise * 0.15;
	p.y += fold * 0.36;
	// Dense root, turbulent leading cap and two opposing lobes at the collar.
	float root = chord(p / vec2(0.36, 0.142));
	float cap = chord((p - vec2(0.035 * bend, 0.105 + age * 0.108)) / vec2(0.45 + fold, 0.175));
	vec2 split = vec2(abs(p.x), p.y - 0.060 * p.x * cos(phase));
	float shoulder = chord((split - vec2(0.36 + 0.16 * age, 0.094)) / vec2(0.294, 0.092));
	float ledge = abs(split.y - split.x * 0.243);
	float rays = (1.0 - smoothstep(0.002, 0.041, ledge)) * (1.0 - smoothstep(0.38, 0.95, split.x));
	float jet = chord((p - vec2(0.013, 0.261)) / vec2(0.083 + 0.027 * bend, 0.357));
	float gas = cap * 0.51 + shoulder * 0.49 + root * 0.77;
	float depth = gas * max(0.23, 1.0 + 1.17 * curl + 0.64 * grain);
	float rim = max(0.0, 1.0 - dot(p * vec2(1.12, 2.9), p * vec2(1.12, 2.9)));
	// Keep the hot interval short. The softer, expanding vapour shares
	// its quad and noise reads, so it cannot turn into a second flash.
	float hot_age = min(1.0, age * mix(1.524, 1.471, heavy));
	float heat = (1.0 - hot_age) * (1.0 - hot_age);
	vec3 amber = vec3(1.0, 0.265, 0.038) * (depth * 0.76 + rays * 0.62 + rim * rim * 0.24);
	vec3 gold = vec3(1.0, 0.75, 0.30) * (jet * 0.87 + gas * gas * 0.48);
	vec3 centre_fire = vec3(1.0, 0.974, 0.845) * root * root;
	float cooling = smoothstep(0.08, 0.50, age) * (1.0 - smoothstep(0.53, 1.0, age));
	vec2 cloud = vec2(abs(p.x + 0.09 * bend * age), p.y - 0.22 * age);
	cloud.x -= 0.23 + age * 0.21;
	cloud.y -= 0.085 + 0.23 * grain + p.x * 0.067;
	float billow = chord(cloud / vec2(0.26 + age * 0.19, 0.123 + age * 0.09));
	float density = billow * clamp(0.66 + curl * 1.42 + grain * 0.85, 0.0, 1.0);
	vec3 veil = mix(vec3(0.42, 0.49, 0.55), vec3(1.0, 0.48, 0.19), depth);
	vec3 light = (amber + (gold + centre_fire) * heat) * (1.0 - hot_age) * (1.0 - 0.32 * hot_age);
	// Shoulder the blue and green before the additive pass saturates
	// them. Keep incandescent white in one torn axial seam. The two
	// brass cheeks retain their shading even on a bright background.
	vec3 shoulder_light = max(vec3(0.0), light - vec3(0.72, 0.52, 0.27));
	// Leave room for the contact glint when the muzzle overlaps a close plate.
	light /= 1.0 + shoulder_light * vec3(0.16, 1.26, 1.78);
	float slit = 1.0 - smoothstep(0.028, 0.176, abs(p.x + fold + 0.14 * p.y));
	light += vec3(0.0, 0.15, 0.52) * slit * root * root * heat;
	if (detail && age < 0.33) {
		// One ragged, asymmetrical spur. Its travel stays behind the
		// common sight opening and dies before the main core cools.
		float run = p.x * (sin(phase) < 0.0 ? -1.0 : 1.0);
		float skew = abs(p.y - 0.036 - run * (0.276 + 0.046 * bend) + 0.024 * grain);
		float line = 1.0 - smoothstep(0.004, 0.043 - 0.019 * run, skew);
		float taper = smoothstep(0.17, 0.37, run) * (1.0 - smoothstep(0.61, 0.91, run));
		light += vec3(0.86, 0.51, 0.156) * line * taper * (1.0 - smoothstep(0.0, 0.33, age));
	}
	ALBEDO = light + veil * (0.23 * cooling * density);
	ALPHA = opening * strength * peak;
}
