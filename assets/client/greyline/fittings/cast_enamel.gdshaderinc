// Clamps, seals and enamel panels travel with their coach. Sample the
// casting, never the world coordinates or the camera, for paint damage.
uniform sampler2D tooth : filter_linear_mipmap, repeat_enable;
uniform sampler2D knurl : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float sky_gain : hint_range(0.0, 1.4, 0.02) = 0.88;
uniform float wear_amount : hint_range(0.0, 1.0, 0.01) = 0.52;
uniform float lamp_gain : hint_range(0.0, 1.4, 0.02) = 0.82;

varying vec2 scuff;
varying vec4 alloy;
varying vec3 lighting;
varying float recess;
varying float edge;
varying float lamp;
#ifdef FIELD_LIVERY
uniform sampler2D scale_map : filter_linear_mipmap, repeat_enable;
uniform float field_wear : hint_range(0.0, 1.0, 0.01) = 0.0;
varying vec3 scale_plane;
#endif
#ifdef MAIL_CAB
varying vec3 pane;
uniform sampler2D scale_map : filter_linear_mipmap, repeat_enable;
varying vec3 chassis;
#endif

void vertex() {
	// Palette 0 through 7 matches the static castings. The other finishes
	// belong to the mail cars, driving cabs and manned ticket windows.
	float m = UV.x;
#ifdef DAWN_DRIVE
	m = mod(m, 16.0);
#endif
#ifdef MAIL_CAB
	// The housing, gaskets, wipers and glass share the same draw. Pane
	// coordinates follow the rebased and vertically scaled cab casting.
	pane = vec3((abs(VERTEX.x) - 0.547) * 2.20,
				(VERTEX.y * 0.931579 - 0.407) * 3.34, (m > 6.5 && m < 7.5) ? 1.0 : 0.0);
	chassis = VERTEX;
#endif
	alloy = vec4(0.047, 0.054, 0.065, 0.16);
	lamp = 0.0;
	if (m > 11.5) {
		alloy = vec4(0.43, 0.88, 0.91, 0.21);
		lamp = 0.89;
	} else if (m > 10.5) {
		alloy = vec4(1.0, 0.60, 0.24, 0.16);
		lamp = 0.93;
	} else if (m > 9.5) {
		alloy = vec4(0.76, 0.60, 0.38, 0.19);
	} else if (m > 8.5) {
		alloy = vec4(0.235, 0.126, 0.087, 0.12);
	} else if (m > 7.5) {
		alloy = vec4(0.354, 0.077, 0.078, 0.43);
	} else if (m > 6.5) {
		alloy = vec4(0.047, 0.137, 0.177, 0.64);
	} else if (m > 5.5) {
		alloy = vec4(0.265, 0.413, 0.39, 0.38);
	} else if (m > 4.5) {
		alloy = vec4(0.75, 0.49, 0.252, 0.81);
	} else if (m > 3.5) {
		alloy = vec4(0.496, 0.525, 0.57, 0.73);
	} else if (m > 2.5) {
		alloy = vec4(0.456, 0.24, 0.136, 0.71);
	} else if (m > 1.5) {
		alloy = vec4(0.069, 0.208, 0.205, 0.45);
	} else if (m > 0.5) {
		alloy = vec4(0.175, 0.19, 0.209, 0.67);
	}
	recess = clamp(UV.y, 0.0, 1.0);
	// The fractional overrun is authored only at exposed fillets.
	edge = clamp((UV.y - 1.0) * 5.0, 0.0, 1.0);
#ifdef FIELD_LIVERY
	// Keep runoff vertical on upright panels and turn it along flat tops.
	// Bare hardware tarnishes less than painted iron. Leave the gasket,
	// glass, leather, ivory lettering and signal colours intact.
	vec2 face = vec2(VERTEX.x + 0.83 * VERTEX.z, VERTEX.y + abs(NORMAL.y) * VERTEX.z);
	float finish = m > 0.5 && m < 6.5 ? 0.68 : 0.0;
	if ((m > 1.5 && m < 2.5) || (m > 7.5 && m < 8.5)) {
		finish = 1.0;
	}
	scale_plane = vec3(face, finish * field_wear);
#endif
	scuff = vec2(VERTEX.x + 0.847 * VERTEX.z, VERTEX.y + 0.36 * VERTEX.x - 0.21 * VERTEX.z);
	scuff = scuff * 0.88 + vec2(0.123, -0.183) * m;
#ifdef DAWN_DRIVE
	// Stamp the scuffs in the blade's own coordinates before the shaft
	// moves. The iron case, fasteners and mounting ribs stay at rest.
	if (UV.x >= 32.0) {
		float heat = m < 6.5 ? drive.z : drive.w;
		alloy.rgb = mix(alloy.rgb, vec3(0.94, 0.53, 0.21), 0.64 * heat);
		lamp = heat * 0.79;
	} else if (UV.x >= 16.0) {
		mat2 spin = mat2(vec2(drive.x, drive.y), vec2(-drive.y, drive.x));
		vec2 pivot = vec2(0.0, 3.239);
		VERTEX.xy = pivot + spin * (VERTEX.xy - pivot);
		NORMAL.xy = spin * NORMAL.xy;
		TANGENT.xy = spin * TANGENT.xy;
		BINORMAL.xy = spin * BINORMAL.xy;
	}
#endif
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	float roof = smoothstep(-0.61, 0.96, dot(n, vec3(-0.41, 0.74, 0.53)));
	lighting = mix(vec3(0.101, 0.079, 0.07), vec3(0.13, 0.214, 0.285), roof);
}

