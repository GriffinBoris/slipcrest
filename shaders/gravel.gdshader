shader_type spatial;
render_mode diffuse_burley;
#include "res://shaders/surface.gdshaderinc"
varying vec3 stone;
varying float crumb;
varying flat float rained;

// Each player gets the same individual stones at any common world position.
// The first population sits on scoured flats, the second only appears in
// broken banks. A fresh deposit buries gravel and tire pressure crushes clods.
// The largest stone of every three by three cells is drawn from a wider set, so
// it is in view long before the small ones around it. Each goes at a distance that
// follows its size, or a ring would move over the ground.
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/lumps.gdshaderinc"
#include "res://shaders/holes.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
#include "res://shaders/in_view.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
const vec2 STONES=vec2(688.,593.);
const vec2 CRUMBS=vec2(98.,-107.);
vec2 largest(vec2 block,vec2 kind){
	vec2 best=vec2(0.);
	float most=-1.;
	for(int i=0;i<9;i++){
		vec2 cell=block*3.+vec2(float(i%3),float(i/3));
		float amount=grain(cell+kind+92.);
		if(amount>most){most=amount;best=cell;}
	}
	return best;
}

void vertex(){
	vec2 origin=MODEL_MATRIX[3].xz;
	bool clod=mod(INSTANCE_CUSTOM.w,2.)>.5;
	bool wide=INSTANCE_CUSTOM.w>1.5;
	float spacing=clod?.081:.87,block=wide?3.*spacing:spacing;
	float reach=.46*INSTANCE_CUSTOM.z*block;
	vec2 kind=clod?CRUMBS:STONES;
	vec2 cell=floor(origin/block)+INSTANCE_CUSTOM.xy;
	bool seen=!outside_view((cell+.5)*block-CAMERA_POSITION_WORLD.xz,block+.4,INV_VIEW_MATRIX,PROJECTION_MATRIX);
	if(wide && seen)cell=largest(cell,kind);
	vec2 seed=cell+kind;
	vec2 p=(cell+vec2(grain(seed),grain(seed+24.)))*spacing;
	float dist=length(p-origin);
	float amount=grain(seed+92.);
	float fall=1.-smoothstep(.72,1.,dist/(reach*mix(.55,1.,amount)));
	float radius=0.;
	vec3 v=VERTEX;
	stone=vec3(0.);
	rained=0.;
	crumb=0.;
	VERTEX=vec3(0.);
	NORMAL=vec3(0.,1.,0.);
	if(fall>0. && seen){
		float cut=offset(p);
		float h=0.;
		float colour=grain(seed-33.);
		float level=0.;
		Land land=land_at(p);
		float rocky=dot(land.hard,vec4(.9,.34,.12,1.));
		vec3 earth=linear_light(textureLod(island_tint,coarse_uv(p),0.).rgb);
		if(clod){
			float scoured=(1.-smoothstep(.0006,.003,abs(cut)))*
				smoothstep(.46,.83,noise(p*1.427)*.68+.47*amount);
			if(cut>.004 || scoured>.05){
				float contact=pressure_at(p);
				// Dry dune sand runs back smooth. Only firmer soil leaves crumbs.
				float rim=smoothstep(.004,.041,cut)*(1.-contact)*mix(.45,1.,crumble(land));
				radius=(.006+.016*amount*amount)*rim;
				radius+=scoured*amount*(.004+.020*rocky)*(1.-.6*land.wear)*(1.-contact);
				level=-.17;
				h=base(p);
			}
			stone=earth*mix(.62,1.25,colour);
		}else{
			// Stones lie in loose drifts, and only here and there on open sand.
			float cluster=noise(p*.067)*.43+.38*noise(p*.287)+.19*noise(p*1.3);
			float present=max(.8*rocky*smoothstep(.22,.62,cluster+.2*amount),smoothstep(.60,.74,cluster+.10*amount)*land.soft.x*.6);
			present*=(1.-.9*land.wear)*(1.-smoothstep(.009,.069,abs(cut)));
			h=base(p);
			// The tide carries small stones away.
			present*=1.-.8*land.soft.x*(1.-smoothstep(1.,3.,h));
			radius=(.020+(.070+.150*rocky)*amount*amount)*present;
			level=-.11-.17*grain(seed+17.);
			// Dark sand comes with dark stones.
			vec3 rock=mix(vec3(.300,.215,.150),vec3(.520,.415,.300),colour)*clamp(2.4*dot(earth,vec3(.27,.61,.12)),.12,1.1);
			stone=mix(rock,earth*mix(.75,1.7,colour),smoothstep(.1,.5,rocky));
		}
		radius*=hole_at(p)<.15?0.:fall;
		crumb=1.-smoothstep(.015,.06,radius);
		if(radius>.0007 && (wide || largest(floor(cell/3.),kind)!=cell)){
			vec2 cover=lump_cover(p,land,lean_at(p,0.))*(1.-smoothstep(.001,.017,abs(cut)))*(1.-pressure_at(p));
			h=surface_at(p,land,cut,dist)+lump_lift(p,cover,broken(land,cut,0.),dist,.03);
			float a=TAU*grain(seed-7.);
			vec2 turn=vec2(cos(a),sin(a));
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
			rained=drenched(p,170.);
			NORMAL=unit(vec3(v.x,.45+v.y,v.z),vec3(0.,1.,0.));
			VERTEX=vec3(p.x-origin.x,h,p.y-origin.y)+radius*v;
		}
	}
}
void fragment(){
	vec3 face=unit(cross(dFdy(VERTEX),dFdx(VERTEX)),NORMAL);
	if(dot(face,NORMAL)<0.)face=-face;
	NORMAL=unit(mix(NORMAL,face,.59),face);
	vec3 p=(INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz;
	float grains=noise(p.xz*68.+p.y*23.);
	float sparkle=noise(p.xz*167.+p.y*57.);
	vec2 uv=vec2(p.x+.36*p.z-.18*p.y,p.z-.84*p.y)*2.85;
	vec4 rock=texture(aggregate_map,vec3(uv,CLIFF));
	vec4 worn=texture(relief_map,vec3(uv,CLIFF));
	vec3 micro=vec3(worn.x-.5,.0,worn.y-.5);
	NORMAL=unit(NORMAL+mat3(VIEW_MATRIX)*micro*.82,NORMAL);
	// Bright sand fills the shaded side of a crumb. Light it like the ground
	// around it, or it turns into a black speck.
	NORMAL=unit(mix(NORMAL,VIEW_MATRIX[1].xyz,.75*crumb),VIEW_MATRIX[1].xyz);
	ALBEDO=bounded(stone*(.72+.33*grains+.19*sparkle)*mix(vec3(1.),strata_tint(rock.rgb,CLIFF),.64)*(.61+.42*worn.a));
	AO=worn.a;
	ROUGHNESS=clamp(.40+.36*rock.a+.19*sparkle,.48,.98);
	SPECULAR=.26;
	DRENCH(rained,.64,.5)
}
