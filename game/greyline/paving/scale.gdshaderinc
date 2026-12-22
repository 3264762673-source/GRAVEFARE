// Surface-gradient bump in view space. Castings without tangents retain
// flat facet normals. Bound the slope on thin faces and fade below a pixel.
vec3 pitted(vec3 p, vec3 n, float height) {
	vec3 x = dFdx(p);
	vec3 y = dFdy(p);
	vec3 a = cross(y, n);
	vec3 b = cross(n, x);
	float det = dot(x, a);
	vec3 slope = (a * dFdx(height) + b * dFdy(height)) * sign(det);
	float footprint = max(dot(x,x), dot(y,y));
	float gain = 1.0 - smoothstep(0.0006, 0.004, footprint);
	return normalize(n - slope * gain / max(max(abs(det), 0.0000001), 4.0 * length(slope)));
}
