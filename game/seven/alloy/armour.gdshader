shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://game/seven/alloy/coating.gdshaderinc"
#include "res://game/seven/alloy/room.gdshaderinc"

uniform int mask_source : hint_enum("Rolled cuff", "Vertex masks", "Joint") = 0;
uniform bool near_depth = true;
uniform vec4 indicator : source_color = vec4(0.366, 0.777, 0.836, 1.0);
uniform float indicator_power : hint_range(0.0, 1.0) = 0.18;
uniform float clasp : hint_range(0.0, 1.0) = 0.0;

varying vec4 room_light;
varying vec4 face_marks;
varying vec4 stock;
varying vec4 stroke;
varying vec3 fold_axis;
varying vec3 wrist;

// U is the original cuff sheet ID. The three wide plates, narrow ribs and
// two escutcheons have different rolled ends. Leave the recessed seams alone.
vec2 cuff_bounds(float sheet, float z) {
	vec2 ends = vec2(0.309, 0.336);
	if (sheet > 0.32) {
		ends = z > 0.22 ? vec2(0.233, 0.285) : vec2(0.097, 0.202);
	} else if (sheet > 0.26) {
		ends = vec2(0.202, 0.298);
	} else if (sheet > 0.22) {
		ends = vec2(0.046, 0.086);
	} else if (sheet > 0.18) {
		ends = vec2(0.079, 0.210);
	}
	return ends;
}

