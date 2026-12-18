shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, fog_disabled;

uniform int profile : hint_enum("Claw", "Sweep", "Charge", "Swell", "Acid") = 0;
uniform float progress : hint_range(0., 1.) = 0.;
uniform vec4 rapid : source_color = vec4(.26, .79, 1., 1.);
uniform vec4 danger : source_color = vec4(1., .27, .085, 1.);
uniform vec4 acid : source_color = vec4(.67, .95, .19, 1.);

// Both mirrored stamps face outwards, the direction of the sidestep.
// The advancing white tip is a clock. The outline identifies the attack.
void fragment() {
	vec2 p = vec2((UV.x - .5) * .64, abs(UV.y - .5));
	float rise = smoothstep(0., 1., progress);
	float edge;
	float tooth = p.x + p.y * .50;
	float path = p.y;
	if (profile == 1) {
		// Long blade with short backswept barbs.
		float blade = max(abs(tooth-.152)-.067, p.y-.404);
		float prong = max(abs(tooth+.065)-.048, p.y-.235);
		edge = min(blade, prong);
	} else if (profile == 2) {
		// Parallel rails repeat the strip below the charge.
		edge = max(abs(abs(tooth-.063)-.118)-.062, p.y-.336);
	} else if (profile == 3) {
		// Twin crescents echo the expanding circle, visibly distinct from a lane.
		float arc = length(vec2(p.x+.307, p.y*.82));
		edge = max(abs(abs(arc-.422)-.085)-.059+.024*smoothstep(.19,.33,p.y), p.y-.336);
	} else if (profile == 4) {
		// Split the barb at the tip to frame the green drop.
		float barb = max(abs(tooth-.05)-.062, p.y-.347);
		float seed = abs(p.x-.167)+p.y*.83-.098;
		edge = min(max(barb,.117-p.y), seed);
	} else {
		edge = max(abs(tooth-.115)-.077, p.y-.39);
	}
	float aa = clamp(fwidth(edge)*.55, .007, .043);
	float ink = 1.-smoothstep(-aa,aa,edge);
	float core = 1.-smoothstep(-.028-aa,-.028+aa,edge);
	float seal = 1.-smoothstep(.027-aa,.027+aa,edge);
	float readout = smoothstep(.30,.397,path+rise*.397);
	float tip = 1.-smoothstep(.015,.081,abs(path-.363*(1.-rise)));
	vec3 base = profile==0 ? rapid.rgb : (profile==4 ? acid.rgb : danger.rgb);
	vec3 white = profile==0 ? vec3(.88,.968,1.) : vec3(1.,.947,.79);
	vec3 metal = base*(.90+.10*readout);
	metal = mix(metal,white,clamp((.58+.38*readout)*core+.57*tip,0.,1.));
	ALBEDO = mix(vec3(.013,.011,.018),metal,ink);
	ALPHA = seal * .976;
}
