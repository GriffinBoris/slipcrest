shader_type spatial;
render_mode diffuse_burley;
#include "res://shaders/surface.gdshaderinc"
uniform int outer = 45;
uniform int inner = 63;
varying vec3 stone;

// Each player gets the same individual stones at any common world position.
// The first population sits on scoured flats, the second only appears in
// broken banks. A fresh deposit buries gravel and tire pressure crushes clods.
void vertex(){
	vec2 origin=MODEL_MATRIX[3].xz;
	int outer_count=outer*outer;
	bool clod=INSTANCE_ID>=outer_count;
	int n=clod?INSTANCE_ID-outer_count:INSTANCE_ID;
	int width=clod?inner:outer;
	float spacing=clod?.124:.92;
	vec2 cell=floor(origin/spacing)+vec2(float(n%width),float(n/width))-float(width/2);
	vec2 seed=cell+floor(phase*52.)+(clod?vec2(98.,-107.):vec2(688.,593.));
	vec2 p=(cell+vec2(grain(seed),grain(seed+24.)))*spacing;
	float dist=length(p-origin);
	float fall=1.-smoothstep(.32,.46,dist/(float(width)*spacing));
	float cut=offset(p);
	float h=0.;
	float amount=grain(seed+92.);
	float radius=0.;
	float colour=grain(seed-33.);
	float level=0.;
	if(clod){
		if(cut>.004){
			float contact=textureLod(density_grid,patch_uv(p),0.).r;
			float rim=smoothstep(.004,.041,cut)*(1.-contact);
			radius=(.009+.028*amount*amount)*rim;
			h=base(p)+(sheet(p).x+grounded_sheet(p,length(p-patch_center)))+cut;
		}
		stone=mix(vec3(.276,.136,.064),vec3(.62,.361,.178),colour);
	}else{
		float cluster=noise((p+phase)*.067)*.43+.38*noise((p+phase)*.287)+.19*noise(p*1.3);
		float present=smoothstep(.48,.70,cluster+.10*amount);
		h=base(p);
		present*=1.-smoothstep(14.,42.,h);
		present*=1.-max(playa(p),park_mix(p));
		present*=1.-smoothstep(.009,.069,abs(cut));
		// A clear run down the starting line.
		present*=.37+.63*smoothstep(2.,9.,max(abs(p.x),abs(p.y-135.)-255.));
		radius=(.023+.095*amount*amount)*present;
		h+=(sheet(p).x+grounded_sheet(p,length(p-patch_center)))+cut;
		level=-.137;
		stone=mix(vec3(.184,.105,.061),vec3(.48,.329,.195),colour);
		if(colour>.92)stone=vec3(.493,.408,.293);
	}
	radius*=fall;
	if(radius>.0007){
		float a=TAU*grain(seed-7.);
		vec2 turn=vec2(cos(a),sin(a));
		vec3 v=VERTEX;
		v.x*=.46+.68*grain(seed+46.);
		v.y*=.47+grain(seed-82.);
		v.xz=vec2(dot(v.xz,turn),dot(v.xz,vec2(-turn.y,turn.x)));
		v.x+=v.y*(grain(seed+69.)-.5)*.72;
		v.y+=level;
		stone*=.47+.54*smoothstep(-.22,.55,v.y);
		stone*=open_shade(vec3(p.x,h,p.y));
		NORMAL=normalize(vec3(v.x,.45+v.y,v.z));
		VERTEX=vec3(p.x-origin.x,h,p.y-origin.y)+radius*v;
	}else{
		VERTEX=vec3(0.);
		NORMAL=vec3(0.,1.,0.);
	}
}
void fragment(){
	vec3 face=normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	if(dot(face,NORMAL)<0.)face=-face;
	NORMAL=normalize(mix(NORMAL,face,.59));
	vec3 p=(INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz;
	float grains=noise(p.xz*68.+p.y*23.);
	float sparkle=noise(p.xz*167.+p.y*57.);
	ALBEDO=stone*(.71+.37*grains+.24*sparkle);
	ROUGHNESS=.69+.23*sparkle;
	SPECULAR=.26;
}
