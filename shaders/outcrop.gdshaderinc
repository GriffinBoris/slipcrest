// The 2.7 m sandstone scan follows the dominant face of the outcrop.
// Blend projections near corners and carry bedding through adjacent meshes.
struct Outcrop {
	vec3 tint;
	vec3 slope;
	float roughness;
	float occlusion;
};

Outcrop cliff_layer(vec3 p,vec3 normal,vec3 dx,vec3 dy,float bend,float grit){
	vec3 axis=normal*normal;
	axis*=axis;
	axis/=max(.0001,axis.x+axis.y+axis.z);
	vec3 uvw=(p+vec3(.44*bend,.17*bend+.058*grit,-.39*bend))/2.7;
	dx/=2.7;
	dy/=2.7;
	vec4 albedo=vec4(0.);
	vec3 micro=vec3(0.);
	float pit=0.;
	if(axis.x>.002){
		vec3 at=vec3(uvw.zy,CLIFF);
		vec4 n=textureGrad(relief_map,at,dx.zy,dy.zy);
		albedo+=axis.x*textureGrad(aggregate_map,at,dx.zy,dy.zy);
		micro.zy+=axis.x*(n.xy-.5);
		pit+=axis.x*(.64*(.49-n.b)+.85*(.94-n.a));
	}
	if(axis.y>.002){
		vec3 at=vec3(uvw.xz,CLIFF);
		vec4 n=textureGrad(relief_map,at,dx.xz,dy.xz);
		albedo+=axis.y*textureGrad(aggregate_map,at,dx.xz,dy.xz);
		micro.xz+=axis.y*(n.xy-.5);
		pit+=axis.y*(.64*(.49-n.b)+.85*(.94-n.a));
	}
	if(axis.z>.002){
		vec3 at=vec3(uvw.xy,CLIFF);
		vec4 n=textureGrad(relief_map,at,dx.xy,dy.xy);
		albedo+=axis.z*textureGrad(aggregate_map,at,dx.xy,dy.xy);
		micro.xy+=axis.z*(n.xy-.5);
		pit+=axis.z*(.64*(.49-n.b)+.85*(.94-n.a));
	}
	vec3 tint=mix(vec3(1.),strata_tint(albedo.rgb,CLIFF),.82);
	micro-=normal*dot(normal,micro);
	return Outcrop(tint*(1.-clamp(.69*pit,-.12,.46)),micro*2.43,albedo.a,clamp(pit,0.,.61));
}

Outcrop cliff_surface(vec3 p,vec3 normal,vec3 dx,vec3 dy,float bend,float grit){
	// A second, reversed stratum crosses the upright cracks at a different
	// scale. The mask follows broad erosion and never follows the camera.
	Outcrop first=cliff_layer(p,normal,dx,dy,bend,grit);
	vec3 q=-.681*p+vec3(8.18,6.51,-9.71);
	Outcrop other=cliff_layer(q,normal,-dx*.681,-dy*.681,grit,bend);
	vec2 projection=vec2(p.x*.83+p.z*.62,p.y*.79-p.z*.27+p.x*.09);
	float erosion=textureLod(cloud_cells,projection*.082,1.).r;
	float blend=smoothstep(.31,.74,.73*erosion+.41*bend-.14*grit);
	float gain=inversesqrt(1.-1.46*blend*(1.-blend));
	vec3 tint=mix(first.tint,other.tint,blend);
	return Outcrop(tint,mix(first.slope,-other.slope,blend)*gain,
		mix(first.roughness,other.roughness,blend),mix(first.occlusion,other.occlusion,blend));
}
