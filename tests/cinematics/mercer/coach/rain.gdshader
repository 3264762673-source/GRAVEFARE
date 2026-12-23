shader_type spatial;
render_mode unshaded,depth_draw_never,cull_disabled,fog_disabled;

// Backlit droplets on the coach glass. The handkerchief-wiped patch is in
// pane space, so the skyline and its reflection drift independently of it.
uniform float clock;
uniform vec2 shards[18];
uniform bool dry_pass;
uniform bool proof;
uniform bool outside;
uniform float silver = 1.;
uniform sampler2D reflection : filter_linear,repeat_disable;

float cut_edge(vec2 uv) {
    if (uv.x>-.825 || uv.y>1.88) return .76;
    float edge=.76;
    bool outboard=true;
    for (int i=0; i<18; i++) {
        vec2 a=uv-shards[i], b=shards[(i+1)%18]-shards[i];
        vec2 d=a-b*clamp(dot(a,b)/dot(b,b),0.,1.);
        edge=min(edge,length(d));
        if ((a.y>0.)!=(a.y-b.y>0.) && a.x<b.x*a.y/b.y) outboard=!outboard;
    }
    return outboard ? edge : -edge;
}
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
    float jag=cut_edge(uv);
    if (jag<0.) discard;
    float gleam=1.-smoothstep(.0002,.0046,jag);
    float fault=0.;
    for (int n=0; n<6; n++) {
        vec2 at=shards[n*3+1];
        vec2 q=uv-at;
        vec2 dir=normalize(at-vec2(-1.61,1.31));
        float lengthwise=dot(q,dir);
        float wobble=abs(dot(q,vec2(-dir.y,dir.x))+.011*sin(lengthwise*58.));
        fault=max(fault,(1.-smoothstep(.0001,.0019,wobble))*smoothstep(.0,.02,lengthwise)*(1.-smoothstep(.13,.23,lengthwise)));
    }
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
	float veil_in=(!outside ? .147*smoothstep(-.934,-.561,uv.x) : 0.);
	float fog=pow(abs(v.x),4.)*.077;
	float rim=pow(clamp(dot(v,normalize(vec3(.304,.127,-1.))),0.,1.),60.);
	float lamp=.42-.42*smoothstep(.0,.033,abs(1.34-p.y-v.y*.373));
	vec3 col=vec3(.032,.059,.086)+vec3(.28,.39,.43)*wet.y+wet.z*vec3(.65,.75,.78);
	col+=vec3(.095,.25,.34)*run*tail+rim*vec3(.32,.045,.008);
	col+=lamp*vec3(.51,.248,.075);
	if (outside) {
        vec2 bend=vec2(wet.x-wet.z,wet.y)*.007;
        col=mix(col,texture(reflection,vec2(1.-SCREEN_UV.x,SCREEN_UV.y)+bend).rgb,.86*silver);
    }
    col+=vec3(.159,.25,.311)*(gleam+.37*fault);
    ALBEDO=proof?vec3(.34):col;
	ALPHA=clamp(.34+veil_in+(outside?.033*silver:0.)+gleam*.62+fault*.36+fog+wetness*.046+run*.21*tail+wet.x*.39+wet.y*.26+wet.z*.66+rim*.11+lamp*.064,0.,.96);
    if (dry_pass) {
        ALBEDO=proof ? vec3(.34) : vec3(.032,.059,.086);
        ALPHA=.08+gleam*.62;
    }
}
