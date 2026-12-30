shader_type spatial;
render_mode cull_disabled;
// Crumbs thrown by a tyre or shed by a sliding bank. Alpha carries how dry the
// lump is, so fresh mud shines and sand stays dull.
varying vec3 grain_at;

void vertex(){
	grain_at=VERTEX*620.;
}

void fragment(){
	vec3 pits=sin(grain_at.yzx*1.7+sin(grain_at.zxy*2.3)*1.2);
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*(pits*.24));
	ALBEDO=pow(COLOR.rgb,vec3(2.2))*(.86+.16*pits.x*pits.y);
	float wet=1.-COLOR.a;
	ROUGHNESS=mix(.93,.30,wet);
	SPECULAR=mix(.14,.46,wet);
}
