shader_type spatial;
render_mode unshaded;
void fragment() {
	float facing = max(0.,dot(NORMAL,VIEW));
	float rib = .5+.5*cos(39.*UV.y);
	float focus = (.62+.38*rib)*(.38+.62*facing)*smoothstep(0.,.24,min(UV.y,1.-UV.y));
	ALBEDO = vec3(.58,.12,.018)+vec3(.73,.59,.15)*focus;
	EMISSION = vec3(1.5,.43,.075)*focus;
}
