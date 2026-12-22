// Packed, mipmapped mill scale. Marks are in metres on the receiving plane.
// Break up the fracture repeat with an independent, much larger wetting front.
uniform sampler2D scale_map : filter_linear_mipmap, repeat_enable;

vec4 weather_at(vec2 p) {
	vec4 cut = texture(scale_map, p * .19);
	vec4 patch = texture(scale_map, p * vec2(.067, .052) + .34);
	float rot = smoothstep(.29,.71,.44 * cut.r + .46 * patch.r + .10 * cut.a);
	float streak = smoothstep(.34,.76, .68 * cut.g + .32 * patch.g);
	float crack = cut.b * smoothstep(.21,.57,patch.r);
	return vec4(rot, streak, crack, cut.a);
}

// Preserve wet highlights where water can pool. Oxides and dry plaster
// catch light diffusely and cracks eat through the painted surface.
vec3 eroded_paving(vec3 stone, vec4 wear, float wet, float shelter) {
	float scour = mix(wear.y,wear.x,.68);
	float ash = smoothstep(.56,.92,scour + .22*shelter) * (1.-.74*wet);
	float charred = smoothstep(.53,.9,1.-scour);
	vec3 flake = mix(vec3(.275,.167,.105),vec3(.515,.414,.276),wear.w);
	vec3 face = mix(stone, flake, ash * .62);
	face *= (1. - charred * .51) * (.79 + .41 * wear.w);
	float chipped_lip = smoothstep(.04,.17,wear.z) * (1.-smoothstep(.17,.48,wear.z));
	return (face + vec3(.149,.117,.075) * chipped_lip) * (1.-.89*smoothstep(.16,.85,wear.z));
}

vec3 weeping_wall(vec3 brick, vec4 wear, float height) {
	float low = 1. - smoothstep(.22, 2.16, height + .42*(wear.w-.5));
	float blister = smoothstep(.58,.86,wear.x + .17*(wear.w-.5));
	float bleed = smoothstep(.42,.92,wear.y+.15*wear.x);
	vec3 lime = vec3(.52,.44,.335) * (.5 + .73*wear.w);
	vec3 wall = mix(brick, lime, .54 * blister);
	wall *= mix(vec3(1.), vec3(.65,.41,.24), bleed * (.43 + .54*wear.x));
	wall *= .77 + .36*wear.w;
	wall *= 1.-.46*low-.17*(1.-wear.x);
	return wall * (1.-.87*smoothstep(.18,.81,wear.z));
}
