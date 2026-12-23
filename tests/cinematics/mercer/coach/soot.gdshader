shader_type spatial;
// Scene-local adaptation of assets/client/greyline/fittings/clinker.gdshader.
// The original ashlar texture is the surface colour sampler.
render_mode unshaded, cull_back, depth_draw_opaque;

// Far bank of the coal tramway. Light stays fixed to the actual dawn in +X.
// All colour, rim light and haze are evaluated at the authored vertices.
uniform sampler2D surface_texture : filter_linear_mipmap, repeat_enable;
uniform vec3 sunward = vec3(.94, .32, -.06);
uniform float wake : hint_range(0.0, 1.25) = .74;

varying vec3 ash;
varying vec2 block_uv;
varying float stonework;

void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	vec3 n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	float coal = UV.x;
	vec2 side = abs(n.x) > abs(n.z) ? p.zy : p.xy;
	block_uv = mix(side, p.xz, step(.8, abs(n.y))) / vec2(7.8, 6.2);
	stonework = smoothstep(2.5, 3.0, coal) * (1.0 - smoothstep(4.0,4.5,coal));
	vec3 skin = vec3(.092,.104,.112);
	if (coal > 4.5) skin = vec3(.33,.25,.168);
	else if (coal > 3.5) skin = vec3(.308,.253,.198);
	else if (coal > 2.5) skin = vec3(.35,.176,.110);
	else if (coal > 1.5) skin = vec3(.137,.214,.224);
	else if (coal > .5) skin = vec3(.212,.151,.096);
	float face = max(0.0, dot(n, sunward));
	float lift = smoothstep(0.0, 17.0, p.y);
	vec3 fill = vec3(.76,.92,1.22) * (.89+.26*n.y);
	ash = skin * (fill + face*vec3(1.22,.83,.65)) * UV.y;
	ash += vec3(.020,.041,.061);
	if (coal > 6.5) ash = vec3(.205,.348,.456) * (.64+.32*face);
	else if (coal > 5.5) ash = mix(ash, vec3(1.0,.622,.249), wake);
	// Soot gathers below the sill, steam softens the exposed riverfront.
	float weather = 1.0 - lift;
	float depth = smoothstep(24., 118., length(p.xz - CAMERA_POSITION_WORLD.xz));
	ash *= .54 + .46 * smoothstep(.0, 4.8, p.y);
	ash = mix(ash, vec3(.367,.414,.470), .035+.136*depth+.07*weather);
}

void fragment() {
	float cut = texture(surface_texture, block_uv).g;
	float lime = clamp(.27 + 1.92 * cut, .54, 1.17);
	ALBEDO = ash * mix(1.0, lime, stonework);
}