void fragment() {
	vec3 dirt = texture(tooth, scuff).rgb;
	vec2 ridges = texture(knurl, scuff * 1.41).rg * 2.0 - 1.0;
	float flecks = texture(tooth, scuff * vec2(2.67, 5.53) + vec2(0.39, 0.81)).r;
	float clarity = 1.0 - smoothstep(0.009, 0.048, length(fwidth(scuff)));
	float moss = smoothstep(0.022, 0.138, dirt.r - dirt.b);
	float contrast = clamp((dirt.g - 0.22) * 1.15 + (flecks - 0.23) * 0.9, -0.29, 0.28);
	float chip = smoothstep(0.21, 0.38, flecks + edge * 0.19 - 0.12 * dirt.b);
	float wear = wear_amount * (1.0 - lamp) * clarity;
	vec3 paint = mix(alloy.rgb, vec3(0.38, 0.195, 0.091), wear * moss * 0.63);
	paint = mix(paint, vec3(0.54, 0.517, 0.467), chip * wear * (0.48 + 0.36 * edge));
	paint *= 0.95 + contrast * (0.45 + wear);
	float metal = clamp(alloy.a + chip * 0.20 * wear - moss * wear * 0.28, 0.0, 1.0);
	vec3 slope = fwidth(NORMAL);
	float soften = min(1.0, dot(slope, slope));
	float rough = clamp(0.53 - 0.28 * metal + 0.13 * moss - 0.1 * contrast + 0.15 * soften, 0.24, 0.84);
	vec2 scratch = ridges * clarity * (0.12 + 0.20 * wear) * (1.0 - lamp);
#ifdef FIELD_LIVERY
	// Mip-filtered paint loss survives beyond the fine scratch fade.
	if (field_wear > 0.0) {
		vec4 crust = texture(scale_map, scale_plane.xy * 0.49 + vec2(0.13, 0.64));
		vec4 stain = texture(scale_map, scale_plane.xy * vec2(0.193, 0.157));
		float pitting = 0.54 * crust.r + 0.33 * stain.r + 0.13 * crust.a;
		float drip = smoothstep(0.51, 0.78, stain.g + 0.22 * (crust.g - 0.5));
		float oxide = scale_plane.z * smoothstep(0.52, 0.67, pitting + 0.08 * drip);
		float rub = scale_plane.z * smoothstep(0.65, 0.77, pitting + 0.21 * edge + 0.09 * crust.b);
		paint *= 1.0 + scale_plane.z * (0.48 * (stain.r - 0.5) - 0.36 * drip - 0.31 * crust.b);
		paint = mix(paint, vec3(0.235, 0.097, 0.046) * (0.47 + crust.a), 0.78 * oxide);
		paint = mix(paint, vec3(0.48, 0.45, 0.38) * (0.55 + crust.a), 0.82 * rub);
		metal = mix(metal * (1.0 - 0.75 * oxide), 0.78, rub);
		rough = mix(mix(rough, 0.89, oxide), 0.31, rub);
	}
#endif
#ifdef MAIL_CAB
	// Gravity streaks follow the cab through every switch. The carriage
	// windows and state lenses keep their original reflection and signal.
	vec2 carriage = vec2(chassis.x + .81 * chassis.z, chassis.y + .08 * chassis.z);
	vec4 run = texture(scale_map, carriage * vec2(.54, .34));
	float apron = 1.0 - smoothstep(-.78, .19, chassis.y);
	float flake = smoothstep(.54, .71, .45 * run.r + .36 * run.g + .19 * run.a + .13 * apron);
	flake *= (1.0 - lamp) * (1.0 - pane.z);
	paint = mix(paint, vec3(.36, .159, .078) * (.47 + .88 * run.a), flake * .8);
	paint *= 1.0 - .42 * apron * run.g;
	metal *= 1.0 - .76 * flake;
	rough = mix(rough, .89, .78 * flake);
	scratch *= 1.0 - pane.z;
#endif
	NORMAL = normalize(NORMAL + TANGENT * scratch.x + BINORMAL * scratch.y);
	// The roof strip and the warmer windows are in the same orientation
	// as the actor's visor. Broaden distant specular lobes for slow pans.
	vec3 ray = reflect(-VIEW, NORMAL);
	vec3 outside = mat3(INV_VIEW_MATRIX) * ray;
	float tilt = outside.y + outside.x * 0.24;
	float blur = rough * 0.23 + 0.17 * soften;
	float cold = 1.0 - smoothstep(0.014, 0.072 + blur, abs(tilt - 0.54));
	cold *= smoothstep(0.025, 0.135, abs(outside.x + 0.38));
	float warm = 1.0 - smoothstep(0.022, 0.088 + blur, abs(tilt + 0.22));
	float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 polish = vec3(0.266, 0.39, 0.46) * cold + vec3(0.275, 0.155, 0.079) * warm;
	polish *= (0.14 + metal * 0.78) * (0.6 + 0.4 * clarity) * (1.0 - rough);
	polish += vec3(0.098, 0.127, 0.174) * grazing * grazing * (0.3 + metal);
	ALBEDO = paint * recess;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = (paint * lighting + polish) * recess * sky_gain + lamp * alloy.rgb * lamp_gain;
#ifdef MAIL_CAB
	// The train turns beneath the overhead windows. A wide, soft sky band
	// and a narrow series of panes slide together in reflected world space.
	// Keep the lower glass dark at eye level without stamping the iron map
	// or its rivets across it. No transparent pass or reflection probe.
	float spread = clamp(fwidth(tilt) * 0.85, 0.007, 0.095);
	if (pane.z > 0.5) {
		float seal = 1.0 - smoothstep(0.83, 1.01, max(abs(pane.x), abs(pane.y)));
		float angle = outside.y + 0.10 * outside.x;
		float transom = 1.0 - smoothstep(0.033, 0.067 + spread, abs(angle - 0.204));
		float upright = abs(fract(outside.x * 3.3 - 0.19) - 0.5);
		float opening = smoothstep(0.022, 0.068 + spread, upright);
		float horizon = smoothstep(-0.22, 0.40, angle);
		float rim = 1.0 - smoothstep(0.004, 0.013 + spread, abs(angle - 0.296));
		vec3 reflection = mix(vec3(0.013, 0.018, 0.027), vec3(0.078, 0.153, 0.207), horizon);
		reflection += vec3(0.097, 0.158, 0.173) * (transom * opening + rim * 0.54);
		reflection += vec3(0.212, 0.095, 0.044) * warm * 0.42;
		reflection += vec3(0.131, 0.197, 0.240) * grazing * grazing;
		ALBEDO = vec3(0.012, 0.044, 0.065);
		ROUGHNESS = 0.28 + spread;
		SPECULAR = 0.23;
		METALLIC = 0.20;
		EMISSION = reflection * (0.46 + 0.54 * seal) * recess * sky_gain;
	}
#endif
}
