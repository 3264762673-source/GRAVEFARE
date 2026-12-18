shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
uniform float clock = 0.;
uniform float go = 0.;
uniform float nose = 0.;
uniform float signal_x = 2.6;
varying vec3 p;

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
	p=VERTEX;
}
void fragment() {
	vec2 a = p.xz;
	vec2 q = vec2(a.x - 1.48, a.y - nose);
	float waves = .56*noise(a*vec2(3.6,8.) + vec2(clock*.97,-clock*.75));
	waves += .44*noise(a*vec2(5.,15.) - vec2(clock*0.62, clock*1.3));
	float r = length(vec2(a.x - 1.28, a.y - nose+1.02));
	float wake = exp(-max(0.,abs(a.x)-1.46)*1.82)*exp(-max(0.,abs(a.y-nose+8.)-8.));
	float ripples = sin(r*29.-clock*6.1-5.*waves)*wake;
	float foam = smoothstep(.57,.775, waves + ripples*.116 + go*.06*wake);
	float glint = smoothstep(.64,.92,waves+ripples*.25);
	float front = exp(-abs(q.x)*2.69)*exp(-abs(q.y-1.6)*.366);
	float warning = exp(-abs(a.x-signal_x)*2.7)*exp(-abs(a.y-1.47)*.37);
	vec3 amber = vec3(1.,.56,.17);
	vec3 red = mix(vec3(1.,.085,.036),vec3(.04,.91,1.),go);
	vec3 spill = front*amber + warning*red;
	vec3 c = vec3(.052,.118,.162) + .19*foam*vec3(.28,.69,.93) + spill*(.23 + .55*foam);
	ALBEDO = c + glint*vec3(.206,.306,.36);
	ALPHA = clamp(.48 + .24*foam + .09*wake + .10*ripples,.25,.88);
}
