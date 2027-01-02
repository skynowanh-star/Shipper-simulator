shader_type spatial;
render_mode cull_back;
// Actual wall/stone texture + normal/roughness maps. The source GLB has no
// UVs: map the masonry in world metres on existing exact wall/roof faces.
uniform sampler2D plaster : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D tile_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.);
uniform bool colored = false;
uniform bool fence = false;
varying vec3 global_v;
varying vec3 global_n;
varying flat vec3 wall_color;
void vertex() {
    global_v=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    global_n=normalize(MODEL_NORMAL_MATRIX*NORMAL);
    wall_color=COLOR.rgb;
}
void fragment() {
    vec3 n=normalize(global_n);
    vec3 t;
    vec3 b;
    if(abs(n.y)>.7) {
        t=vec3(1.,0.,0.);
        b=normalize(cross(n,t));
    } else {
        t=normalize(cross(vec3(0.,1.,0.),n));
        b=normalize(cross(n,t));
    }
    vec2 metre=vec2(dot(global_v,t),-dot(global_v,b));
    vec2 tex_uv=metre*.53;
    vec3 tone=tint.rgb*(colored ? wall_color : vec3(1.));
    vec3 albedo=texture(plaster,tex_uv).rgb*tone;
    // A small damp-tile base and horizontal floor trim adds architectural
    // articulation to otherwise tall blank massing. No added obstruction.
    float base=1.-smoothstep(.30,fence ? .39 : .53,global_v.y);
    vec3 base_color=texture(tile_map,metre*.82).rgb*mix(vec3(.39,.37,.31),tone*.66,.58);
    albedo=mix(albedo,base_color,base*.89);
    float y=fract((global_v.y-.18)/2.65);
    float seam=1.-smoothstep(.008,.029,min(y,1.-y));
    if(!fence && abs(n.y)<.3) {
        albedo*=1.-.17*seam*(1.-base);
    }
    // Low-frequency plaster stains complement real photo texture without
    // repeating arbitrary building-colored blocks every street.
    float stain=.95+.05*sin(global_v.x*.27+sin(global_v.z*.14)*1.8)*sin(global_v.y*.86-global_v.z*.32);
    ALBEDO=albedo*stain;
    vec2 bump=(texture(plaster_normal,tex_uv).xy*2.-1.)*.43;
    vec3 perturbed=normalize(n*sqrt(max(.02,1.-dot(bump,bump)))+t*bump.x-b*bump.y);
    NORMAL=normalize((VIEW_MATRIX*vec4(perturbed,0.)).xyz);
    ROUGHNESS=clamp(texture(rough_map,tex_uv).r*.35+.60,.58,.95);
    METALLIC=0.;
    SPECULAR=.30;
}
