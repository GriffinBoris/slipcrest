// The 2.7 m sandstone or 2 m sea rock scan follows the dominant face of the outcrop.
// Blend projections near corners and carry bedding through adjacent meshes.
struct Outcrop {
	vec3 tint;
	vec3 slope;
	float roughness;
	float occlusion;
};

Outcrop cliff_layer(vec3 p,vec3 normal,vec3 dx,vec3 dy,float bend,float grit,
		sampler2DArray colours,sampler2DArray relief,vec3 layers){
	vec3 axis=normal*normal;
	axis*=axis;
	axis/=max(.0001,axis.x+axis.y+axis.z);
	vec3 uvw=(p+vec3(.44*bend,.17*bend+.058*grit,-.39*bend))/layers.z;
	dx/=layers.z;
	dy/=layers.z;
	vec4 albedo=vec4(0.);
	vec3 micro=vec3(0.);
	float pit=0.;
	if(axis.x>.002){
		vec4 n=textureGrad(relief,vec3(uvw.zy,layers.y),dx.zy,dy.zy);
		albedo+=axis.x*textureGrad(colours,vec3(uvw.zy,layers.x),dx.zy,dy.zy);
		micro.zy+=axis.x*(n.xy-.5);
		pit+=axis.x*(.64*(.49-n.b)+.85*(.94-n.a));
	}
	if(axis.y>.002){
		vec4 n=textureGrad(relief,vec3(uvw.xz,layers.y),dx.xz,dy.xz);
		albedo+=axis.y*textureGrad(colours,vec3(uvw.xz,layers.x),dx.xz,dy.xz);
		micro.xz+=axis.y*(n.xy-.5);
		pit+=axis.y*(.64*(.49-n.b)+.85*(.94-n.a));
	}
	if(axis.z>.002){
		vec4 n=textureGrad(relief,vec3(uvw.xy,layers.y),dx.xy,dy.xy);
		albedo+=axis.z*textureGrad(colours,vec3(uvw.xy,layers.x),dx.xy,dy.xy);
		micro.xy+=axis.z*(n.xy-.5);
		pit+=axis.z*(.64*(.49-n.b)+.85*(.94-n.a));
	}
	vec3 tint=layers.x==CLIFF?strata_tint(albedo.rgb,CLIFF):clamp(pow(max(albedo.rgb,vec3(0.))/.42,vec3(1.78)),vec3(.13),vec3(2.85));
	tint=mix(vec3(1.),tint,.82);
	micro-=normal*dot(normal,micro);
	return Outcrop(tint*(1.-clamp(.69*pit,-.12,.46)),micro*2.43,albedo.a,clamp(pit,0.,.61));
}

Outcrop cliff_surface(vec3 p,vec3 normal,vec3 dx,vec3 dy,float bend,float grit,
		sampler2DArray colours,sampler2DArray relief,vec3 layers){
	// A second, reversed stratum crosses the upright cracks at a different
	// scale. The mask follows broad erosion and never follows the camera.
	Outcrop first=cliff_layer(p,normal,dx,dy,bend,grit,colours,relief,layers);
	vec3 q=-.681*p+vec3(8.18,6.51,-9.71);
	Outcrop other=cliff_layer(q,normal,-dx*.681,-dy*.681,grit,bend,colours,relief,layers);
	vec2 projection=vec2(p.x*.83+p.z*.62,p.y*.79-p.z*.27+p.x*.09);
	float erosion=textureLod(cloud_cells,projection*.082,1.).r;
	float blend=smoothstep(.31,.74,.73*erosion+.41*bend-.14*grit);
	float gain=inversesqrt(max(1e-6,1.-1.46*blend*(1.-blend)));
	vec3 tint=mix(first.tint,other.tint,blend);
	return Outcrop(tint,mix(first.slope,-other.slope,blend)*gain,
		mix(first.roughness,other.roughness,blend),mix(first.occlusion,other.occlusion,blend));
}

