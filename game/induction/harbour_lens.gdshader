shader_type spatial;
render_mode diffuse_burley,specular_schlick_ggx;
void fragment() {
	float rim = smoothstep(.03,.19,min(UV.y,1.-UV.y));
	float groove = sin(UV.y*62.832);
	float facet = .5+.5*cos(UV.x*75.398);
	float facing = clamp(dot(NORMAL,VIEW),0.,1.);
	float mantle = exp(-abs(UV.y-.49)*4.5);
	float focus = rim*(.58+.18*groove+.23*facet)*(.42+.58*facing);
	ALBEDO = mix(vec3(.135,.071,.031),vec3(.89,.36,.04),rim);
	ROUGHNESS = .16+.14*facet;
	METALLIC = .12*(1.-rim);
	SPECULAR = .6;
	EMISSION = (vec3(1.78,.38,.024)+vec3(2.22,1.2,.33)*mantle)*focus;
}
