shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;
varying vec4 seed;
float h(vec2 x){
	vec3 q=fract(vec3(x.xyx)*.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise(vec2 x){
	vec2 i=floor(x);
	vec2 f=smoothstep(vec2(0),vec2(1),fract(x));
	return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+vec2(1,1)),f.x),f.y);
}
void vertex(){
	seed=INSTANCE_CUSTOM;
	mat4 mv=VIEW_MATRIX*MODEL_MATRIX;
	mv[0].xyz=vec3(length(MODEL_MATRIX[0].xyz),0,0);
	mv[1].xyz=vec3(0,length(MODEL_MATRIX[1].xyz),0);
	mv[2].xyz=vec3(0,0,1);
	MODELVIEW_MATRIX=mv;
}
void fragment(){
	vec2 p=UV*2.-1.;
	vec2 loc=p*3.+seed.xy*39.+seed.z;
	float n=.68*noise(loc)+.32*noise(loc*2.68);
	float f=smoothstep(.0,.87,1.-length(p)+.68*(n-.5));
	ALBEDO=mix(vec3(.44,.204,.063),vec3(1.05,.75,.49),n+.29*seed.z);
	ALPHA=f*seed.w*smoothstep(.1,1.28,-VERTEX.z);
}
