shader_type spatial;
render_mode cull_disabled, diffuse_burley;
#include "res://shaders/surface.gdshaderinc"
uniform vec4 flow;
uniform bool shrubs = false;
varying vec3 straw;

void vertex(){
	float spacing=shrubs ? 15.25 : 8.76;
	vec2 origin=MODEL_MATRIX[3].xz;
	vec2 cell=floor(origin/spacing)+vec2(float(INSTANCE_ID%19),float(INSTANCE_ID/19))-9.;
	vec2 key=cell+floor(phase*87.)-vec2(802.,121.);
	vec2 p=(cell+vec2(grain(key),grain(key-153.)))*spacing;
	float d=length(p-origin);
	float h=base(p);
	float cover=noise((p+phase)*.026)*.67+noise(p*.089+phase)*.33;
	// Keep the graded district bare. Avoid the middle of the launch
	// lane but let small clumps grow in exposed hollows off its edge.
	float shelter = 1.-smoothstep(19.,52.,h);
	float wash = noise((p+phase)*.008+19.);
	float habitat = max(shelter, .84*smoothstep(.46,.86,wash));
	float density=smoothstep(.38,.66,cover)*habitat;
	if(shrubs){
		// A sheltered wash supports mature silverleaf and yucca. Avoid
		// exposed slip faces and leave the main riding lines visible.
		float grade = length(vec2(base(p+vec2(5.,0.))-h,base(p+vec2(0.,5.))-h));
		density *= (1.-smoothstep(1.15,2.42,grade))*smoothstep(.16,.47,wash);
		density *= smoothstep(8.,18.,max(abs(p.x),abs(p.y-145.)-290.));
	}
	density*=smoothstep(4.,12.,max(abs(p.x),abs(p.y-123.)-283.));
	density*=1.-max(park_mix(p),playa(p));
	float fade=shrubs ? smoothstep(90.,132.,d) : smoothstep(53.,74.,d);
	float scale=(1.-fade)*density*(.62+1.04*grain(key+7.));
	float delta=offset(p);
	float pressure=textureLod(density_grid,patch_uv(p),0.).r*coverage(p);
	// A tire can fold the tuft or bury its crown under a fresh bank.
	scale*=1.-smoothstep(.014,.094,abs(delta)+pressure*.093);
	float reach=VERTEX.y*(shrubs ? .39 : 1.);
	if(shrubs && COLOR.b>.9 && grain(key+24.)<.68){scale=0.;}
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
	if(shrubs){
		vec3 leaf = COLOR.b < .3 ? vec3(.079,.125,.045) : vec3(.18,.196,.098);
		if(COLOR.b>.46 && COLOR.b<.68){leaf=vec3(.145,.082,.036);}
		leaf=mix(leaf,vec3(.39,.27,.094),dry*.58);
		if(COLOR.b>.9){leaf=mix(vec3(.67,.17,.016),vec3(.98,.73,.26),COLOR.g);}
		straw=leaf*COLOR.r;
	}
	straw*=open_shade(vec3(p.x,h,p.y));
}
void fragment(){
	ALBEDO=straw;
	ROUGHNESS=.84;
	SPECULAR=.17;
	BACKLIGHT=straw*.67;
}
