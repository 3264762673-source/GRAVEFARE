shader_type spatial;
render_mode unshaded,depth_draw_never,cull_disabled,fog_disabled;

// Backlit droplets on the coach glass. The handkerchief-wiped patch is in
// pane space, so the skyline and its reflection drift independently of it.
uniform float clock;
uniform sampler2D surface_texture : filter_linear_mipmap,repeat_enable;
varying vec3 p;

float hash(vec2 t) {
	vec3 p3=fract(t.xyx*.1031);
	p3+=dot(p3,p3.yzx+33.33);
	return fract((p3.x+p3.y)*p3.z);
}
vec3 drops(vec2 coord,float damp){
	vec2 cell=floor(coord);
	float seed=hash(cell);
	vec2 q=fract(coord)-.5;
	q.x+=.61*(fract(seed*3.346)-.5);
	q.y+=.58*(fract(seed*14.772)-.5);
	float r=.041+.084*fract(seed*14.544);
	q.x+=.12*q.y*fract(seed*8.86);
	q.y*=.68+.32*seed;
	float d=length(q);
	float soft=clamp(fwidth(d)*.76,.015,.061);
	float m=1.-smoothstep(r-soft,r+soft,d);
	float rim=m*smoothstep(r-2.*soft,r,d);
	float spec=m*(1.-smoothstep(0.,.041,length(q+r*vec2(.38,-.46))));
	float show=smoothstep(seed-.066,seed+.09,damp);
	return vec3(m,rim,spec)*show;
}
void vertex(){
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment(){
	vec2 uv=p.xy;
	vec3 v=normalize(p-CAMERA_POSITION_WORLD);
	float veil=texture(surface_texture,uv*vec2(2.7,1.95)).r;
	float wipe=smoothstep(.08,.35,length((uv-vec2(-.13,1.202))*vec2(1.,1.46)));
	float wetness=(.13+.87*wipe)*smoothstep(.285,.756,veil);
	vec3 fine=drops(uv*47.,wetness*.72);
	vec3 large=drops(uv*21.1,wetness*.47);
	// Long rivulets gather tiny beads. The crest travels downwards only.
	vec2 stripe=uv*vec2(8.1,3.7);
	float lane=floor(stripe.x);
	float seed=hash(vec2(lane,3.));
	float row=fract(stripe.y+seed*13.32+clock*(.17+.31*seed));
	float x=fract(stripe.x)-.155-.64*seed+.047*sin(uv.y*39.+27.*seed)+(.5-veil)*.093;
	float run=exp(-84.*abs(x))*smoothstep(.0,.046,row)*(1.-smoothstep(.03,.91,row));
	float tail=smoothstep(.08,.685,seed)*(.15+.85*wipe);
	float bead=1.-smoothstep(.027,.064,length(vec2(x,row*1.14-.062)));
	vec3 wet=fine*.56+large*.75+vec3(bead,run*.42,.62*run)*tail;
	float fog=pow(abs(v.x),4.)*.077;
	float rim=pow(clamp(dot(v,normalize(vec3(.304,.127,-1.))),0.,1.),60.);
	float lamp=1.-smoothstep(.0,.033,abs(1.34-p.y-v.y*.373));
	vec3 col=vec3(.032,.059,.086)+vec3(.28,.39,.43)*wet.y+wet.z*vec3(.65,.75,.78);
	col+=vec3(.095,.25,.34)*run*tail+rim*vec3(.32,.045,.008);
	col+=lamp*vec3(.51,.248,.075);
	ALBEDO=col;
	ALPHA=clamp(.38+fog+wetness*.046+run*.21*tail+wet.x*.39+wet.y*.26+wet.z*.66+rim*.11+lamp*.064,0.,.80);
}
