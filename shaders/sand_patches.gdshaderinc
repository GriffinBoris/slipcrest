// A triangle interpolates three overlapping, independently oriented patches.
// Every corner owns its projection. As a neighbouring triangle takes over,
// its new corner enters at zero weight. No hard UV boundaries or moving seed.
struct Patches {
	vec2 a;
	vec2 b;
	vec2 c;
	vec3 weight;
};
Patches patches_at(vec2 p){
	vec2 cell=vec2(p.x-p.y*.57735027,p.y*1.15470054);
	vec2 a=floor(cell);
	vec2 t=fract(cell);
	vec2 step_axis=vec2(1.,0.);
	if(t.x+t.y>1.){
		a+=1.;
		t=1.-t;
		step_axis.x=-1.;
	}
	vec3 w=vec3(max(0.,1.-t.x-t.y),t);
	w=w*w*(3.-2.*w);
	w*=w;
	// Let a faint corner run out, so its samples can be skipped.
	w=max(vec3(0.),w/(w.x+w.y+w.z)-.07);
	return Patches(a,a+step_axis,a+step_axis.yx,w/(w.x+w.y+w.z));
}
mat2 turn_by(float angle){
	float c=cos(angle);
	float s=sin(angle);
	return mat2(vec2(c,s),vec2(-s,c));
}

// The visual sand scans share one projection for colour, height and shadows.
// Each extends only over part of its source footprint. Adjacent patches use
// new orientations, offsets and magnification in the same wind coordinates.
struct Grains {
	vec2 uv;
	mat2 turn;
	float scale;
	bool coarse;
};
Grains grains_at(vec2 q,vec2 key){
	bool coarse=grain(key+91.)<.43+.23*(bed_noise(key*.39)-.5);
	mat2 turn=turn_by(TAU*grain(key+77.));
	float scale=(coarse?.483:.67)*(.81+.38*grain(key-72.));
	vec2 uv=turn*q*scale+vec2(grain(key+37.),grain(key-43.));
	return Grains(uv,turn,scale,coarse);
}
Patches sand_patches(vec2 q){
	vec2 bend=vec2(bed_noise(q*.39+16.2),bed_noise(q*.28+38.7))-.5;
	return patches_at((q+.43*bend)*1.072);
}
float grain_height(Grains g,float lod){
	if(g.coarse)return textureLod(shoal_h,g.uv,lod).r-.498;
	return textureLod(silt_h,g.uv,lod+.42).r-.483;
}
float sand_lift(vec2 q,vec2 site,float lod){
	Grains g=grains_at(q,site);
	return grain_height(g,lod)*(g.coarse?.064:.049);
}
float irregular(vec2 q,float lod){
	Patches grid=sand_patches(q);
	vec3 lift=vec3(sand_lift(q,grid.a,lod),sand_lift(q,grid.b,lod),sand_lift(q,grid.c,lod));
	return clamp(dot(lift,grid.weight),-.011,.011);
}
struct SandLight {
	vec3 tint;
	vec2 slope;
	float shade;
	float pit;
};
void grain_light(inout SandLight light,vec2 q,vec2 site,float w,vec2 dx,vec2 dy,vec2 sun,float lod){
	if(w<=0.)return;
	Grains g=grains_at(q,site);
	vec2 gx=g.turn*dx*g.scale;
	vec2 gy=g.turn*dy*g.scale;
	vec2 side=g.uv+(g.turn*sun)*(.026*g.scale);
	float height=grain_height(g,lod);
	vec2 n;
	float shade;
	vec3 tint;
	if(g.coarse){
		n=textureGrad(shoal_n,g.uv,gx,gy).rg-.5;
		tint=(textureGrad(shoal_albedo,g.uv,gx,gy).rgb-vec3(.602,.451,.321))*1.65;
		shade=textureLod(shoal_h,side,lod+1.03).r-.498-height;
	}else{
		n=textureGrad(silt_n,g.uv,gx,gy).rg-.5;
		tint=(textureGrad(silt_albedo,g.uv,gx,gy).rgb-vec3(.504,.351,.273))*1.96;
		shade=textureLod(silt_h,side,lod+1.38).r-.483-height;
	}
	float clast=g.coarse?smoothstep(.022,.36,height):0.;
	light.slope+=transpose(g.turn)*vec2(n.x,-n.y)*w*(.74+.35*clast);
	light.tint+=tint*w;
	light.shade+=shade*w;
	light.pit-=height*w;
}
SandLight grains_light(vec2 q,vec2 dx,vec2 dy,vec2 sun,float lod){
	SandLight light=SandLight(vec3(0.),vec2(0.),0.,0.);
	Patches grid=sand_patches(q);
	grain_light(light,q,grid.a,grid.weight.x,dx,dy,sun,lod);
	grain_light(light,q,grid.b,grid.weight.y,dx,dy,sun,lod);
	grain_light(light,q,grid.c,grid.weight.z,dx,dy,sun,lod);
	return light;
}
