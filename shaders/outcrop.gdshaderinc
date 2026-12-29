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
	vec3 tint=layers.x==CLIFF?strata_tint(albedo.rgb,CLIFF):clamp(pow(albedo.rgb/.42,vec3(1.78)),vec3(.13),vec3(2.85));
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
	float gain=inversesqrt(1.-1.46*blend*(1.-blend));
	vec3 tint=mix(first.tint,other.tint,blend);
	return Outcrop(tint,mix(first.slope,-other.slope,blend)*gain,
		mix(first.roughness,other.roughness,blend),mix(first.occlusion,other.occlusion,blend));
}

// Joints split massive rock into leaning columns, and each column breaks at its
// own levels. Every block keeps one tilt, so light separates neighbours before
// their cracks are wide enough to see. XYZ is a world slope, W the crack.
float block_hash(vec2 id){
	uvec2 v=uvec2(ivec2(id));
	uint n=(v.x*2891336453u)^(v.y*747796405u);
	n=((n>>16u)^n)*2246822519u;
	return float((n>>16u)^n)*2.3283064e-10;
}
vec4 joint_course(vec2 at,vec2 size,vec2 warp,float footprint){
	float u=at.x/size.x+warp.x;
	float column=floor(u);
	float stagger=block_hash(vec2(column,71.));
	float v=at.y/(size.y*(.68+.7*stagger))+stagger*7.+warp.y;
	vec2 id=vec2(column,floor(v));
	vec2 cell=vec2(u-column,v-id.y)-.5;
	vec2 gap=(.5-abs(cell))*size;
	// Most joints are tight or healed. A few have weathered wide open.
	vec2 seam=vec2(block_hash(id+vec2(step(0.,cell.x),19.)),block_hash(id+vec2(43.,step(0.,cell.y))));
	vec2 open=.25*smoothstep(vec2(.34,.46),vec2(1.),seam)+.004;
	vec2 bevel=1.-smoothstep(vec2(0.),open*1.7+footprint,gap);
	bevel*=open/(open+.6*footprint);
	vec2 tilt=vec2(block_hash(id+7.),block_hash(id-13.))-.5;
	return vec4(tilt*.54+sign(cell)*bevel*.66,max(bevel.x,bevel.y),block_hash(id+31.)-.5);
}
struct Joints {
	vec3 slope;
	float crack;
	float tone;
};
Joints rock_joints(vec3 p,vec3 normal,vec3 dx,vec3 dy){
	float footprint=max(length(dx),length(dy));
	vec3 n=abs(normal);
	vec3 a=n.x>n.z?vec3(0.,.13,1.):vec3(1.,.13,0.);
	vec3 b=n.y>.80?(n.x>n.z?vec3(1.,0.,0.):vec3(0.,0.,1.)):vec3(0.,1.,0.);
	// The beds dip seaward and the columns lean across them.
	vec2 at=vec2(dot(p,a),dot(p,b));
	at=vec2(at.x-.27*at.y,at.y+.31*at.x);
	vec4 mass=textureLod(cloud_cells,at*.0061,3.);
	vec2 warp=(mass.rg-.5)*3.7;
	float weathered=smoothstep(.47,.66,textureLod(cloud_cells,at*.021+.4,3.).r);
	vec4 broad=joint_course(at,vec2(3.7,6.1),warp,footprint)*(1.-smoothstep(.7,2.3,footprint));
	vec4 small=joint_course(at+11.7,vec2(1.13,2.27),warp*2.6,footprint)*(1.-smoothstep(.16,.62,footprint))*(.12+.62*weathered);
	vec2 slope=broad.xy+small.xy;
	return Joints(a*slope.x+b*slope.y,clamp(broad.z+small.z,0.,1.),broad.w+small.w);
}
