shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The painted workroom lies behind the lead lights. The glazing, rain and
// cast iron occupy the wall plane; the room and its lamps sit deeper.
uniform sampler2D room : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D scuff : filter_linear_mipmap, repeat_enable;
uniform float recess_m : hint_range(0.0, 3.0, 0.01) = 1.16;
uniform float occupied : hint_range(0.0, 1.5, 0.01) = 0.75;
uniform vec3 reflection : source_color = vec3(0.115, 0.22, 0.258);
varying vec3 to_eye;
varying vec2 local;
varying float compartment;

void vertex() {
	vec4 p = MODELVIEW_MATRIX * vec4(VERTEX,1.0);
	to_eye = transpose(mat3(MODELVIEW_MATRIX)) * -p.xyz;
	local = VERTEX.xy;
	compartment = UV.x;
}

void fragment() {
	// Tempered diffusion limits the excursion of a near-tangential ray.
	vec2 slope = to_eye.xy / max(to_eye.z, 0.66);
	slope *= inversesqrt(1.0 + dot(slope, slope) * 0.52);
	vec2 projected = local - slope * recess_m;
	vec2 read = vec2(0.52 + projected.x * 0.089, 0.895 - projected.y * 0.135);
	read.x = 1.0 - abs(fract(read.x * 0.5) * 2.0 - 1.0);
	vec3 smut = texture(scuff, local * vec2(0.64, 0.375)).rgb;
	float streak = texture(scuff, local * vec2(4.09, 0.174)).g;
	float frost = clamp(0.18 + (smut.g - 0.23) * 0.77 + 0.41 * (streak - 0.31), 0.0, 0.66);
	vec3 inner = texture(room, read + (smut.rg - vec2(0.32)) * 0.0035).rgb;
	// A closed shutter casts a shadow across alternate sorting desks.
	float bay = abs(local.x - (compartment - 2.0) * 6.0);
	float mullion = 1.0 - 0.36 * smoothstep(1.66, 2.25, bay);
	float sill = smoothstep(0.85, 1.41, local.y);
	float incidence = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - incidence, 3.0);
	float shutter = 0.65 + 0.35 * abs(sin(compartment * 1.73));
	float shaft = pow(max(0.0, 1.0 - abs(slope.x * 0.913 - slope.y - 0.11)), 21.0);
	float power = 0.992 + 0.008 * sin(TIME * 7.1 + compartment * 21.73);
	vec3 lit = inner * (1.0 - frost) * shutter * power * (0.56 + 0.44 * sill);
	lit *= mix(vec3(0.68,0.87,1.0),vec3(0.96,1.0,0.98),smoothstep(0.0,0.81,inner.r));
	ALBEDO = reflection * (smut.g * 0.32 + 0.12);
	EMISSION = (occupied * lit * (1.0 - fresnel) * mullion
			+ reflection * (0.147 + 0.36 * frost + 0.25 * fresnel + 0.139 * shaft));
	ROUGHNESS = 0.18 + frost * 0.6;
	METALLIC = 0.38;
}
