// The two glazed strips run above the old tracks at x=5 and 29.7 m.
// In coordinates sheared along the light direction the shafts are vertical.
vec2 roof_at(vec3 p) {
	return p.xz+vec2(.455,-.308)*(15.9-p.y);
}

float roof_strip(float x) {
	float t=(x-5.)/24.7+.5;
	return floor(t)+smoothstep(.398,.602,fract(t));
}

// Integrate the light across the camera-to-surface segment. Opaque
// surfaces end each ray, with no transparent mesh or depth prepass.
float suspended_dust(vec3 at,vec3 camera) {
	vec2 a=roof_at(at);
	vec2 b=roof_at(camera);
	float lo=min(a.x,b.x);
	float hi=max(a.x,b.x)+.01;
	float lit=clamp((roof_strip(hi)-roof_strip(lo))*3.08/(hi-lo),0.,1.);
	float height=smoothstep(.1,7.5,mix(at.y,camera.y,.37));
	float reach=length(camera-at);
	return lit*height*reach/(reach+8.);
}

// The flooded section rises from the actual sill (4.14 m) to the
// arch apex (6.60 m). Clamp the height to include vents and trim.
float water_front(float y,float variation,float progress) {
	float height=clamp((y-4.14)/2.46,0.,1.);
	return smoothstep(-.15,.15,progress*1.5-.25-height+.16*(variation-.5));
}

vec2 draught(vec2 point,float seconds) {
	return point*vec2(.65,.27)-vec2(0.,seconds*.18);
}
