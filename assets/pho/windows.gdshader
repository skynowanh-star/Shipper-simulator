shader_type spatial;
uniform bool evening = false;
varying flat float room;
void vertex() {
	// Stable for each MultiMesh window even as the player crosses tiles.
	vec3 cell=floor(MODEL_MATRIX[3].xyz*2.0);
	room=fract(dot(cell,vec3(.371,.291,.713)));
}
void fragment() {
	float rim=min(min(UV.x,1.-UV.x),min(UV.y,1.-UV.y));
	float reveal=smoothstep(.0,.085,rim);
	float shutter=step(.6,room);
	float blinds=mix(.78,1.,smoothstep(.12,.29,fract(UV.y*11.)))*shutter+1.-shutter;
	float fold=.8+.2*sin(44.*UV.x);
	float curtains=1.-smoothstep(.18,.24,min(UV.x,1.-UV.x));
	float shade=mix(.43,fold,curtains)*blinds*reveal;
	ALBEDO=mix(vec3(.021,.043,.052),vec3(.18,.23,.27),shade)*(.54+.46*room);
	ROUGHNESS=.23+.14*room;
	METALLIC=.24;
	if(evening && room>.57) {
		EMISSION=vec3(1.,.50+.17*room,.215)*shade*1.5;
	}
}
