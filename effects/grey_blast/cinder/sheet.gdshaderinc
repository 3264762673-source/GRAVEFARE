#include "res://effects/grey_blast/flight.gdshaderinc"

// Use the existing six families of pressure-release quads. No extra layer
// of geometry, screen copy, refraction, full-screen tint or global clock.
// burst: seconds, radius, angle in turns, cull distance.
// pulse: flash preference, measured floor drop, residual cloud density.
uniform vec4 burst = vec4(0.055, 1.0, 0.35, 30.0);
uniform vec3 pulse = vec3(1.0, 0.19, 1.0);
uniform float halo : hint_range(0., 1.) = 1.;
uniform vec4 cuts[6];
uniform sampler2D book : filter_linear, repeat_disable;
uniform sampler2D turbulence : filter_linear_mipmap, repeat_enable;
#ifdef CINDER_SOFT
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float fade_width : hint_range(0.01, 0.32) = 0.13;
#endif

// Family, normalised turn of the roll, luminosity, surface clearance.
varying vec4 marks;
// Direction of the release in the rotating local frame of a billow.
varying vec3 inward;

vec2 twist(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// Polar samples are shared by every family and retained across changes of
// quality. Keep the last edge tight when one sample is open to the aisle.
float sector(float turn) {
	float ray = fract(turn) * 24.;
	int a = int(floor(ray)) % 24;
	int b = (a + 1) % 24;
	float left = cuts[a / 4][a % 4];
	float right = cuts[b / 4][b % 4];
	float f = fract(ray);
	if (abs(left - right) > 0.95) {
		// The direction straddles a pier edge. Do not interpolate a
		// reachable distance through a solid corner into the next aisle.
		return min(left, right);
	}
	return mix(left, right, f);
}

vec4 cell(vec2 p, float page) {
	vec2 square = vec2(mod(page, 4.), floor(page * .25));
	// Two blank texels surround each exposure in the 192 px atlas.
	vec2 inset = (p * .5 + .5) * (47./48.) + (.5 / 48.);
	return texture(book, (square + inset) * .25);
}

vec4 flip(vec2 p, float age) {
	float frame = clamp(age, 0., 1.) * 15.;
	#ifdef CINDER_SOFT
		float a = floor(frame);
		return mix(cell(p, a), cell(p, min(a + 1., 15.)), fract(frame));
	#else
		return cell(p, floor(frame + .5));
	#endif
}

void vertex() {
	float kind = floor(UV2.x);
	float seed = fract(UV2.x);
	float rise = UV2.y;
	float t = burst.x;
	float k = clamp(burst.y * .285714, .58, 1.27);
	float span = length(MODELVIEW_MATRIX[3].xyz);
	float clearance = smoothstep(1.0, 2.3, span);
	float strength = pulse.x;
	float roll = fract(seed * 24.527 + rise * 15.612 + burst.z);
	vec3 aim = VERTEX - vec3(UV * .03125, 0.);
	aim.xz = twist(aim.xz, burst.z * TAU);
	vec3 point = vec3(0.);
	vec2 size = vec2(0.);
	float alpha = 0.;
	float heat = 0.;
	float life = 0.;
	float spin = 0.;
	float wall = 1.;
	float edge = 1.;
	vec3 shade = vec3(1.);

	if (kind < .5) {
		// The low sheet follows the floor. Do not move individual clipped
		// vertices to the near plane: that would stretch triangles across it.
		life = clamp((t - .035) / .313, 0., 1.);
		float q = 1. - life;
		float radius = mix(.12, min(6., burst.y), 1. - q * q * q);
		float width = (.045 + q * .16) * k;
		point = aim * max(0., radius + UV.y * width);
		point.y = -pulse.y + .069 + .10 * life + .034 * sin(rise * TAU * 7.);
		wall = radius + UV.y * width;
		shade = mix(vec3(.92, .55, .26), vec3(.47, .53, .54), life);
		alpha = smoothstep(.035, .055, t) * (1. - smoothstep(.12, 1., life)) * .84;
		if (pulse.y < 0.) alpha = 0.;
	} else if (kind < 1.5) {
		// Fast contraction leaves the brighter rim on the expanding lobes.
		life = smoothstep(.014, .047, t);
		size = vec2(.41, .35) * k * (1. - .71 * life);
		spin = (burst.z - .5) * .54;
		shade = mix(vec3(1.17, 1.09, .94), vec3(.99, .49, .19), life);
		alpha = (1. - life) * (.074 + .926 * strength);
	} else if (kind < 3.5) {
		bool hot = kind < 2.5;
		float delay = hot ? .016 + .017 * seed : .085 + .047 * seed;
		float duration = hot ? .24 + .105 * rise : 1.06 + .29 * rise;
		#ifdef CINDER_SOFT
			// Only the larger meshes get the later, thinner second roll.
			if (!hot && rise < .42) {
				delay += .111;
				duration *= .78;
			}
		#endif
		float age = max(0., t - delay);
		life = clamp(age / duration, 0., 1.);
		float pressure = 1. - exp(-age * (hot ? 13.2 : 6.8));
		// A slower central crown fills the space behind the low, fast
		// lobes. The cap rolls outwards only after the skirt has spread.
		float crown = smoothstep(.46, .90, rise);
		float radius = (.105 + pressure * (.32 + roll * .76)) * k;
		radius *= 1. - crown * (hot ? .71 : .41) * (1. - life);
		float curl = life * (1. - life);
		point = aim * radius;
		point.xz += vec2(-aim.z, aim.x) * curl * (seed - .5) * 2.7;
		point.y = hot ? pressure * (.22 + .78 * rise) + .60 * life
				: .17 + rise * .38 + (1. - exp(-age * 2.3)) * 1.18 + life * .8;
		float width = (.38 + pressure * (.48 + .37 * seed)) * k * (.79 + .31 * rise);
		width *= mix(.65, 1., clearance);
		size = hot ? vec2(.54 + .26 * curl + .08 * crown, .57 + .16 * roll + .16 * crown - life * .22)
				: vec2(.56 + .33 * curl - .2 * life, .52 + .083 * life);
		#ifdef CINDER_SOFT
			// More overlapping rolls on the larger meshes.
			size *= vec2(.93, .99);
		#endif
		size *= width;
		wall = sector(atan(point.z, point.x) / TAU) - length(point.xz);
		aim.y = hot ? rise * 1.05 + age : 1.46 + life;
		spin = (seed - .5) * (life * 3.55 + curl * 4.95);
		heat = hot ? 1. - smoothstep(.051, .213, age)
				: .32 * (1. - smoothstep(.13, .25, t));
		shade = mix(vec3(.155, .127, .128), vec3(.38, .405, .438), rise);
		alpha = smoothstep(0., hot ? .022 : .064, age);
		alpha *= 1. - smoothstep(hot ? .21 : .33, 1., life);
		alpha *= hot ? (.38 + .58 * strength) * (1. - .49 * smoothstep(.084, .14, t))
				: mix(.62, .24, smoothstep(.16, .45, t));
		// During a simultaneous plate break let the rolls open after the
		// initial flash. The floor wave and individual sparks stay intact.
		float relief = (1. - halo) * smoothstep(.09, .14, t) * (1. - smoothstep(.155, .25, t));
		alpha *= 1. - relief * (hot ? .80 : .42);
		// Clear the lower fold first with the per-vertex colour.
		edge = mix(1., .56 + .44 * UV.y, smoothstep(.142, .52, t));
		alpha *= smoothstep(-.016, .19, wall);
		alpha *= 1. - smoothstep(1.1, 1.49, t);
	} else {
		bool chip = kind < 4.5;
		bool coal = !chip && seed > .61;
		float age = max(0., t - .044 * seed);
		float drag = chip ? 1.2 : 2.1;
		if (coal) {
			// Buoyant embers separate from the fast spray. Keep their
			// long axis tangent to the lift as the outward drift slows.
			float duration = 1. + .49 * rise;
			life = clamp(age / duration, 0., 1.);
			float drift = exp(-age * drag);
			float lift = .42 + rise * 2.2;
			float curl = .24 + .83 * roll;
			point = aim * k * (.14 + (1. - drift) * (2.64 / drag));
			point.y = .22 + life * (lift + curl * (1. - life));
			aim.xz *= k * 2.64 * drift;
			aim.y = (lift + curl * (1. - 2. * life)) / duration;
			size = vec2(.014, .021) * (1. - .5 * life);
			shade = mix(vec3(1., .84, .47), vec3(.89, .18, .035), life);
			alpha = smoothstep(.036, .092, t) * (1. - smoothstep(.49, 1., life));
		} else {
			life = clamp(age / ((chip ? .46 : .26) + rise * .23), 0., 1.);
			float speed = (chip ? 2.8 : 5.2) + (chip ? 2.5 : 5.3) * roll;
			float launch = (rise * 6.9 - 2.) * k;
			float drop = pulse.y < 0.0 ? -1.0 : max(0.0, pulse.y - 0.031);
			vec4 arc = deck_flight(drop, launch, age, chip);
			float y = arc.x;
			float vertical = arc.y;
			float slide = arc.z;
			float travel_time = arc.w;
			float drift = exp(-travel_time * drag);
			point = aim * k * (.18 + speed * (1. - drift) / drag);
			point.y = y;
			aim.xz *= speed * k * drift * slide;
			aim.y = vertical;
			float tumble = seed * TAU + (9.5 + roll * 12.) * travel_time;
			spin = chip ? tumble : 0.;
			size = chip ? vec2(.013 + .023 * abs(cos(tumble)), .065)
					: vec2(.010, .124 * (1. - life) * slide + .013);
			size *= k * (.57 + .81 * seed);
			heat = 1. - smoothstep(0., chip ? .19 : .42, age);
			shade = chip ? mix(vec3(.14, .112, .12), vec3(1., .42, .09), heat)
					: mix(vec3(1., .42, .09), vec3(1., .94, .63), heat);
			alpha = smoothstep(0., .013, age) * (1. - smoothstep(.43, 1., life));
			// Over a void, fade before leaving the shared mesh bounds.
			if (pulse.y < 0.) alpha *= smoothstep(-1.5, -1.28, y);
		}
		wall = sector(atan(point.z, point.x) / TAU) - length(point.xz);
		alpha *= smoothstep(-.013, .074, wall);
	}

	vec3 eye = (MODELVIEW_MATRIX * vec4(point, 1.)).xyz;
	inward = vec3(0.);
	alpha *= 1. - smoothstep(.74 * burst.w, burst.w, span);
	if (kind > .5) {
		alpha *= smoothstep(.19, .83, -eye.z);
		vec3 velocity = (MODELVIEW_MATRIX * vec4(aim, 0.)).xyz;
		vec2 direction = kind > 3.5 ? projected_flight(velocity, eye) : velocity.xy;
		vec2 axis = vec2(0., 1.);
		if (kind >= 1.5 && dot(direction, direction) > .0001) {
			axis = normalize(direction);
		}
		axis = twist(axis, spin);
		if (kind > 1.5 && kind < 3.5) {
			vec3 source = MODELVIEW_MATRIX[3].xyz - eye;
			source /= max(.1, length(source));
			inward = vec3(dot(source.xy, vec2(axis.y, -axis.x)), dot(source.xy, axis), source.z);
		}
		if (kind > 4.5 && seed > .61) {
			// Prevent subpixel dropout at reduced 3D resolution. Cap in
			// metres and leave dim or superseded plumes at native size.
			float pixel = 2. * max(0., -eye.z) / max(1., VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
			vec2 footprint = vec2(1.08, 1.72) * min(.028, pixel);
			float weight = strength * pulse.z * smoothstep(.09, .22, t);
			size = mix(size, max(size, footprint), weight);
		}
		float bound = max(0., -eye.z) * mix(.126, .29, clearance);
		size *= min(1., bound / max(.001, max(size.x, size.y)));
		alpha *= mix(.49, 1., clearance);
		vec2 corner = UV * size;
		eye.xy += axis * corner.y + vec2(axis.y, -axis.x) * corner.x;
	}
	alpha *= kind < 3.5 ? pulse.z : mix(.27, 1., pulse.z);
	VERTEX = alpha < .003 ? vec3(0., 0., -1.) : eye;
	COLOR = vec4(shade, alpha * edge);
	marks = vec4(kind, kind < .5 ? rise : life, heat, kind < .5 ? wall : seed);
}

void fragment() {
	float kind = marks.x;
	float heat = marks.z;
	float r2 = dot(UV, UV);
	float alpha = COLOR.a;
	vec3 pigment = COLOR.rgb;
	if (kind < .5) {
		float grain = texture(turbulence, vec2(marks.y * 7., UV.y * .27 + burst.x)).r;
		float track = abs(UV.y + .25 * (grain - .5));
		alpha *= (1. - smoothstep(.04, .74, track)) * smoothstep(.12, .69, grain);
		// Interpolating the open-air sentinel across a whole low-tier
		// segment would carry the wave through the far side of the pier.
		float gap = sector(marks.y + burst.z) - marks.w;
		alpha *= smoothstep(.0, .16, gap) * smoothstep(.19, .84, -VERTEX.z);
	} else if (kind < 1.5) {
		// A plated hit can hold the first exposure through the next draw.
		// Leave the centre white and give the paired flash a warmer edge.
		float relief = (1. - halo) * pulse.x;
		float streak = exp(-16. * abs(UV.y)) * (1. - UV.x * UV.x);
		float star = max(1. - smoothstep(.04, .64, r2 * (1. + .95 * relief)), streak);
		alpha *= star * mix(halo, 1., smoothstep(.12, .68, star));
		float core = max(1. - smoothstep(.028, .21, r2), streak);
		float white = mix(smoothstep(.28, .79, star), core, relief);
		pigment = mix(vec3(1., .39, .091), pigment, white);
	} else if (kind < 3.5) {
		// Keep the broad profile from the hand-baked cells. The reused
		// station steam breaks the small folds without a second smoke draw.
		vec2 roll = vec2(-UV.y, UV.x) * (1. - r2) * (marks.w - .5) * marks.y;
		vec2 drift = (UV + roll) * .38 + vec2(7.3 * marks.w, -.48 * marks.y);
		float grain = texture(turbulence, drift).r;
		vec2 q = UV + roll + vec2(.32, .23) * (grain - .5);
		vec4 cloud = flip(clamp(q, vec2(-1.), vec2(1.)), marks.y);
		// Approximate a rounded face with a short path to the bright
		// centre and a thicker, cooler outer shell. Local density folds
		// interrupt the light. All four channels share the atlas sample.
		float front = max(0., 1. - dot(q, q) * 1.55);
		float incidence = dot(vec3(q * 1.32, front), inward);
		float seam = smoothstep(.21, .71, .55 * grain + .45 * cloud.g);
		float exposed = smoothstep(-.57, .72, incidence + .46 * (seam - .5));
		float cavity = cloud.r * (.32 + .68 * seam);
		float fuel = heat * (.15 + .53 * exposed + .64 * cavity);
		vec3 soot = pigment * (.38 + .51 * seam + .37 * front);
		vec3 flame = mix(vec3(.57, .075, .016), vec3(1.12, .41, .045), exposed);
		pigment = mix(soot, flame, smoothstep(.07, .73, fuel));
		pigment += vec3(.56, .51, .32) * fuel * cavity * pulse.x * halo;
		pigment += vec3(.32, .17, .063) * cloud.b * (.21 + .79 * heat) * (.44 + exposed);
		alpha *= cloud.a * (.41 + .66 * smoothstep(.14, .5, grain));
	} else if (kind < 4.5) {
		vec2 bevel = vec2(UV.x + .24 * UV.y, UV.y - .28 * UV.x);
		float shape = max(abs(bevel.y), abs(bevel.x) + .56 * abs(UV.y - .23));
		alpha *= 1. - smoothstep(.65, .96, shape);
		pigment += vec3(.98, .82, .58) * step(.31, bevel.x) * (.45 + .55 * heat);
		pigment *= 1. - .38 * step(.23, bevel.y);
	} else {
		alpha *= 1. - smoothstep(.05, 1., r2);
		// Keep drifting coals round. Only quick sparks have a leading bead.
		float lead = marks.w > .61 ? 1. : smoothstep(-.91, .61, UV.y);
		pigment *= mix(vec3(.81, .46, .29), vec3(1.4), lead);
	}
	#ifdef CINDER_SOFT
		if (kind < .5 || (kind > 1.5 && kind < 3.5)) {
			float raw = textureLod(scene_depth, SCREEN_UV, 0.).x;
			#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
				vec3 ndc = vec3(SCREEN_UV, raw) * 2. - 1.;
			#else
				vec3 ndc = vec3(SCREEN_UV * 2. - 1., raw);
			#endif
			vec4 hit = INV_PROJECTION_MATRIX * vec4(ndc, 1.);
			float scene_z = -hit.z / max(hit.w, .00001);
			float particle_z = -VERTEX.z;
			float metres = kind < .5 ? min(.05, fade_width) : fade_width;
			alpha *= clamp((scene_z - particle_z) / max(.001, metres), 0., 1.);
		}
	#endif
	vec2 centre = (SCREEN_UV - .5) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.);
	float inner = smoothstep(.09, .15, length(centre));
	float reveal = smoothstep(.061, .14, burst.x);
	#ifndef CINDER_SOFT
		// Without scene depth the broader cap can hide a crossing actor.
		// Open only its sight line earlier, leaving the ring and sparks.
		if (kind > 1.5 && kind < 3.5) reveal = smoothstep(.045, .13, burst.x);
	#endif
	alpha *= mix(1., inner, reveal);
	ALBEDO = pigment * mix(.56, 1., pulse.x);
	ALPHA = clamp(alpha, 0., 1.);
}
