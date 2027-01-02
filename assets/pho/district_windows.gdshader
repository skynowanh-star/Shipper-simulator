shader_type spatial;
render_mode cull_back;
// Fitted UVs from each district pane's original rectangle, not world-repeat
// projection. Real photo-derived textures from the already hosted art pack.
uniform sampler2D modern : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D wood : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D folding_gate : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D roller : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying flat vec3 facade_style;
void vertex() {
    facade_style = COLOR.rgb;
}
void fragment() {
    // The style is constant over each panel. Keep a metal/wood edge and
    // darker inset reveal to make panes feel embedded rather than painted squares.
    float kind = facade_style.r;
    vec3 sample_color;
    if (kind < .2) {
        sample_color=texture(modern,UV).rgb;
    } else if (kind < .4) {
        sample_color=texture(wood,UV).rgb;
    } else if (kind < .6) {
        sample_color=texture(folding_gate,UV).rgb;
    } else if (kind < .8) {
        sample_color=texture(roller,UV).rgb;
    } else {
        // Slightly warm inner glass/curtain choice uses the same photo material.
        sample_color=texture(modern,UV).rgb*vec3(1.12,1.03,.86);
    }
    float edge=min(min(UV.x,1.-UV.x),min(UV.y,1.-UV.y));
    float jamb=smoothstep(.0,.025,edge);
    float inner=smoothstep(.045,.075,edge);
    float v=facade_style.g;
    vec3 trim=mix(vec3(.115,.14,.13),vec3(.48,.43,.33),v);
    vec3 material_color=mix(trim*.70,trim*1.13,jamb);
    // Concave-looking reveal band at the edge, and short shadow below the lintel.
    material_color=mix(material_color,sample_color*(.72+.37*v),inner);
    float lintel=mix(.68,1.,smoothstep(.065,.19,UV.y));
    material_color*=mix(1.,lintel,inner);
    ALBEDO=material_color;
    ROUGHNESS=mix(.78,kind<.4 || kind>=.8 ? .36 : .64,inner);
    METALLIC=kind>=.4&&kind<.8 ? .18 : .04;
    SPECULAR=.36;
}
