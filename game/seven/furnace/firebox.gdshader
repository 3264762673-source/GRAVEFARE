shader_type spatial;
render_mode unshaded, fog_disabled;

// Only the director advances this clock. COLOR.a is either a glass circuit
// or metal roughness. No transparent pass or additional lights are required.
uniform float seconds = 0.0;
uniform vec4 dial = vec4(0.496, 0.585, 0.0, 1.0);
uniform vec2 returns = vec2(0.0);
varying vec3 model;
varying vec3 normal_w;
varying float side;

void vertex() {
	model = VERTEX;
	normal_w = MODEL_NORMAL_MATRIX * NORMAL;
	side = clamp(length(NORMAL.xy)*2.0, 0.0, 1.0);
}

float seed(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1037, 0.1149, 0.0967));
	q += dot(q.yzx, q.xyz + 29.17);
	return fract((q.x + q.z) * q.y);
}

float grain(vec2 p) {
	vec2 f = fract(p);
	vec2 cell = floor(p);
	f = f*f*(3.0-2.0*f);
	return mix(
		mix(seed(cell), seed(cell+vec2(1.0, 0.0)), f.x),
		mix(seed(cell+vec2(0.0, 1.0)), seed(cell+vec2(1.0)), f.x), f.y);
}

vec3 sight_glass(vec4 tint, float front, float ready) {
	float kind = tint.a;
	vec3 warning = vec3(1.0, 0.365, 0.075);
	vec3 water = vec3(0.32, 0.82, 0.965);
	if (kind > 0.136) {
		// The aisle markers wake only when both lines run clear.
		return mix(vec3(0.23, 0.156, 0.075), vec3(0.95, 0.91, 0.73), ready);
	}
	if (kind > 0.098) {
		// Recess the enamel below the turned lip. The oblique window casts
		// the moving needle slightly down and to the left in regulator space.
		vec2 uv = model.xy - dial.xy;
		float radius = length(uv);
		vec2 p = uv + vec2(.012, .017);
		float along = clamp(dot(p, dial.zw), -.056, .18);
		float penumbra = 1.0 - smoothstep(.002, .022, length(p - along*dial.zw));
		float recess = smoothstep(.149, .222, length(uv + vec2(-.008, .011)));
		float rule = 1.0 - smoothstep(.001, .004 + fwidth(radius), abs(radius-.149));
		float stain = .955 + .072*grain(uv*39.);
		vec3 face = tint.rgb * (.49 + .245*front + .062*sin(model.y*13.0));
		face *= stain * (1. - .55*recess) * (1. - .39*penumbra) * (1. - .24*rule);
		float pane = 1.0 - smoothstep(.012, .064, abs(uv.x + .43*uv.y + .119));
		return face + pane * vec3(.079,.102,.131) * smoothstep(-.12,.14,uv.y);
	}
	if (kind > 0.053) {
		float flare = smoothstep(-0.32, 0.81, sin(seconds * 5.1));
		return mix(warning * (0.53 + flare * 0.36), water, ready) * (0.54 + 0.45 * front);
	}
	float top = step(0.017, kind);
	float fill = mix(returns.x, returns.y, top);
	float phase = seconds * 7.0 + model.y * mix(15.0, -15.0, top);
	float pulse = smoothstep(0.3, 0.95, sin(phase)) * 0.34;
	return mix(warning, water, fill) * (0.42 + 0.56*front + pulse) + vec3(0.11*front*front);
}

void fragment() {
	vec3 n = normalize(normal_w);
	vec3 v = normalize(mat3(INV_VIEW_MATRIX) * VIEW);
	float stable = min(returns.x, returns.y);
	float front = clamp(dot(n, v), 0.0, 1.0);
	vec3 color;
	if (COLOR.a < 0.185) {
		color = sight_glass(COLOR, front, stable);
	} else {
		vec2 p = model.xy + model.z * vec2(0.66, -0.42);
		float tarnish = grain(p * vec2(13.0, 9.0));
		float marks = grain(p * vec2(51.0, 175.0));
		float scratch = smoothstep(0.79, 1.04, 0.72*tarnish + 0.45*marks);
		float edge = pow(1.0-front, 3.0);
		float gloss = clamp(1.10 - COLOR.a - 0.35*scratch, 0.0, 1.0);
		vec3 paint = mix(COLOR.rgb, vec3(0.45, 0.228, 0.128), scratch*0.45);
		vec3 sun = normalize(vec3(-0.92, 0.70, 0.42));
		vec3 sky = vec3(0.50, 0.75, 0.96);
		vec3 copper = vec3(0.99, 0.69, 0.39);
		vec3 furnace = mix(vec3(1.0, 0.355, 0.09), vec3(0.22, 0.69, 0.975), 0.5*(returns.x+returns.y));
		float key = max(dot(n, sun), 0.0);
		float top = max(0.0, n.y);
		vec3 fill = vec3(0.334, 0.351, 0.393) + key*copper*0.72 + top*sky*0.39;
		fill += furnace * (0.10 + 0.30*max(0.0, -n.y));
		vec3 refl = reflect(-v,n);
		// Tall windows reflected on the turned metal, interrupted by the
		// iron mullions and handrail. Reflections turn with the camera.
		float u = refl.x - 0.16*refl.y + 0.017*(marks-0.5);
		float h = refl.y - 0.08*refl.x;
		float window = smoothstep(-0.93, -0.73, u) * (1.0-smoothstep(-0.31,-0.26,u));
		float bar = abs(fract(u*6.0+0.22)-0.5);
		window *= (0.35+smoothstep(0.02, 0.13, bar)*0.65) * smoothstep(-0.62, 0.0, h);
		float glint = pow(max(0.0, dot(refl,sun)), 53.0);
		float strip = smoothstep(0.43,0.51,h) * (1.0-smoothstep(0.66,0.72,h));
		float crown = smoothstep(0.46, 0.52, u) * (1.0-smoothstep(0.53,0.61,u));
		vec3 spec = sky*(0.23*crown + 0.35*strip) + copper*(0.42*edge + 0.98*glint + 0.37*window*(0.07 + side*0.93));
		// Let the old iron sit below its polished edges. Both grooves and
		// ridges retain a faint return from the cold high windows.
		float metal = smoothstep(.18,.67,gloss);
		float grain_light = .62 + .34*tarnish + .10*marks;
		fill *= mix(vec3(.58,.71,.87), vec3(1.0), .19 + .81*top);
		spec += sky*(.042 + .12*edge)*metal;
		color = paint*fill*grain_light + spec*gloss*(0.83 + 0.33*marks);
	}
	float mist = smoothstep(4.1, 11.0, length(VERTEX));
	color = mix(color, vec3(0.28, 0.38, 0.44), 0.55*mist);
	ALBEDO = OUTPUT_IS_SRGB ? color : pow(max(color, vec3(0.0)), vec3(2.2));
}
