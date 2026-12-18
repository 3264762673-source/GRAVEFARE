shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

// Same plane, same limiting distances and uniforms as the campaign warning.
// The outside edge stays fixed. Only the inner gate and pressure trace advance.
uniform vec4 color : source_color = vec4(1.0, 0.22, 0.05, 1.0);
uniform int shape_id = 0;
uniform float half_angle = 1.047;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float world_size = 4.0;
uniform vec2 chevron_tiles = vec2(2.0, 3.0);

void fragment() {
	vec2 q = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float inset;
	float phase;
	float divisions;
	float travel;
	float stamp;
	float gate;
	if (shape_id == 1) {
		// The line's Y tile count carries its length-to-width ratio.
		float aspect = max(1.0, chevron_tiles.y);
		inset = min(1.0 - abs(q.x), (1.0 - abs(q.y)) * aspect);
		divisions = (q.y + 1.0) * aspect * 2.0;
		phase = (q.y + 1.0) * 0.5;
		travel = (phase - progress) * 2.0 * aspect + 0.32 * abs(q.x);
		// Repeated directional wedges make a long lane read even when the
		// moving front has already passed underneath the first-person arms.
		float chevron = divisions * .375 + abs(q.x)*.34 - .22*progress;
		stamp = abs(fract(chevron)-.5) - .043;
		gate = smoothstep(.022,.076,phase)*(1.0-smoothstep(.51,.60,abs(q.x)));
	} else {
		phase = length(q);
		float angle = atan(abs(q.x), q.y + 0.00001);
		inset = 1.0 - phase;
		if (shape_id == 0) {
			inset = min(inset, (half_angle - angle) * phase);
		}
		divisions = angle * (24.0 / PI);
		travel = phase - progress;
		// Separate teeth along the sweep and outward points on the blast ring.
		float tooth = abs(fract(divisions*.25+.5)-.5);
		stamp = abs(phase - .856 + tooth*.268) - .014;
		gate = (1.0-smoothstep(.24,.32,tooth))*smoothstep(.034,.088,inset);
	}
	float pixel = clamp(fwidth(inset), 0.0001, 0.055);
	float tick_aa = clamp(fwidth(divisions), 0.001, 0.35);
	float trace_aa = clamp(fwidth(travel), 0.001, 0.055);
	float stamp_aa = clamp(fwidth(stamp)*.6,.0004,.060);
	if (inset < 0.0) {
		discard;
	}
	float metre = 2.0 / max(world_size, 0.5);
	float width = max(0.042 * metre, 1.2 * pixel);
	float rim = 1.0 - smoothstep(width - pixel, width + pixel, inset);
	float backing = 1.0-smoothstep(width+pixel,width*1.58+pixel,inset);
	float tick_x = abs(fract(divisions + 0.5) - 0.5);
	float major = 1.0 - step(0.12, abs(fract(divisions * 0.25 + 0.5) - 0.5));
	float ticks = 1.0 - smoothstep(0.045, 0.085 + tick_aa, tick_x);
	ticks *= 1.0 - smoothstep(0.25, 0.35, tick_aa);
	ticks *= 1.0 - smoothstep(0.12, 0.15, inset / metre - 0.09 * major);
	float trace = 1.0 - smoothstep(0.018 * metre, 0.041 * metre + trace_aa, abs(travel));
	if (shape_id != 1) {
		float sections = smoothstep(0.05, 0.14, abs(fract(divisions * 0.25) - 0.5));
		trace *= mix(0.25, 1.0, sections) * smoothstep(0.08, 0.32, phase);
		ticks *= smoothstep(.3,.76,phase);
	}
	float stamp_ink = (1.-smoothstep(-stamp_aa,stamp_aa,stamp))*gate;
	float front = 1.-smoothstep(.02,.24,abs(phase-progress));
	float flash = smoothstep(0.80, 0.98, progress);
	float ink = max(max(rim * 0.92,ticks * 0.72), stamp_ink*(.35+.39*front+.12*flash));
	float fill = 0.048 + 0.052 * step(phase, progress) + 0.018 * pulse;
	float light = max(trace*.76,max(ink*(.17+.52*flash),stamp_ink*front*.83));
	vec3 paint = mix(color.rgb, vec3(1.,.815,.468), light);
	float edge = (1.-max(rim,ticks))*backing;
	ALBEDO = mix(paint,vec3(.094,.029,.02),edge);
	ALPHA = max(max(ink,trace*(.72+.17*flash)),max(fill,edge*.68))*color.a;
}
