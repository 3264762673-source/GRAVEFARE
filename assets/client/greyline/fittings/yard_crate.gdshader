shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The boards and iron straps share one opaque surface. The material index
// carries the case width so the joints line up in the four original sizes.
uniform sampler2D oak : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D pores : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D iron : filter_linear_mipmap, repeat_enable;
uniform sampler2D steel : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec4 finish;
varying vec3 wear;
varying vec2 board_uv;
varying vec2 scuff_uv;
varying vec2 distance_joint;

void vertex() {
	float coat = floor(UV.x);
	vec3 p = VERTEX * (1.2 / (1.0 + fract(UV.x) * 2.0));
	vec3 n = abs(NORMAL);
	float lot = fract(dot(MODEL_MATRIX[3].xz, vec2(0.357, 0.1927)));
	float wood = float(coat >= 8.0 && coat < 29.5);
	wear = vec3(clamp(UV.y, 0.0, 1.0), smoothstep(1.0, 1.16, UV.y), wood);
	scuff_uv = vec2(p.x + p.z * 0.814, p.y - p.z * 0.697) + vec2(lot, 0.67 * lot);
	float along = n.x > 0.75 ? p.z : p.x;
	float across = p.y;
	float pitch = 0.173;
	float index = coat - 10.0;
	float joint = 0.0;
	if (coat == 8.0) {
		along = p.y;
		across = (n.x > 0.75 ? p.z : p.x);
		across -= sign(across) * 0.475;
		index = 2.0;
	} else if (coat == 9.0) {
		joint = 1.0;
		if (n.y > 0.75) {
			across = -p.z;
			pitch = 0.177;
		}
	} else if (coat >= 20.0) {
		across = -p.z;
		pitch = 0.177;
		index = coat - 20.5;
	}
	distance_joint = vec2(joint, across / pitch + (n.y > 0.75 ? 0.5 : 0.0));
	// Follow one cut of the oak texture along each plank. Avoid a second
	// floorboard seam on the already modelled lip or face.
	float course = floor(fract(index * 0.271 + lot + 0.129 * NORMAL.x) * 24.0);
	float height = (across - (index - 2.0) * pitch) * 0.192;
	board_uv = vec2(along * 0.61 + course * 0.271, (course + 0.5) / 24.0 + height);
	if (joint > 0.5) {
		board_uv = vec2(along * 0.61 + lot, across * 0.234);
	}
	finish = vec4(0.037, 0.041, 0.05, 0.29);
	if (coat == 30.0) {
		finish = vec4(0.533, 0.063, 0.044, 0.13);
	} else if (wood > 0.5) {
		finish = vec4(0.658, 0.493, 0.381, 0.03);
		finish.rgb *= 0.93 + 0.165 * fract(course * 0.328);
	} else if (coat == 7.0) {
		finish = vec4(0.77, 0.596, 0.368, 0.16);
	} else if (coat == 6.0) {
		finish = vec4(0.22, 0.123, 0.085, 0.13);
	} else if (coat == 5.0) {
		finish = vec4(0.732, 0.482, 0.219, 0.78);
	} else if (coat == 4.0) {
		finish = vec4(0.389, 0.427, 0.477, 0.76);
	} else if (coat == 3.0) {
		finish = vec4(0.451, 0.266, 0.128, 0.72);
	} else if (coat == 2.0) {
		finish = vec4(0.073, 0.225, 0.219, 0.52);
	} else if (coat == 1.0) {
		finish = vec4(0.152, 0.176, 0.198, 0.71);
	}
}

void fragment() {
	vec3 wood = texture(oak, board_uv).rgb;
	// Centre the worn grain on the source oak's mid-tone. Preserve the
	// original stain in both sRGB and linear renderers.
	vec3 oak_mid = OUTPUT_IS_SRGB ? vec3(0.608, 0.478, 0.365) : vec3(0.328, 0.194, 0.11);
	wood = clamp(oak_mid + (wood - oak_mid) * 1.64, vec3(0.0), vec3(1.0));
	vec3 dirt = texture(iron, scuff_uv * 0.917).rgb;
	vec2 ridges = mix(texture(steel, scuff_uv * 1.44).rg, texture(pores, board_uv).rg, wear.z) * 2.0 - 1.0;
	float clarity = 1.0 - smoothstep(0.009, 0.048, length(fwidth(scuff_uv)));
	float rough = 0.51 + 0.16 * dirt.g - 0.243 * finish.a + 0.048 * wear.z;
	float bite = clamp((dirt.r - 0.257) * 1.2 + (dirt.g - 0.222) * 0.47, -0.25, 0.37);
	// Rolled steel has stamped seams. Keep them off the sawn timber.
	bite *= 1.0 - 0.88 * wear.z;
	float oxide = smoothstep(0.036, 0.153, dirt.r - dirt.b);
	float chip = smoothstep(0.159, 0.37, bite + wear.y * 0.172) * clarity;
	vec3 colour = finish.rgb * mix(vec3(1.0), wood, wear.z);
	colour = mix(colour, vec3(0.348, 0.178, 0.097), oxide * finish.a * 0.56);
	colour = mix(colour, vec3(0.574, 0.536, 0.48), chip * finish.a * 0.73);
	colour *= 1.0 + bite * (0.29 + 0.4 * clarity) + 0.24 * wear.y;
	float grain = 1.0 - smoothstep(0.065, 0.275, fwidth(distance_joint.y));
	float seam = smoothstep(0.412, 0.488, abs(fract(distance_joint.y + 0.5) - 0.5));
	colour *= 1.0 - seam * grain * distance_joint.x * 0.37;
	vec3 normal = normalize(NORMAL + (TANGENT * ridges.x + BINORMAL * ridges.y)
			* (0.194 + 0.932 * wear.z) * clarity);
	float slope = length(fwidth(normal));
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normal);
	float strip = 1.0 - smoothstep(0.035, 0.253, abs(ray.y - 0.14 * ray.x - 0.447));
	float bronze = 1.0 - smoothstep(0.033, 0.24, abs(ray.y - 0.19 * ray.z + 0.296));
	float rim = 1.0 - clamp(dot(normal, VIEW), 0.0, 1.0);
	vec3 glint = vec3(0.155, 0.223, 0.295) * strip + vec3(0.255, 0.148, 0.063) * bronze;
	glint += vec3(0.112, 0.146, 0.17) * rim * rim;
	glint *= (0.14 + 0.66 * clarity) * finish.a;
	vec3 ambient = mix(vec3(0.079, 0.055, 0.041), vec3(0.14, 0.187, 0.239),
			smoothstep(-0.69, 0.68, (mat3(INV_VIEW_MATRIX) * normal).y));
	// Warm return from the surrounding boards catches the lock plate,
	// seal and iron edges even in the unlit end of the mail shed.
	ambient += vec3(0.118, 0.098, 0.073) * (1.0 - wear.z) * (0.623 + 0.61 * finish.a);
	NORMAL = normal;
	ALBEDO = colour * wear.x;
	ROUGHNESS = clamp(rough + slope * 0.09 - bite * 0.14, 0.232, 0.86);
	METALLIC = finish.a;
	EMISSION = (glint + colour * (ambient + 0.118 * wear.y)) * wear.x;
}
