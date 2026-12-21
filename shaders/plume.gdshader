shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
render_mode blend_mix, depth_draw_never, cull_disabled;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
varying vec4 seed;
float h(vec2 x){
	vec3 q=fract(vec3(x.xyx)*.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise(vec2 x){
	vec2 i=floor(x);
	vec2 f=smoothstep(vec2(0.),vec2(1.),fract(x));
	return mix(mix(h(i),h(i+vec2(1.,0.)),f.x),mix(h(i+vec2(0.,1.)),h(i+vec2(1.)),f.x),f.y);
}
void vertex(){
	seed=INSTANCE_CUSTOM;
	mat4 mv=VIEW_MATRIX*MODEL_MATRIX;
	mv[0].xyz=vec3(length(MODEL_MATRIX[0].xyz),0.,0.);
	mv[1].xyz=vec3(0.,length(MODEL_MATRIX[1].xyz),0.);
	mv[2].xyz=vec3(0.,0.,1.);
	if(seed.w<=0.){
		mv[3].xyz=vec3(0.,0.,1.);
	}
	MODELVIEW_MATRIX=mv;
}
void fragment(){
	vec2 p=UV*2.-1.;
	float a=seed.x*TAU+seed.z*(seed.y-.5)*3.1;
	vec2 loc=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)))*p;
	loc=loc*2.56+seed.xy*39.+seed.z;
	float swirl=noise(loc*.75+vec2(-seed.z,seed.z)*1.4);
	float n=.55*swirl+.31*noise(loc*2.51+swirl)+.14*noise(loc*6.37);
	float density=smoothstep(0.,.83,1.-length(p)+.76*(n-.5));
	// Soften the intersection against wheels, banks and flying riders.
	float z=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
	float soft=smoothstep(0.,.19,VERTEX.z-view.z/view.w);
	ALBEDO=mix(vec3(.39,.189,.076),vec3(.925,.639,.385),n+.19*seed.z);
	// A negative phase marks an airborne cluster on the rear tyre arc.
	// Keep the broken edges and fine grains attached to the moving fan.
	if(seed.x<0.){
		vec2 grit = loc * (26. + seed.y * 14.) + swirl * 9.;
		float grain = noise(grit);
		float flecks = smoothstep(.36, .82, grain);
		float plume = smoothstep(.11,.87,n+.12*swirl);
		density *= (.23 + .79 * flecks)*(.46+.71*plume);
		ALBEDO=mix(vec3(.242,.114,.042),vec3(.89,.543,.247),.59*n+.41*grain);
	}
	ALBEDO*=open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	ALPHA=density*seed.w*soft*smoothstep(.68,2.60,-VERTEX.z);
}
void light(){
	float through=pow(max(0.,dot(-VIEW,LIGHT)),3.);
	float scatter=.60+.48*through;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(scatter/PI)*mix(ATTENUATION,sqrt(ATTENUATION),.51);
}
