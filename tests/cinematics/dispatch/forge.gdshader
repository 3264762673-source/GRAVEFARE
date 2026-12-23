shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// D04. Rolled lips and working faces have their own UV2 wear weights.
// UV is metric, split at the rear of the forging and each transverse edge.
uniform sampler2D scale_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 steel : source_color = vec3(0.59, 0.639, 0.667);
uniform vec3 milled : source_color = vec3(0.806, 0.818, 0.802);
uniform vec3 red_lead : source_color = vec3(0.472, 0.162, 0.104);
uniform vec3 bronze : source_color = vec3(0.756, 0.492, 0.239);
uniform vec3 clasp : source_color = vec3(0.142, 0.286, 0.297);
uniform vec3 leather : source_color = vec3(0.192, 0.132, 0.092);
uniform float age : hint_range(0.0, 1.0) = 0.72;

float cell(vec2 v) {
    vec3 p = fract(vec3(v, v.x) * vec3(.1021, .1136, .1235));
    p += dot(p, p.yzx + 19.41);
    return fract((p.x + p.y) * p.z);
}

float grain(vec2 p) {
    float pen = max(length(dFdx(p)), length(dFdy(p)));
    vec2 v = floor(p);
    vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(p));
    float m = mix(mix(cell(v), cell(v + vec2(1.0, 0.0)), t.x),
                  mix(cell(v + vec2(0.0, 1.0)), cell(v + vec2(1.0)), t.x), t.y);
    return mix(m, 0.5, smoothstep(0.31, 1.1, pen));
}

vec3 scratches(vec3 n, vec3 pos, float h) {
    vec3 tx = dFdx(pos), ty = dFdy(pos);
    vec3 r = cross(ty, n), s = cross(n, tx);
    float det = dot(tx, r);
    vec3 slope = sign(det) * (r * dFdx(h) + s * dFdy(h)) / max(abs(det), 1e-10);
    return normalize(n - slope);
}

void fragment() {
    int part = int(UV2.x + 0.5);
    float rub = UV2.y;
    float scale = texture(scale_map, UV * 5.3).r;
    float chips = grain(UV * 510.0) - 0.5;
    float bloom = grain(UV * 79.0) - 0.5;
    float pits = grain(UV * 1750.0) - 0.5;
    float brush = grain(vec2(UV.x + 0.06 * UV.y, UV.y) * vec2(2100.0, 68.0)) - 0.5;
    float edge = rub * (0.5 + age * 0.64) + 0.37 * chips + 0.22 * bloom + 0.09 * pits;
    float feather = max(0.015, 0.57 * fwidth(edge));
    float wear = smoothstep(0.846 - feather, 0.87 + feather, edge);
    float cold = clamp(0.815 + 0.36 * scale + 0.18 * bloom + 0.145 * chips, 0.55, 1.15);
    vec3 bare = mix(steel, milled, smoothstep(0.55, 1.0, rub));
    vec3 stock = mix(steel * vec3(0.75, 0.80, 0.84), steel, smoothstep(0.32, 0.95, rub));
    float metal = 0.87;
    float rough = 0.53;
    float spec = 0.48;
    float depth = 0.000057;
    if (part == 1 || part == 8) {
        stock = milled;
        rough = part == 1 ? 0.30 : 0.25;
        metal = 1.0;
        wear = 0.0;
    } else if (part == 2) {
        stock = vec3(0.076, 0.089, 0.099);
        metal = 0.42;
        rough = 0.61;
        wear *= 0.29;
    } else if (part == 3 || part == 6) {
        stock = part == 3 ? red_lead : clasp;
        stock *= 0.90 + 0.27 * rub + 0.19 * chips;
        rough = 0.57;
        metal = 0.0;
        depth = 0.00009;
    } else if (part == 4) {
        stock = bronze * (0.9 + 0.12 * rub);
        bare = mix(bronze, milled, 0.28);
        rough = 0.36;
        metal = 0.94;
    } else if (part == 5) {
        stock = leather * (0.86 + 0.45 * rub + 0.50 * chips);
        rough = 0.78;
        metal = 0.0;
        spec = 0.30;
        depth = 0.00016;
        wear = 0.0;
    } else if (part == 7) {
        stock = vec3(0.098, 0.063, 0.029);
        rough = 0.124;
        metal = 0.0;
        spec = 0.84;
        depth = 0.0;
        wear = 0.0;
    }
    // The bent shoulder is cold-forged and peened. Its broad face
    // should never flare as brightly as a machined edge.
    if (part == 0 && UV.y > 0.21 && UV.y < 0.25 && abs(UV.x) < 0.019) {
        stock *= 0.76;
        rough = 0.63;
        wear *= 0.16;
    }
    float profile = mix(depth * (0.6 * chips + pits + 0.8 * scale),
                        0.000017 * brush - 0.000031, wear);
    NORMAL = scratches(normalize(NORMAL), VERTEX, profile);
    ALBEDO = mix(stock, bare, wear) * (cold + brush * 0.065);
    METALLIC = mix(metal, 1.0, wear);
    ROUGHNESS = clamp(mix(rough + 0.074 * chips, 0.29 + 0.09 * brush, wear), 0.115, 0.87);
    SPECULAR = spec;
    AO = mix(0.52, 1.0, smoothstep(0.08, 0.66, rub));
}
