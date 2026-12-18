shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;
uniform vec4 shade : source_color = vec4(1.0,0.5,0.1,0.8);
uniform float clock = 0.;
uniform float go = 0.;
uniform int kind = 0;

float hash(vec2 x) {
	vec3 a = fract(x.xyx*0.1031);
	a += dot(a,a.yzx + 33.33);
	return fract((a.x+a.y)*a.z);
}
float noise(vec2 x) {
	vec2 i=floor(x);
	vec2 f=fract(x);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment(){
	vec2 q=UV*2.-1.;
	float r=length(q);
	vec3 c=shade.rgb;
	float a=0.;
	if (kind == 3) {
		vec2 d=vec2(q.x*5.5+clock*.59,q.y*1.64+clock*.75);
		float n=.69*noise(d)+.31*noise(d*2.86+clock*.24);
		a=smoothstep(.19,.81,n)*(1.-smoothstep(.02,.99,r));
	} else {
		a=.048*exp(-abs(q.y)*63.)*(1.-abs(q.x)) + 1.27*exp(-r*6.2);
		if (kind==1) { a*=1.-go; }
		if (kind==2) { a*=go; }
	}
	ALBEDO=c;
	ALPHA=shade.a*a;
}
