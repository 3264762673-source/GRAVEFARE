shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Water cools the fracture. A few salts dry against the outer splash.
uniform sampler2D convection : filter_linear_mipmap, repeat_enable;
uniform vec4 soot : source_color = vec4(0.057, 0.051, 0.055, 1.0);
uniform vec4 silt : source_color = vec4(0.34, 0.31, 0.27, 1.0);
uniform vec4 salt : source_color = vec4(0.58, 0.64, 0.65, 1.0);
// Negative time selects the original salt marks. The timed variant shares
// the very same shader and texture with the prewarmed ground residue.
uniform vec2 pulse_contact = vec2(-1.,0.);
uniform float halo : hint_range(0., 1.) = 1.;

varying vec2 bed;
varying float opacity;
varying float wall;
varying float metal;
varying float rise;
varying vec2 original;

void vertex() {
	float depth = -MODELVIEW_MATRIX[3].z;
	opacity = 1.0 - smoothstep(9.0, 16.0, depth);
	wall=INSTANCE_CUSTOM.g;
	metal=INSTANCE_CUSTOM.b;
	if(pulse_contact.x>=0.0 && wall<.5 && pulse_contact.x>.24) opacity=0.;
	if (opacity <= 0.0) {
		VERTEX = vec3(0.0);
	}
	// Keep the old footprint and salt pattern below the reflection.
	rise = 0.0;
	if (wall > .5 && opacity > 0. && pulse_contact.x >= 0. &&
			pulse_contact.x < .19 && pulse_contact.y > 0.) {
		rise = INSTANCE_CUSTOM.a;
		VERTEX.y += (VERTEX.y + .5) * rise;
	}
	original = vec2(UV.x, UV.y - (1.0 - UV.y) * rise);
	bed = original * 0.69 + vec2(0.87, 2.56) * INSTANCE_CUSTOM.r;
}

void fragment() {
	vec2 p = original * 2.0 - 1.0;
	float cell = texture(convection, bed).r;
	float fleck = texture(convection, bed.yx * 3.66 + 0.12 * cell).r;
	float edge = length(p) + (cell - 0.5) * 0.79 + (fleck - 0.5) * 0.39;
	float wet = 1.0 - smoothstep(0.23, 0.78, edge);
	float ridge = 1.0 - smoothstep(0.012, 0.075, abs(edge - 0.68));
	float crust = ridge * smoothstep(0.32, 0.67, fleck);
	float skirts = (1.0 - smoothstep(0.69, 1.0, dot(p, p))) * opacity;
	ALBEDO = mix(mix(soot.rgb, silt.rgb, fleck * edge), salt.rgb, crust);
	ALPHA = (wet * (0.67 - 0.3 * cell) + crust * 0.37) * skirts;
	if(pulse_contact.x>=0.){
		float t=pulse_contact.x;
		float lit=1.-smoothstep(.0,.19,t);
		float glow=(1.-smoothstep(.04,.95,edge))*lit*pulse_contact.y;
		float scorch=wall*(1.-smoothstep(1.13,1.49,t));
		vec3 bounce=mix(vec3(1.,.46,.17),vec3(1.,.92,.69),lit*lit);
		ALBEDO=mix(ALBEDO,bounce,lit * pulse_contact.y);
		ALPHA=ALPHA*scorch*(1.-lit)+glow*skirts*.64;
		// Broad amber spill on the pier's moulding. Leave its mortar
		// visible instead of printing the salt texture in the light.
		if (wall > .5) {
			float pool = exp2(-4.6 * dot(p, p)) * (.85 + .24 * cell);
			ALBEDO = mix(ALBEDO, vec3(1., .68, .31), lit * pulse_contact.y);
			ALPHA = ALPHA * (1. - lit) * .54 + .50 * skirts * lit * pool * pulse_contact.y * halo;
			if (rise > 0.) {
				// A grazing return above the plinth, dimmed with the same
				// fracture envelope as the light at the foot of the pier.
				vec2 bank = UV * 2. - 1.;
				float taper = (1. - smoothstep(.61, .86, abs(bank.x))) *
						(1. - smoothstep(.69, 1., abs(bank.y)));
				float wash = exp2(-4.2 * bank.x * bank.x - 2.3 * bank.y * bank.y);
				float warmth = taper * wash * (0.86 + .28 * cell) * opacity;
				ALPHA = max(ALPHA, .52 * warmth * lit * pulse_contact.y * halo * rise);
			}
		}
		if (metal > 0.) {
			float bevel = abs(p.y + .28 * p.x + (cell - .5) * .32);
			float line = 1. - smoothstep(.014, .46, bevel);
			ALBEDO = mix(vec3(1., .47, .09), vec3(1., .96, .76), line * lit);
			ALPHA = (.22 + .76 * line * halo) * skirts * lit * pulse_contact.y * metal;
		}
	}
}
