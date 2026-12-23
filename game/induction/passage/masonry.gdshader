shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/client/greyline/breakage/age.gdshaderinc"
#include "res://game/greyline/paving/scale.gdshaderinc"

// The old pump-room wash has lifted at the flood line. Collect soot under
// the vault, efflorescence at the drying edge and cold silt below the pipes.
uniform sampler2D surface_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D damp : filter_linear_mipmap, repeat_enable;
varying vec3 world;
varying vec2 wall;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	vec3 axis = abs(MODEL_NORMAL_MATRIX * NORMAL);
	wall = vec2(axis.x > axis.z ? world.z : world.x, world.y);
}

void fragment() {
	vec2 uv = wall * vec2(.66667,-.66667);
	vec2 plane = wall + vec2(.77 * world.x,0.);
	vec4 age = weather_at(plane);
	vec4 flake = texture(scale_map,plane * .85);
	vec3 clay = texture(surface_texture,uv).rgb;
	float rough = texture(grain,uv).r;
	float run = texture(damp,plane * vec2(.52,.065)).r;
	float level = world.y - 1.14 + .22 * (age.w-.5) + .19 * (run-.5) + .056 * (flake.a-.5);
	float tide = 1.-smoothstep(-.09,.075,level);
	float salt = 1.-smoothstep(.012,.127+fwidth(level),abs(level));
	float bleed = smoothstep(.47,.76,run + .19*(age.y-.35) + .13*(flake.g-.5));
	float crust = smoothstep(.53,.68,.42*age.x+.23*age.y+.25*flake.r+.10*flake.a+.4*age.z);
	float chip = smoothstep(.39,.54,.42*age.x+.21*age.w+.21*flake.r+.16*flake.a+.31*age.z);
	// Mortar and surviving brick retain their relief through the chalk.
	vec3 glaze = mix(vec3(.085,.165,.173),vec3(.322,.31,.254),smoothstep(1.81,1.85,world.y));
	vec3 body = clay * vec3(.39,.31,.27);
	body = mix(body, glaze * (.38 + clay.r + .28*flake.a), (1.-chip)*.84);
	body = mix(body,weeping_wall(body,age,world.y),.56);
	body = mix(body,vec3(.048,.072,.077)*(.6+rough),.51*tide);
	body *= 1. - .46*bleed - .27*smoothstep(2.75,3.62,world.y+.56*(age.y-.5));
	float chalk = max(salt*(.35+.62*age.x),crust*bleed*.54);
	body = mix(body,vec3(.42,.388,.302)*(.53+.69*flake.a),chalk);
	ALBEDO = body * (.64+.36*smoothstep(0.,.55,world.y));
	ROUGHNESS = clamp(.58+.30*rough+.16*chip-.29*bleed-.16*tide+.28*chalk,.32,.97);
	SPECULAR = .29;
	vec3 relief = pitted(VERTEX,NORMAL,.008*chalk-.005*chip-.012*age.z+.0006*flake.a);
	NORMAL = normalize(mix(NORMAL,relief,.43));
	NORMAL_MAP = texture(normal_map,uv).rgb;
	NORMAL_MAP_DEPTH = .6+.31*chip;
}
