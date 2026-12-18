shader_type spatial;
// D-29 beam: a hard-edged energy bolt with scrolling ripples along its length and a fade from the
// muzzle end. Used by the pooled BeamTrace quads (unit box scaled to width x width x length).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color_edge : source_color = vec4(0.2, 0.9, 1.0, 1.0);
uniform vec4 color_core : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float alpha : hint_range(0.0, 1.0) = 1.0;
uniform float ripples = 18.0;
uniform float scroll = 0.0;
uniform float core_width : hint_range(0.0, 1.0) = 0.35;
uniform float pixels = 24.0;
uniform float field_strength = -1.0;

varying vec3 local_pos;
varying vec2 strip;

void vertex() {
	local_pos = VERTEX;
	strip=vec2(0.);
	if(field_strength>=0.){
		// Map only the side faces. The end caps stay invisible even
		// when the camera is aligned with the local trace.
		vec3 eye=-MODELVIEW_MATRIX[3].xyz;
		vec2 front=vec2(dot(eye,normalize(MODELVIEW_MATRIX[0].xyz)),
				dot(eye,normalize(MODELVIEW_MATRIX[1].xyz)));
		float weight=max(0.,dot(front,NORMAL.xy))/max(.001,length(front));
		strip=vec2(dot(VERTEX.xy,NORMAL.yx)*2.,weight*weight);
	}
}

void fragment() {
	// local_pos spans -0.5..0.5 on every axis of the unit box; z is the beam axis.
	float along = local_pos.z + 0.5;
	float radial = length(local_pos.xy) * 2.0;
	float q = floor(radial * pixels) / pixels;
	float wave = 0.5 + 0.5 * sin((along * ripples - scroll) * 6.2832);
	float core = 1.0 - smoothstep(core_width * 0.6, core_width, q);
	float body = 1.0 - smoothstep(0.55, 1.0, q);
	float pulse = mix(0.6, 1.0, wave);
	vec3 col = mix(color_edge.rgb * pulse, color_core.rgb, core);
	float a = (core + body * 0.55 * pulse) * alpha;
	ALBEDO = col * (1.2 + core * 1.4);
	ALPHA = clamp(a, 0.0, 1.0);
	if(field_strength>=0.){
		float line=1.-smoothstep(.04,.61,abs(strip.x));
		float ends=smoothstep(.015,.17,along)*(1.-smoothstep(.915,.999,along));
		vec2 aim=(SCREEN_UV-.5)*vec2(VIEWPORT_SIZE.x/VIEWPORT_SIZE.y,1.);
		float opening=smoothstep(.09,.16,length(aim));
		ALBEDO=mix(vec3(.46,.74,.81),vec3(1.,.88,.65),line);
		ALPHA=(.19+.81*line)*strip.y*ends*opening*alpha*field_strength*.68;
	}
}
