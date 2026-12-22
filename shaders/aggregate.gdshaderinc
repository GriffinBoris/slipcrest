// Pixel shading for the scanned ground. Geometry uses the same projection
// and layer weights. Only detail finer than the mesh is approximated here.
struct Aggregate {
	vec3 colour;
	vec2 slope;
	float roughness;
	float shade;
};

Aggregate ground_light(vec2 p,Bed b,vec2 dx,vec2 dy,float dist,vec3 sun){
	float stain=noise(p*.184+vec2(4.8,3.))-.5;
	float fines=noise(p*2.75+.68*stain)-.5;
	float polish=b.pressed;
	vec3 base_colour=mix(vec3(.203,.150,.109),vec3(.230,.128,.073),b.ore);
	if(b.layer==CLAY)base_colour=vec3(.308,.150,.081);
	if(b.layer==CRUST)base_colour=vec3(.744,.615,.452);
	base_colour*=1.+.33*stain+.19*fines;
	base_colour*=1.-.49*polish;
	Aggregate result=Aggregate(base_colour,vec2(0.),.87-.139*polish,0.);
	float fade=1.-smoothstep(43.,118.,dist);
	if(fade<=0.)return result;
	BedsUV uv=project_bed(p,b);
	float a=1./metres(b.layer);
	float c=.847/metres(uv.second);
	vec2 bx=drift_turn*dx*c;
	vec2 by=drift_turn*dy*c;
	vec3 u=vec3(uv.a,b.layer);
	vec3 v=vec3(uv.b,uv.second);
	vec4 n=textureGrad(relief_map,u,dx*a,dy*a);
	vec4 m=textureGrad(relief_map,v,bx,by);
	vec4 col=textureGrad(aggregate_map,u,dx*a,dy*a);
	vec4 col2=textureGrad(aggregate_map,v,bx,by);
	float f=bed_mix(uv,n.b,m.b);
	// Rotate the second normal back into XZ. Preserve contrast through
	// the blend and let well-travelled, packed gravel catch less relief.
	float gain=inversesqrt(1.-1.71*f*(1.-f));
	vec2 nxy=mix(n.xy-.5,transpose(drift_turn)*(m.xy-.5),f);
	float press=1.-.47*polish;
	result.slope=nxy*(2.05*gain*fade*press);
	float ao=mix(n.a,m.a,f);
	float h=mix(n.b,m.b,f);
	float pit=clamp((.49-h)*.72+(.881-ao)*1.16,-.09,.64);
	vec3 ratio=mix(strata_tint(col.rgb,b.layer),strata_tint(col2.rgb,uv.second),f);
	if(b.layer==CRUST){
		// Thin chalky tops, with warm dust and oxide in the open fissures.
		ratio=mix(ratio,vec3(dot(ratio,vec3(.24,.62,.14))),.68);
		ratio*=mix(vec3(.88,.706,.47),vec3(1.07,1.11,1.16),smoothstep(.14,.68,h));
	}
	float glancing=0.;
	if(dist<19. && sun.y>.01){
		// Sample up-sun over a grain and its neighbour. Lower sun and
		// colder cavities produce a longer, more visible contact shadow.
		vec2 ray=sun.xz/max(.27,length(sun.xz));
		float lod=log2(max(1.,sqrt(abs(dx.x*dy.y-dx.y*dy.x))*2048.*a));
		vec2 r=ray*.012;
		float rise1=textureLod(relief_map,u+vec3(r*a,0.),lod+.5).b-n.b;
		float rise2=textureLod(relief_map,v+vec3(drift_turn*r*c,0.),lod+.5).b-m.b;
		float rise=mix(rise1,rise2,f)-sun.y*.29;
		glancing=clamp(rise*1.87,0.,.63)*(1.-smoothstep(9.,19.,dist));
	}
	float shade=clamp(pit*.59+.81*glancing,-.063,.66)*press;
	ratio=vec3(1.)+(ratio-1.)*(gain*.824*press);
	result.colour=base_colour*mix(vec3(1.),max(vec3(.13),ratio)*(1.-shade),fade);
	result.shade=clamp(fade*(pit+glancing*.73),0.,.68);
	float rough=mix(col.a,col2.a,f);
	result.roughness+=fade*clamp((rough-.791)*.64,-.21,.124);
	return result;
}
