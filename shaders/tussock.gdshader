shader_type spatial;
render_mode cull_disabled, diffuse_burley;
#include "res://shaders/surface.gdshaderinc"
uniform vec4 flow;
varying vec3 straw;

void vertex(){
	const float spacing=9.67;
	vec2 origin=MODEL_MATRIX[3].xz;
	vec2 cell=floor(origin/spacing)+vec2(float(INSTANCE_ID%19),float(INSTANCE_ID/19))-9.;
	vec2 key=cell+floor(phase*87.)-vec2(802.,121.);
	vec2 p=(cell+vec2(grain(key),grain(key-153.)))*spacing;
	float d=length(p-origin);
	float h=base(p);
	float cover=noise((p+phase)*.026)*.67+noise(p*.089+phase)*.33;
	// Keep the graded district bare. Avoid the middle of the launch
	// lane but let small clumps grow in exposed hollows off its edge.
	float density=smoothstep(.465,.675,cover)*(1.-smoothstep(16.,31.,h));
	density*=smoothstep(4.,12.,max(abs(p.x),abs(p.y-123.)-283.));
	density*=1.-max(park_mix(p),playa(p));
	float scale=(1.-smoothstep(57.,79.,d))*density*(.51+.88*grain(key+7.));
	float delta=offset(p);
	float pressure=textureLod(density_grid,patch_uv(p),0.).r*coverage(p);
	// A tire can fold the tuft or bury its crown under a fresh bank.
	scale*=1.-smoothstep(.014,.094,abs(delta)+pressure*.093);
	float reach=VERTEX.y;
	vec3 blade=VERTEX;
	float angle=TAU*grain(key+28.);
	vec2 turn=vec2(cos(angle),sin(angle));
	blade.xz=vec2(dot(blade.xz,turn),dot(blade.xz,vec2(-turn.y,turn.x)));
	float gust=sin(dot(p,downwind)*.46-flow.x*.73+COLOR.g*.62);
	blade.xz+=downwind*reach*reach*(.16+.041*flow.z+.157*gust);
	blade.xz+=across*reach*reach*.12*sin(2.17*gust+flow.y);
	h+=(sheet(p).x+grounded_sheet(p,length(p-patch_center)))*(1.-smoothstep(19.,62.,d));
	VERTEX=vec3(p.x-origin.x,h+delta,p.y-origin.y)+blade*scale;
	NORMAL=normalize(vec3(blade.x,.16+.29*max(0.,reach),blade.z));
	float dry=clamp(.16+.63*grain(key-93.)+.39*COLOR.g,0.,1.);
	straw=mix(vec3(.096,.095,.027),vec3(.54,.329,.108),dry)*COLOR.r;
	straw*=open_shade(vec3(p.x,h,p.y));
}
void fragment(){
	ALBEDO=straw;
	ROUGHNESS=.84;
	SPECULAR=.17;
	BACKLIGHT=straw*.67;
}
