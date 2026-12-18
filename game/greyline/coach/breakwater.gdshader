shader_type spatial;
render_mode unshaded,cull_disabled,fog_disabled;
uniform mat4 mount;
uniform vec3 eye;
uniform float clock;
uniform float sunrise;
uniform float voltage;
uniform float platform;
uniform sampler2D tide : filter_linear_mipmap,repeat_enable;
varying vec3 p;
varying vec3 n;
varying vec3 model;

void vertex(){
	p=(mount*MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	n=normalize(mat3(mount)*MODEL_NORMAL_MATRIX*NORMAL);
	model=VERTEX;
}
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
void fragment(){
	float id=round(UV2.y);
	vec3 v=normalize(p-eye);
	vec3 key=normalize(vec3(.291,.183,-1.));
	float disk=length(v-key);
	vec3 amber=vec3(1.,.573,.235);
	vec3 deep=vec3(.017,.06,.111);
	vec3 haze=mix(vec3(.055,.167,.277),vec3(.891,.607,.404),sunrise);
	vec3 daylight=mix(deep,vec3(.278,.577,.76),sunrise);
	vec3 col=vec3(0.);
	if(id==11.){
		float cloud=texture(tide,v.xy*vec2(.92,4.)+clock*.0025).r;
		float glow=exp(-3.6*disk);
		col=mix(haze,daylight,smoothstep(-.05,.47,v.y));
		col+=cloud*mix(vec3(.07,.096,.177),vec3(.316,.263,.22),sunrise);
		col+=sunrise*(glow*vec3(.83,.526,.34)+(1.-smoothstep(.033,.034,disk))*vec3(.84,.76,.68));
	}else if(id==12.){
		vec2 cell=p.xz*vec2(.087,.37);
		float noise=texture(tide,cell+.04*clock).r;
		float roll=sin(p.z*53.+noise*7.+clock*2.);
		float wave=exp(-14.*abs(v.x-key.x));
		col=vec3(.05,.174,.246)+.176*noise;
		col+=wave*amber*sunrise*(.81+.53*roll);
		col*=.32+.68*sunrise;
	}else{
		float depth=abs(p.z);
		float ao=.32+.68*UV2.x;
		float light=dot(normalize(n),key);
		float rim=max(0.,light)*.78;
		float dusk=.24+.76*sunrise;
		float edge=.57*exp(-4.*disk)*sunrise;
		float splash=texture(tide,p.xz*.316+vec2(0.,.04*clock)).r;
		col=COLOR.rgb*(vec3(.45,.69,.91)*.72+rim*amber*sunrise)*dusk;
		col*=.76+.28*splash;
		if (depth<6.){
			float turn=abs(fract((model.x+1.74)/3.58+.5)-.5);
			float pool=exp(-5.*turn);
			col+=pool*voltage*amber*exp(-1.44*abs(p.y-2.))*vec3(.55,.49,.28);
			col+=platform*.027*vec3(.54,.76,.98);
		}
		col*=ao;
		if(id==6. || id==7. || id==8.) {
			float power=depth>6.?1.:voltage;
			col=COLOR.rgb*mix(.14,1.61,power);
		}
		float veil=smoothstep(2.,71.,depth);
		col=mix(col,haze*(.96-.26*smoothstep(1.,10.,p.y)),veil*.85);
		col+=edge*vec3(.56,.41,.227);
	}
	ALBEDO=col;
}
