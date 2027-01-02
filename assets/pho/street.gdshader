shader_type spatial;
uniform sampler2D surface_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D bump_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool asphalt = false;
uniform sampler2D ground_mask : filter_linear_mipmap, repeat_disable;
uniform sampler2D earth_map : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 ground_bounds = vec4(-601.5,-600.2,601.5,600.2);
uniform float wet = 0.0;
varying vec3 world_pos;
void vertex(){
	world_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment(){
	vec2 p=world_pos.xz;
	vec2 uv=p*.24;
	vec3 base=texture(surface_map,uv).rgb;
	float grain=texture(rough_map,uv).r;
	float mottled=texture(rough_map,p*.063).r;
	// Irregular low-frequency pooling, with a wider damp transition and
	// much smoother center. This is a material effect, not a physics pit.
	float pools=mottled*.67+texture(rough_map,p*.11+vec2(12.31,4.57)).r*.33;
	float damp=wet*smoothstep(.31,.56,pools);
	float water=wet*smoothstep(.48,.68,pools);
	if(asphalt){
		// Photograph-derived aggregate in a weathered, neutral road palette.
		// Avoid a flat black surface: mild patchiness is more visible at noon.
		ALBEDO=base*vec3(.28,.30,.32)*mix(.83,1.15,mottled)*(1.-wet*.13-damp*.20-water*.18);
		NORMAL_MAP=texture(bump_map,uv).rgb;
		float detail_fade=1.-smoothstep(.10,.40,length(fwidth(uv)));
		NORMAL_MAP_DEPTH=mix(.46*detail_fade,.035,water);
		ROUGHNESS=mix(.72+.24*grain,.065,water);
		SPECULAR=.39+water*.31;
	}else{
		// Staggered paving stones rather than a large diagonal checkerboard.
		vec2 grid=vec2(p.x*2.32,p.y*3.15);
		grid.x+=mod(floor(grid.y),2.)*.5;
		vec2 edge=abs(fract(grid)-.5);
		float joint=smoothstep(.477,.496,max(edge.x,edge.y))*(1.-smoothstep(.025,.16,length(fwidth(grid))));
		float cell=fract(sin(dot(floor(grid),vec2(72.34,16.78)))*4123.2);
		vec2 world_uv=clamp((p-ground_bounds.xy)/(ground_bounds.zw-ground_bounds.xy),vec2(0.),vec2(1.));
		vec2 mask=texture(ground_mask,world_uv).rg;
		float paving=smoothstep(.18,.86,mask.r);
		vec3 bare=texture(earth_map,p*.47).rgb;
		// Soil/grass blend follows the existing authored mask. Two scales of
		// variation break up uniform empty parcels without adding geometry.
		float grass=max(smoothstep(.36,.72,mottled)*.37,mask.g);
		vec3 soil=bare*mix(vec3(.71,.59,.44),vec3(.34,.52,.24),grass)*mix(.83,1.14,mottled);
		vec3 pavement=base*vec3(.72,.68,.63)*(.87+.12*cell+.10*mottled)*(1.-.32*joint);
		ALBEDO=mix(soil,pavement,paving)*(1.-wet*.34);
		ROUGHNESS=mix(.97,.91,paving)-.22*water;
	}
}
