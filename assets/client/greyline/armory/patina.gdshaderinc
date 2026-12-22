// Colour is the original finish. UV2 stores the material family and edge
// contact. Both the wear projection and the enamel UV islands are attached
// to moving parts, so the slide carries its scratches with it.
uniform sampler2D mill_scale : filter_linear_mipmap, repeat_enable;
uniform sampler2D emblems : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wear_amount : hint_range(0., 1.) = .57;
uniform float heat : hint_range(0., 1.) = 0.;
uniform float display_glint : hint_range(0., 1.) = 0.;

float resolved_line(float phase) {
	float footprint = fwidth(phase);
	return cos(phase * 6.2831853) * (1. - smoothstep(.17, .48, footprint));
}

void ironworks(vec4 color, vec2 chart, vec2 area, vec3 p, vec3 eye,
		inout vec3 normal, out vec3 albedo, out float metallic,
		out float roughness, out float specular, out vec3 radiance) {
	float family = area.x;
	float contact = area.y;
	vec3 tint = color.rgb;
	bool brass = family > 1.5 && family < 2.5;
	bool painted = family > 2.5 && family < 3.5;
	bool wood = family > 3.5 && family < 4.5;
	bool hide = family > 4.5 && family < 5.5;
	bool lamp = family > 5.5 && family < 6.5;
	bool badge = family > 6.5 && family < 7.5;
	bool recess = family > 7.5;
	vec4 grit = texture(mill_scale, chart * vec2(3.2, 3.9));
	vec4 pits = texture(mill_scale, chart.yx * 1.37 + vec2(.37,.51));
	float scale = dot(grit.ra, vec2(.69,.31));
	float scatter = .50 * scale + .29 * pits.r + .21 * grit.g;
	float crack = smoothstep(.05,.39,grit.b) * smoothstep(.35,.67,pits.g);
	float risk = scatter + contact * .25 + crack * .28;
	float edge = .965 - .29 * wear_amount;
	float blur = .041 + .44 * fwidth(risk);
	float exposure = smoothstep(edge - blur, edge + blur, risk);
	float burnish = smoothstep(.72, .93, contact);
	float hairline = resolved_line(chart.y * 985. + 1.8 * pits.r);
	float grain = .84 + .19 * grit.a + .22 * (pits.g - .45) + .065 * hairline;
	float height = (grit.a - .5) * .000052 - crack * .000074;
	specular = .33;
	roughness = .47;
	metallic = 0.;
	albedo = tint * grain;
	if (badge) {
		albedo = texture(emblems, chart).rgb * .73;
		roughness = .52;
		height = 0.;
	} else if (wood) {
		float fibre = chart.y * 123. + 2.6 * pits.r + .18 * grit.g;
		float lines = resolved_line(fibre) * .14 + resolved_line(fibre*2.7) * .09;
		albedo *= .88 + .48 * (pits.r-.23) + lines;
		albedo += vec3(.16,.119,.054) * exposure;
		roughness = .38 + .22*scale;
		height += lines*.00011;
	} else if (hide) {
		float knurl = .5*resolved_line((chart.x+chart.y)*214.) + .5*resolved_line((chart.x-chart.y)*214.);
		albedo *= .72 + .43*grit.a + .18*knurl;
		albedo += vec3(.049,.037,.02)*exposure;
		roughness = .73 - .16*contact;
		height += knurl*.00010;
	} else if (lamp || recess) {
		albedo *= lamp ? .51 : .30;
		roughness = lamp ? .24 : .96;
		height = 0.;
	} else {
		// A paint chip exposes the same patch of bare steel in every channel.
		vec3 substrate = brass ? vec3(.97,.75,.43) : vec3(.66,.703,.728);
		float polish = .05 + burnish*.19;
		vec3 scuff = mix(tint, substrate, polish) * grain;
		vec3 oxide = brass ? vec3(.21,.32,.27) : vec3(.31,.166,.109);
		float grime = smoothstep(.54,.77,pits.r*.72+grit.g*.28) * (1.-.57*contact);
		scuff = mix(scuff, oxide, grime*.31);
		albedo = mix(scuff, substrate * (.75 + .25*scale), exposure*.86);
		metallic = mix(painted ? 0. : .79, 1., exposure);
		roughness = mix((painted ? .51 : .41) + .20*(scale-.44) + grime*.13, .29, exposure);
		height -= exposure * (painted ? .000117 : .000042);
	}
	// Surface gradient in view space, independent of the baked tangent seam.
	vec3 dx = dFdx(p);
	vec3 dy = dFdy(p);
	vec3 r = cross(dy,normal);
	vec3 s = cross(normal,dx);
	float det = dot(dx,r);
	vec3 slope = dFdx(height)*r + dFdy(height)*s;
	normal = normalize(normal - sign(det)*slope / max(1.e-10,abs(det)));
	float rim = 1. - clamp(dot(eye,normal), 0., 1.);
	vec3 reflected = reflect(-eye,normal);
	float window = smoothstep(.49,.84,reflected.y) + .33 * smoothstep(.78,.97,-reflected.y);
	float bounce = .104 + .068 * normal.y + .072*rim*rim;
	float strip = .18*window + .13*rim*rim;
	albedo *= color.a * (badge ? 1. : .84);
	radiance = albedo * (bounce + (badge ? .19 : .0) + (metallic + .13)*strip);
	radiance += metallic * vec3(.047,.057,.067) * (window+rim*rim*1.2);
	if (lamp) {
		radiance = tint * (.71 + .87*heat);
	}
	radiance += display_glint * (vec3(.24,.62,.67)*rim*rim + albedo*.26);
}
