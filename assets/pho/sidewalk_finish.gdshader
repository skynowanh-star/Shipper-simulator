shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Local metre-aligned paving UVs. Photo-derived CC0 concrete and the
// existing licensed granite grain are reused rather than adding large assets.
uniform sampler2D concrete_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D concrete_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform int finish = 0; // 0 terrazzo pavers, 1 weathered coping, 2 drain bed
varying vec3 world_pos;
float hash21(vec2 p) {
	return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}
float soft_grid(vec2 uv, float thickness) {
	vec2 edge=min(fract(uv),1.0-fract(uv));
	float aa=clamp(max(fwidth(uv.x),fwidth(uv.y)),0.003,0.28);
	float line=1.0-smoothstep(max(0.0,thickness-aa),thickness+aa,min(edge.x,edge.y));
	return line*(1.0-smoothstep(0.08,0.30,aa));
}
void vertex() {
	world_pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}
void fragment() {
	vec2 uv=UV; // metres along / across the road
	vec3 photo=texture(concrete_map,uv*1.65).rgb;
	vec3 grain=texture(stone_map,uv*2.05).rgb;
	vec3 base;
	float groove=0.0;
	float rough=0.93;
	if (finish==0) {
		// Local 40 cm terrazzo squares, staggered joints across rows,
		// with natural muted grey and sparse warm red aggregate.
		vec2 cells=uv/0.40;
		float row=floor(cells.y);
		cells.x+=mod(row,2.0)*0.5;
		vec2 id=floor(cells);
		float variation=hash21(id);
		float patch=hash21(floor(vec2(world_pos.x,world_pos.z)*0.037));
		vec3 neutral=mix(vec3(0.54,0.52,0.48),vec3(0.65,0.62,0.56),variation);
		vec3 rosy=mix(vec3(0.50,0.39,0.34),vec3(0.61,0.49,0.43),variation);
		float accent=step(0.83,variation)*step(0.32,patch);
		base=mix(neutral,rosy,accent*0.75);
		base=base*(0.80+photo*0.37)+(grain-vec3(0.22))*0.17;
		// Small mortar recess, soft bevel shoulders and distant joint fade.
		groove=soft_grid(cells,0.010);
		float bevel=soft_grid(cells,0.023);
		base=mix(base,base*0.90,bevel*0.32);
		base=mix(base,vec3(0.39,0.38,0.35),groove*0.50);
		rough=0.88+variation*0.07;
	} else if (finish==1) {
		// Warm weathered stone coping and segmented curb joints.
		float tile=floor(uv.x/0.84);
		float variation=hash21(vec2(tile,17.0));
		base=mix(vec3(0.55,0.54,0.48),vec3(0.70,0.66,0.58),variation);
		base*=0.81+photo*0.37;
		base+=(grain-vec3(0.22))*0.14;
		float aa=clamp(fwidth(uv.x/0.84),0.003,0.25);
		float edge=min(fract(uv.x/0.84),1.0-fract(uv.x/0.84));
		groove=(1.0-smoothstep(0.008,0.013+aa,edge))*(1.0-smoothstep(0.08,0.30,aa));
		base=mix(base,vec3(0.35,0.34,0.31),groove*0.52);
	} else {
		// Low gutter slab with dusty dark edge and grime rather than a
		// glossy stripe. Shape slope supplies actual macro shading.
		base=vec3(0.31,0.32,0.30)*(0.72+photo*0.58)+(grain-vec3(0.22))*0.16;
		float grime=0.90+0.10*sin(uv.x*1.6+sin(uv.x*0.4));
		base*=grime;
	}
	ALBEDO=clamp(base,vec3(0.09),vec3(0.85));
	ROUGHNESS=rough;
	SPECULAR=0.24;
	NORMAL_MAP=texture(concrete_normal,uv*1.65).rgb;
	NORMAL_MAP_DEPTH=finish==0?0.38:0.55;
}
