shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float age = 0.;

float grain(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx) * vec3(0.1031,0.1030,0.0973));
	p += dot(p,p.yzx + 33.33);
	return fract((p.x + p.y)*p.z);
}

float fog(vec2 uv) {
	vec2 p = floor(uv);
	vec2 f = smoothstep(0.,1.,fract(uv));
	return mix(mix(grain(p),grain(p+vec2(1.,0.)),f.x),
			mix(grain(p+vec2(0.,1.)),grain(p+vec2(1.,1.)),f.x),f.y);
}

void vertex() {
	vec4 at = MODELVIEW_MATRIX*vec4(0.,0.,0.,1.);
	at.xy += VERTEX.xy*vec2(0.52+0.43*age,0.44+0.61*age)+vec2(-0.11*age,0.34*age);
	POSITION = PROJECTION_MATRIX*at;
}

void fragment(){
	vec2 flow = UV+vec2(0.07,0.57)*age;
	float puff = 0.65*fog(flow*5.)+0.35*fog(flow*13.+0.94*age);
	vec2 d = UV-vec2(0.47,0.39);
	float head = length(d+0.23*(puff-0.5))-0.26;
	float inlet = length((d-vec2(0.07,0.26))*vec2(2.15,0.69))-0.15+0.11*(puff-0.5);
	float body = min(head, inlet);
	float edge = 1.-smoothstep(0.42,0.50,max(abs(UV.x-0.5),abs(UV.y-0.5)));
	ALBEDO = mix(vec3(0.34,0.49,0.58),vec3(0.89,0.97,1.0),puff);
	ALPHA = edge*0.68*(1.-smoothstep(-0.16,0.11,body))*smoothstep(0.,0.11,age)*(1.-smoothstep(0.24,1.3,age));
}
