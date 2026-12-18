shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never;

// The wet edge reveals the underlying substrate. No screen readback,
// extra viewport, wall clock or full-frame reflection pass is required.
uniform int kind = 6;
uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform vec4 motion = vec4(0.);
uniform vec2 force = vec2(0.);
varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	float coarse = texture(wear, at*0.73).r;
	float fine = texture(wear, at*vec2(1.82,3.34)).r;
	float depth = length(at/vec2(1.41,0.89)) + 0.24*(coarse-0.42);
	float wet = 1.0-smoothstep(0.59,0.86,depth+0.16*(fine-0.4));
	float lip = smoothstep(0.57,0.69,depth)*(1.0-smoothstep(0.69,0.75,depth));
	float wave = length(at-force) + 0.036*(fine-0.43)
		+ 0.017*sin(10.*at.x+motion.y)*cos(13.*at.y-2.5*motion.y);
	float crest = wave-motion.y*1.94;
	float width = fwidth(wave);
	float arc = motion.w*((1.0-smoothstep(0.004,0.029+width,abs(crest)))
		+0.63*(1.0-smoothstep(0.007,0.042+width,abs(crest+0.24)))
		+0.31*(1.0-smoothstep(0.007,0.056+width,abs(crest+0.43))));
	vec3 eye = (INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz;
	float rim = pow(1.0-clamp(abs(eye.y),0.,1.),3.);
	float band = pow(abs(sin(eye.x*7.83+eye.z*4.12+coarse*1.3+0.45*arc)),8.);
	float rail = 0.12*pow(abs(cos(eye.z*7.13+coarse*0.66)),9.);
	ALBEDO = vec3(0.032,0.078,0.102);
	METALLIC = 0.07;
	ROUGHNESS = 0.13+0.12*lip;
	EMISSION = (0.17+0.33*band)*coarse*vec3(0.38,0.69,0.99)
		+ vec3(0.85,0.51,0.17)*rail
		+ vec3(0.26,0.44,0.52)*(rim+arc+0.096*lip);
	ALPHA = wet*clamp(0.54+0.3*rim+0.5*arc,0.,0.94);
}
