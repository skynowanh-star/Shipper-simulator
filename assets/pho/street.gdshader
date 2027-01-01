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
	float water=wet*smoothstep(.54,.91,mottled*.75+grain*.25);
	if(asphalt){
		ALBEDO=base*vec3(.176,.196,.224)*mix(.84,1.16,mottled)*(1.-water*.56);
		NORMAL_MAP=texture(bump_map,uv).rgb;
		NORMAL_MAP_DEPTH=mix(.67,.13,water);
		ROUGHNESS=mix(.66+.29*grain,.13,water);
		SPECULAR=.39+water*.25;
	}else{
		vec2 grid=mat2(vec2(.714,.70),vec2(-.70,.714))*p*1.57;
		vec2 edge=abs(fract(grid)-.5);
		float joint=smoothstep(.468,.495,max(edge.x,edge.y))*(1.-smoothstep(.036,.19,length(fwidth(grid))));
		float cell=fract(sin(dot(floor(grid),vec2(72.34,16.78)))*4123.2);
		vec2 world_uv=clamp((p-ground_bounds.xy)/(ground_bounds.zw-ground_bounds.xy),vec2(0.),vec2(1.));
		vec2 mask=texture(ground_mask,world_uv).rg;
		float paving=smoothstep(.18,.86,mask.r);
		vec3 bare=texture(earth_map,p*.47).rgb;
		float grass=smoothstep(.44,.76,mottled)*.43;
		grass=max(grass,mask.g);
		vec3 soil=bare*mix(vec3(.62,.55,.40),vec3(.35,.46,.24),grass);
		vec3 pavement=base*vec3(.49,.458,.427)*(.72+.22*cell+.15*mottled)*(1.-.52*joint);
		ALBEDO=mix(soil,pavement,paving)*(1.-wet*.34);
		ROUGHNESS=mix(.97,.91,paving)-.22*water;
	}
}
