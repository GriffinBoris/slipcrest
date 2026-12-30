shader_type spatial;
// The stage's hill, cut away where a tunnel comes out.
uniform sampler2D grain:repeat_enable,filter_linear_mipmap_anisotropic;
uniform vec4 holes[24];
uniform vec4 shapes[24];
uniform int count;
varying vec3 world;
// Match Passage.Hole.Edge.
float hole(vec2 p,vec4 at,vec4 shape){
	vec2 d=p-at.xy;
	vec2 q=abs(vec2(dot(d,at.zw),d.y*at.z-d.x*at.w))-shape.xy+shape.z;
	return length(max(q,0.))+min(max(q.x,q.y),0.)-shape.z;
}
void vertex(){ world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz; }
void fragment(){
	for(int i=0;i<count;i++)if(hole(world.xz,holes[i],shapes[i])<0.)discard;
	float steep=smoothstep(.75,.5,(mat3(INV_VIEW_MATRIX)*NORMAL).y);
	float fine=texture(grain,mix(world.xz,vec2(world.x+world.z,world.y),steep)*.5).r;
	ALBEDO=mix(COLOR.rgb*.76,vec3(.20,.17,.14),steep)*(.55+.9*fine);
	ROUGHNESS=.95;
	SPECULAR=.2;
}
