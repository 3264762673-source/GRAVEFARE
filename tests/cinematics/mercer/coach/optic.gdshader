shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled;
uniform sampler2D screen : hint_screen_texture,filter_linear,repeat_disable;
uniform sampler2D depth_map : hint_depth_texture,filter_nearest,repeat_disable;
uniform float focus = 2.1;
uniform float aperture = 2.8;
uniform float mm = .055;
void vertex() { POSITION=vec4(VERTEX.xy,1.,1.); }
void fragment() {
	vec2 uv=SCREEN_UV;
	float z=texture(depth_map,uv).r;
	vec4 point=INV_PROJECTION_MATRIX*vec4(uv*2.-1.,z*2.-1.,1.);
	float distance_m=max(.1,-point.z/point.w);
	float blur=.5*mm*mm*abs(focus-distance_m)/(.036*aperture*distance_m*max(focus-mm,.1));
	vec2 r=vec2(1.,VIEWPORT_SIZE.x/VIEWPORT_SIZE.y)*min(.006,blur);
	vec3 total=texture(screen,uv).rgb;
	for(int i=0;i<18;i++){
		float theta=float(i)*2.39996;
		vec2 q=vec2(cos(theta),sin(theta))*sqrt((float(i)+.5)/18.);
		total+=texture(screen,uv+r*q).rgb;
	}
	ALBEDO=total/19.;
	ALPHA=1.;
}
