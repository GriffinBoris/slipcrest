shader_type spatial;
render_mode diffuse_burley;
#include "res://shaders/surface.gdshaderinc"
varying vec3 stone;
varying float crumb;

// Each player gets the same individual stones at any common world position.
// The first population sits on scoured flats, the second only appears in
// broken banks. A fresh deposit buries gravel and tire pressure crushes clods.
// The largest stone of every three by three cells is drawn from a wider set, so
// it is in view long before the small ones around it.
#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/lumps.gdshaderinc"
const vec2 STONES=vec2(688.,593.);
vec2 largest(vec2 block){
	vec2 best=vec2(0.);
	float most=-1.;
	for(int i=0;i<9;i++){
		vec2 cell=block*3.+vec2(float(i%3),float(i/3));
		float amount=grain(cell+STONES+92.);
		if(amount>most){most=amount;best=cell;}
	}
	return best;
}

void vertex(){
	vec2 origin=MODEL_MATRIX[3].xz;
	bool clod=INSTANCE_CUSTOM.w>.5 && INSTANCE_CUSTOM.w<1.5;
	bool wide=INSTANCE_CUSTOM.w>1.5;
	float width=INSTANCE_CUSTOM.z;
	float spacing=clod?.081:wide?2.61:.87;
	vec2 cell=floor(origin/spacing)+INSTANCE_CUSTOM.xy;
	bool taken=false;
	if(wide)cell=largest(cell);
	else if(!clod)taken=largest(floor(cell/3.))==cell;
	vec2 seed=cell+(clod?vec2(98.,-107.):STONES);
	vec2 p=(cell+vec2(grain(seed),grain(seed+24.)))*(clod?.081:.87);
	float dist=length(p-origin);
	float fall=1.-smoothstep(.32,.46,dist/(width*spacing));
	float cut=offset(p);
	float h=0.;
	float amount=grain(seed+92.);
	float radius=0.;
	float colour=grain(seed-33.);
	float level=0.;
	float d=lane_distance(p);
	float gap;
	float debris=talus(p,dist,gap);
	float strip=1.-smoothstep(2.35,4.16,d);
	float shoulder=smoothstep(2.32,3.53,d)*(1.-smoothstep(4.5,6.51,d));
	if(clod){
		float scoured=(1.-smoothstep(.0006,.003,abs(cut)))*
			smoothstep(.46,.83,noise(p*1.427)*.68+.47*amount);
		if(cut>.004 || scoured>.05){
			float contact=pressure_at(p);
			float rim=smoothstep(.004,.041,cut)*(1.-contact);
			radius=(.006+.016*amount*amount)*rim;
			radius+=scoured*amount*(.0098+.011*shoulder+.013*debris)*(1.-.72*strip)*(1.-contact);
			level=-.17;
			h=base(p);
		}
		stone=mix(vec3(.31,.195,.115),vec3(.56,.385,.22),colour);
		if(colour>.933)stone=vec3(.65,.558,.42);
	}else{
		float cluster=noise(p*.067)*.43+.38*noise(p*.287)+.19*noise(p*1.3);
		float present=smoothstep(.48,.70,cluster+.10*amount);
		h=base(p);
		present*=1.-smoothstep(14.,42.,h);
		present=max(present,smoothstep(.27,.68,cluster)*(.86*shoulder+.29*yard(p)));
		present*=1.-.91*strip;
		present*=1.-playa(p);
		present*=1.-smoothstep(.009,.069,abs(cut));
		// A clear run down the starting line.
		present*=.37+.63*smoothstep(2.,9.,max(abs(p.x),abs(p.y-135.)-255.));
		present=max(present,debris*(1.-smoothstep(.004,.031,abs(cut))));
		radius=(.023+(.095+.145*debris)*amount*amount)*present;
		level=-.11-.17*grain(seed+17.);
		stone=mix(vec3(.300,.196,.125),vec3(.570,.415,.268),colour);
		if(colour>.90)stone=vec3(.590,.505,.385);
	}
	// Stones below a sea cliff are chips of the same dark basalt.
	if(p.y< -1960.)stone=mix(stone,vec3(.135,.118,.098)*(.55+.95*colour),.86*debris);
	radius*=taken?0.:fall;
	crumb=1.-smoothstep(.015,.06,radius);
	if(radius>.0007){
		vec2 grade=road_grade(p,d);
		Bed bed=bed_at(p,d,h,debris);
		h+=(sheet(p).x+grounded_sheet(p,dist))*grade.x-grade.y+cut+rolling_bed(p,d,dist);
		if(gap<2.9)h+=footing_bank(p,dist);
		if(bed.cover>.001){
			float top=bed_height(p,bed,dist);
			float clean=1.-pressure_at(p);
			h+=top*clean*(1.-smoothstep(.001,.017,abs(cut)));
			stone=mix(stone,stone*mix(vec3(.76,.92,1.19),vec3(1.06,.89,.79),bed.ore),bed.cover);
		}
		h+=lump_rise(p,grade.x,cut,dist);
		float a=TAU*grain(seed-7.);
		vec2 turn=vec2(cos(a),sin(a));
		vec3 v=VERTEX;
		// Undercut individual corners. A shared seed keeps each vertex
		// at the same point for every triangle and both split views.
		float chip=grain(seed+round(v.xz*18.));
		v.xz*=.74+.45*chip;
		v.y+=.23*(chip-.5);
		v.x*=.46+.68*grain(seed+46.);
		v.y*=.47+grain(seed-82.);
		v.xz=vec2(dot(v.xz,turn),dot(v.xz,vec2(-turn.y,turn.x)));
		v.x+=v.y*(grain(seed+69.)-.5)*.72;
		v.y+=level;
		stone*=.52+.52*smoothstep(-.18,.48,v.y);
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
	vec2 uv=vec2(p.x+.36*p.z-.18*p.y,p.z-.84*p.y)*2.85;
	vec4 rock=texture(aggregate_map,vec3(uv,CLIFF));
	vec4 worn=texture(relief_map,vec3(uv,CLIFF));
	vec3 micro=vec3(worn.x-.5,.0,worn.y-.5);
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*micro*.82);
	// Bright sand fills the shaded side of a crumb. Light it like the ground
	// around it, or it turns into a black speck.
	NORMAL=normalize(mix(NORMAL,mat3(VIEW_MATRIX)[1],.75*crumb));
	ALBEDO=stone*(.72+.33*grains+.19*sparkle)*mix(vec3(1.),strata_tint(rock.rgb,CLIFF),.64);
	ALBEDO*=.61+.42*worn.a;
	AO=worn.a;
	ROUGHNESS=clamp(.40+.36*rock.a+.19*sparkle,.48,.98);
	SPECULAR=.26;
}
