shader_type spatial;
// D54 cell 0 is keyed pink. Its green channel isolates the incandescent
// flecks. Position the optical centre of that cell on the actual strike.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float intensity = 1.0;
uniform float spin = 0.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float width = length(MODEL_MATRIX[0].xyz);
	vec2 p = VERTEX.xy + vec2(-0.070, 0.087);
	p = mat2(vec2(cos(spin),sin(spin)),vec2(-sin(spin),cos(spin))) * p;
	vec3 offset = INV_VIEW_MATRIX[0].xyz * p.x + INV_VIEW_MATRIX[1].xyz * p.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(origin + offset * width, 1.0);
}

void fragment() {
	vec4 spark = texture(atlas, 0.5 * clamp(UV, vec2(0.002), vec2(0.998)));
	ALBEDO = tint.rgb * intensity * sqrt(spark.g);
	ALPHA = spark.a * tint.a;
}
