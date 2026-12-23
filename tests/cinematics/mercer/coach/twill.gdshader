shader_type spatial;
render_mode cull_disabled,diffuse_burley,specular_schlick_ggx;
uniform sampler2D surface_texture:filter_linear_mipmap_anisotropic,repeat_enable;
uniform bool proof;
void fragment(){
    vec2 q=UV*vec2(23.,1.);
    float fibre=texture(surface_texture,q*.37).g;
    float stitch=smoothstep(.08,.20,abs(UV.y-.5));
    float bias=sin(UV.x*193.+UV.y*38.)*.5+.5;
    vec3 linen=mix(vec3(.43,.325,.219),vec3(.267,.185,.118),stitch*bias);
    ALBEDO=proof ? vec3(.45) : linen*(.42+fibre+(.15*sin(UV.x*820.))*stitch);
    ROUGHNESS=.89;
}