// Broken faces from tools/crag.py: XY of the normal, tone of each block and the
// open sky in its recesses. One square covers 12 m and is read at two sizes, so
// large slabs stay visible after the small ones are too fine to draw.
global uniform sampler2D crag_map : repeat_enable, filter_linear_mipmap_anisotropic;
float block_hash(vec2 id){
	uvec2 v=uvec2(ivec2(id));
	uint n=(v.x*2891336453u)^(v.y*747796405u);
	n=((n>>16u)^n)*2246822519u;
	return float((n>>16u)^n)*2.3283064e-10;
}
vec4 crag_at(vec2 at,vec2 dx,vec2 dy,vec2 bend,float span,float ratio){
	vec4 fine=textureGrad(crag_map,at/span+bend,dx/span,dy/span);
	vec2 turned=vec2(at.x+.21*at.y,at.y-.21*at.x)/(span*ratio)+bend*.4+.37;
	vec4 broad=textureGrad(crag_map,turned,dx/(span*ratio),dy/(span*ratio));
	fine.xy-=.5;
	broad.xy=mat2(vec2(1.,.21),vec2(-.21,1.))*(broad.xy-.5);
	return vec4(fine.xy+broad.xy*.95,.55*fine.z+.45*broad.z-.44,1.-fine.w*mix(1.,broad.w,.7));
}
// Canyon walls are a stack of beds. Hard sandstone stands out over soft shale,
// so each contact is either a sunlit ledge or a lip with shade below it. Filter
// by the size of a pixel, which keeps the ledges at any distance they can show.
struct Beds {
	vec3 slope;
	float shade;
	float tone;
};
// X is how far a bed stands out, Y its change with height and Z the shade below
// a lip.
vec3 bed_line(float level,float size,float footprint){
	float v=level/size;
	float id=floor(v);
	float f=v-id;
	float here=block_hash(vec2(id,size*31.));
	float over=block_hash(vec2(id+1.,size*31.));
	float w=clamp(.09+1.3*footprint/size,.09,1.);
	float t=clamp((f-1.+w)/w,0.,1.);
	float s=t*t*(3.-2.*t);
	float under=max(0.,over-here)*smoothstep(1.-w-.42,1.-.6*w,f)*(1.-.8*s);
	return vec3(mix(here,over,s)-.5,(over-here)*6.*t*(1.-t)/(w*size),under)
		*(1.-smoothstep(.30,.95,footprint/size));
}
Beds canyon_beds(vec3 p,float level,vec3 normal,float footprint,vec3 dx,vec3 dy){
	float upright=1.-smoothstep(.55,.90,abs(normal.y));
	if(upright<=0.)return Beds(vec3(0.),0.,0.);
	// Falls and gullies wear the ledges back in places.
	// Both coordinates mix X and Z, so a wall may turn any way without a seam.
	vec2 run=vec2(p.x+.6*p.z,.8*p.z-.5*p.x);
	vec4 wear=textureLod(cloud_cells,vec2(run.x*.0047,level*.0031+run.y*.0037),2.);
	vec4 chip=textureLod(cloud_cells,vec2(run.x*.043,level*.019+run.y*.031),2.);
	float keep=mix(.35,1.25,smoothstep(.38,.62,wear.r+.35*(chip.r-.5)));
	float bent=level+.9*(chip.g-.5)+3.1*(wear.g-.5);
	vec3 total=vec3(0.);
	for(int i=0;i<2;i++)
		total+=bed_line(bent+3.7*float(i),i==0?7.3:1.9,footprint)*(i==0?vec3(1.,1.75,1.):vec3(1.,.42,.75));
	total*=keep;
	// Tall slabs have come away between the beds. Their edges run with the joints.
	// They are drawn from the side the wall faces. Ribs swing it back and forth
	// between two sides, so near the diagonal both are read and blended.
	vec2 bend=vec2(wear.b-.5,chip.b-.5)*vec2(.12,.05);
	float east=smoothstep(-.10,.10,abs(normal.x)-abs(normal.z));
	vec4 slab=vec4(0.);
	vec3 slope=vec3(0.);
	for(int i=0;i<2;i++){
		float part=i==0?east:1.-east;
		if(part<=0.)continue;
		vec3 side=i==0?vec3(0.,0.,1.):vec3(1.,0.,0.);
		vec4 face=crag_at(vec2(dot(p,side)+.09*level,level*.72),vec2(dot(dx,side),dx.y*.72),vec2(dot(dy,side),dy.y*.72),bend,15.,3.7);
		slab+=part*face;
		slope+=part*face.x*2.1*side;
	}
	slope.y=slab.y*1.6-clamp(total.y,-1.5,1.5);
	slope-=normal*dot(normal,slope);
	return Beds(slope*upright,clamp(1.25*total.z+.85*slab.w,0.,.86)*upright,
		(.62*total.x+.75*slab.z)*mix(.45,1.,upright));
}
