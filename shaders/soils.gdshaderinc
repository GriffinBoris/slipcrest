// Close pictures of the materials. Each skin holds how its scan differs from
// its own average, so the survey keeps the colour of the whole.
uniform sampler2DArray estuary_map : repeat_enable, filter_linear_mipmap_anisotropic;
struct Skin {
	vec3 tint;
	vec2 slope;
	float high;
	float shade;
	float rough;
};

const Skin PLAIN=Skin(vec3(1.),vec2(0.),.5,0.,.86);

// Two turned projections of one scan, joined where the higher stone wins. The mean is the open
// sky over the whole scan. With any other one the ground changes its brightness where the scan ends.
Skin join_scan(vec4 col,vec4 col2,vec4 n,vec4 m,float blend,float mean){
	float f=smoothstep(.075,.925,blend+(m.b-n.b)*1.67*blend*(1.-blend));
	float gain=inversesqrt(max(1e-6,1.-1.6*f*(1.-f)));
	float high=mix(n.b,m.b,f),open=mix(n.a,m.a,f);
	vec3 tint=vec3(1.)+(mix(col.rgb,col2.rgb,f)-1.)*gain;
	return Skin(max(vec3(.13),tint),mix(n.xy-.5,transpose(drift_turn)*(m.xy-.5),f)*gain,high,
		clamp(.72*(.49-high)+1.1*(mean-open),-.09,.64),mix(col.a,col2.a,f));
}
// Stones, crust and blocks lie where rubble() raises them.
Skin stone_skin(vec2 p,float layer,vec2 dx,vec2 dy){
	float size=layer==GRAVEL?SCAN.x:layer==CRUST?SCAN.y:SCAN.z;
	Warp w=warp_at(p);
	vec3 u=vec3(w.a/size,layer),v=vec3(w.b/size+vec2(.39,.14),layer);
	vec2 ax=dx/size,ay=dy/size,bx=drift_turn*ax*.847,by=drift_turn*ay*.847;
	vec4 col=textureGrad(aggregate_map,u,ax,ay),col2=textureGrad(aggregate_map,v,bx,by);
	col.rgb=strata_tint(col.rgb,layer);
	col2.rgb=strata_tint(col2.rgb,layer);
	Skin s=join_scan(col,col2,textureGrad(relief_map,u,ax,ay),textureGrad(relief_map,v,bx,by),w.blend,layer==GRAVEL?.830:layer==CRUST?.751:.801);
	s.slope*=2.05;
	return s;
}
vec3 estuary_tint(vec3 value){
	vec3 albedo=clamp(value/.42,vec3(.17),vec3(2.22));
	return mix(albedo,albedo*albedo,.73);
}
// Turf, litter and mud follow no relief of their own, only the hummocks.
Skin soft_skin(vec2 p,float layer,float size,vec2 dx,vec2 dy,float blend){
	vec2 a=p/size,b=drift_turn*p*(.71/size)+.37;
	vec2 ax=dx/size,ay=dy/size,bx=drift_turn*ax*.71,by=drift_turn*ay*.71;
	vec4 col=textureGrad(estuary_map,vec3(a,layer),ax,ay),col2=textureGrad(estuary_map,vec3(b,layer),bx,by);
	col.rgb=estuary_tint(col.rgb);
	col2.rgb=estuary_tint(col2.rgb);
	Skin s=join_scan(col,col2,textureGrad(estuary_map,vec3(a,layer+1.),ax,ay),
		textureGrad(estuary_map,vec3(b,layer+1.),bx,by),blend,layer<1.?.786:layer<3.?.835:.477);
	s.slope*=1.72;
	s.rough=.86;
	return s;
}