void vertex() {
	Z_CLIP_SCALE = near_depth ? 0.6 : 1.0;
	// Coordinates on the short wrist plate, in units of its rolled lip.
	wrist = vec3((VERTEX.xz + vec2(0.0145, 0.259)) * 50.0, VERTEX.y);
	room_light = alloy_sample((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	vec3 axis = mask_source == 0 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
	fold_axis = normalize((MODELVIEW_MATRIX * vec4(axis, 0.0)).xyz);
	if (mask_source == 0) {
		float sheet = UV.x;
		float seal = 1.0 - step(0.13, sheet);
		float channel = step(0.88, sheet);
		float copper = step(0.592, sheet) - step(0.615, sheet)
				+ step(0.637, sheet) - channel;
		float steel = step(0.48, sheet) - copper - channel;
		stock = vec4(steel, copper, seal, channel);
		float exposed = step(0.13, sheet) - step(0.48, sheet);
		// Hand-positioned scuffs on the outside ridge and the thumb side.
		// The coordinates stay on the rigid socket as the forearm turns.
		vec2 xy = VERTEX.xy;
		float rub = smoothstep(-0.043, 0.043, xy.y - 0.57 * xy.x);
		float breaks = sin(138.0 * xy.x + 93.0 * xy.y + 21.0 * UV.y);
		rub *= 0.72 + 0.28 * breaks;
		rub = max(rub, 1.0 - smoothstep(0.004, 0.021, abs(xy.x - 0.048)));
		float tarnish = 0.40 + 0.28 * sin(85.0 * xy.y + 8.0 * UV.y) - 0.18 * breaks;
		float occlusion = mix(0.98, 0.63 + 0.23 * smoothstep(0.04, 0.115, sheet), seal);
		face_marks = vec4(exposed, rub, tarnish, occlusion);
		stroke.xy = vec2(xy.x + xy.y * 0.63, VERTEX.z) * 7.0;
		stroke.zw = cuff_bounds(sheet, -VERTEX.z);
	} else if (mask_source == 1) {
		// Linear colour channels carry edge, wear, oxidation and visibility.
		// UV2.x assigns 0 paint, 1 steel, 2 copper, 3 rubber per casting.
		stock = vec4(1.0 - step(vec3(0.5), abs(UV2.xxx - vec3(1.0, 2.0, 3.0))), 0.0);
		face_marks = COLOR;
		stroke = vec4(UV, 0.0, 0.0);
	} else {
		stock = vec4(0.0, 0.0, 1.0, 0.0);
		face_marks = vec4(0.0, 0.0, 0.0, 0.81);
		stroke = vec4(UV, 0.0, 0.0);
	}
}

float inlay(float edge, float pixel) {
	return 1.0 - smoothstep(-pixel, pixel, edge);
}

// A shoulder number struck into dark enamel. Two brass jaws carry the
// signal towards the seal. The mark always turns with the wrist bone.
vec3 watch_face(vec2 p, float aa, inout AlloyFinish plate) {
	float r = length(p * vec2(1.12, 0.93));
	vec2 q = vec2(dot(p, vec2(1.02, -0.59)), dot(p, vec2(0.85, 0.73)));
	float cap = max(abs(q.x) - 0.39, abs(q.y + 0.41) - 0.13);
	float stem = max(abs(q.x + 0.44 * q.y - 0.06) - 0.14, abs(q.y - 0.06) - 0.47);
	float seven = inlay(min(cap, stem), aa);
	float disc = inlay(r - 1.02, aa);
	float rim = inlay(abs(r - 0.83) - 0.095, aa);
	vec2 jaw = abs(p) - vec2(1.58 - 0.33 * clasp, 0.0);
	float blade = max(abs(jaw.x - jaw.y * 0.42) - 0.13, jaw.y - 0.62);
	float rail = inlay(blade, aa);
	float channel = inlay(max(abs(abs(p.x) - 1.54) - 0.61, abs(p.y) - 0.76), aa);
	float cut = max(disc, channel * 0.92);
	float trim = max(rim, rail);
	vec3 brass = mix(alloy_copper.rgb, vec3(0.97, 0.74, 0.42), 0.64 - 0.28 * p.y);
	plate.base = mix(plate.base, alloy_seal.rgb, cut);
	plate.base = mix(plate.base, brass, trim);
	plate.base = mix(plate.base, vec3(0.94, 0.89, 0.68), seven);
	plate.metal = mix(plate.metal, 0.76 * trim, cut);
	plate.rough = mix(plate.rough, 0.54 - 0.21 * trim, cut);
	return brass * (0.18 * trim + clasp * (0.72 * rail + 0.26 * rim)) + vec3(0.32, 0.29, 0.20) * seven;
}

void fragment() {
	vec2 pixel = fwidth(stroke.xy);
	float near_detail = 1.0 - smoothstep(0.009, 0.052, max(pixel.x, pixel.y));
	float grain = sin(dot(stroke.xy, vec2(11.6, 6.2))) * sin(dot(stroke.xy, vec2(3.4, 16.4)));
	vec3 marks = face_marks.rgb;
	if (mask_source == 0) {
		// Long faces have vertices only on the rolled ends. Interpolating
		// the edge itself would turn the entire span into bare steel.
		vec2 ends = abs(stroke.zw + stroke.y / 7.0);
		float rolled = abs(min(ends.x, ends.y) - 0.004);
		marks.r *= (1.0 - smoothstep(0.001, 0.006, rolled)) * near_detail;
		// Vary the length of each exposed section along the rolled lip.
		// The plate centre keeps its clean enamel and unbroken shading.
		float intact = sin(dot(stroke.xy, vec2(33.0, 11.0)) + grain * 2.2);
		marks.g *= 1.0 - 0.74 * smoothstep(0.52, 0.92, intact);
	}
	AlloyFinish plate = alloy_finish(stock.rgb, marks, grain * near_detail);
	vec3 signal_return = vec3(0.0);
	if (mask_source == 0 && !alloy_gray && alloy_preview == 0) {
		vec2 pen = fwidth(wrist.xy);
		float aa = max(pen.x, pen.y) * 0.52;
		if (wrist.z > 0.055 && abs(wrist.x) < 2.35 && abs(wrist.y) < 1.25 && aa < 0.36) {
			signal_return = watch_face(wrist.xy, max(aa, 0.012), plate);
		}
	}
	float rough = max(plate.rough, 0.48 * (1.0 - near_detail));
	float occlusion = face_marks.a;
	// Soft joint folds retreat into the recess. No grain enters the albedo
	// or modifies the position of a highlight on a long enamel face.
	float fold = sin(stroke.y * 79.0) * stock.b * near_detail * finish_detail;
	occlusion = min(1.0, occlusion * (0.99 + 0.092 * fold));
	NORMAL = normalize(NORMAL + fold_axis * (0.068 * fold));
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 base = mix(plate.base, indicator.rgb * 0.33, stock.a);
	ALBEDO = base * occlusion;
	METALLIC = plate.metal;
	ROUGHNESS = rough;
	SPECULAR = mix(0.48, 0.23, stock.b);
	AO = occlusion;
	EMISSION = alloy_return(room_light, n, v, base, plate.metal, rough) * occlusion;
	EMISSION += indicator.rgb * (stock.a * indicator_power) + signal_return;
	if (alloy_preview != 0) {
		float mask = alloy_debug(alloy_preview, plate.chip, stock.a, stock.a, plate.metal, rough);
		if (alloy_preview == 6) { mask = marks.r; }
		if (alloy_preview == 7) { mask = marks.g; }
		if (alloy_preview == 8) { mask = room_light.w; }
		if (alloy_preview == 9) { mask = occlusion; }
		ALBEDO = vec3(0.0);
		METALLIC = 0.0;
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		EMISSION = vec3(mask);
	}
}
