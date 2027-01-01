// The small relief of open ground, grown by tools/lumps.py. Loose sand carries
// weathered hollows with the ripples wind grew on them. Mud, firm flats and
// freshly broken banks carry clods. Both move real vertices, turn the light
// and cast their own short shadows.
uniform sampler2D hollow_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D clod_map : repeat_enable, filter_linear_mipmap_anisotropic;
const vec2 LUMP_TILE=vec2(7.6,2.7);   // Metres per tile of the hollows and the clods.
const float LUMP_DEPTH=.024;          // Height range as a share of the tile.
const float LUMP_GRADE=1.1;
const float MUD_CLODS=3.2;

struct Lumps {
	float high;
	vec2 grade;
	float sky;
	float cover;
};
// How strongly each field shows on ground no tire has touched. Traffic, water
// and rock leave it smooth, and loose sand slides smooth again on a steep face.
vec2 lump_cover(vec2 p,Land land,vec2 lean){
	float worked=mix(.10,.42,smoothstep(.30,.72,noise(p*.043+5.)));
	float broken=.30*smoothstep(.56,.80,noise(p*.071-9.));
	float hold=(1.-smoothstep(.24,.60,length(lean)))*(1.-land.wear);
	return hold*vec2(worked*land.soft.x,mix(broken*land.soft.x,.7,smoothstep(.1,.6,land.soft.z+land.soft.w)));
}
float lump_height(vec2 p,vec2 cover,float pitch){
	float h=0.;
	if(cover.x>.004)h+=cover.x*LUMP_TILE.x*(textureLod(hollow_map,p/LUMP_TILE.x,log2(max(1.,pitch*1024./LUMP_TILE.x))).r-.5);
	if(cover.y>.004)h+=cover.y*LUMP_TILE.y*(textureLod(clod_map,p/LUMP_TILE.y,log2(max(1.,pitch*1024./LUMP_TILE.y))).r-.5);
	return h*LUMP_DEPTH;
}
// Dry sand runs back into a soft pile. Peat and mud break into clods.
float crumble(Land land){
	return mix(.28,1.,smoothstep(.1,.5,land.soft.z+land.soft.w+.4*land.soft.y));
}
// The bank a tire has thrown up breaks into clods of its own. Mud is torn in the cut
// and over its steep edge as well, and its clods are thick.
float broken(Land land,float cut,float wall){
	float mud=smoothstep(.1,.6,land.soft.w);
	float torn=max(smoothstep(.001,.04,cut+.08*wall),.6*smoothstep(.02,.10,-cut));
	return mix(smoothstep(.001,.027,cut)*crumble(land),MUD_CLODS*torn,mud);
}
// The rise of the lumps.
float lump_lift(vec2 p,vec2 cover,float torn,float span,float pitch){
	if(span>38.)return 0.;
	cover=max(cover,vec2(0.,torn));
	return (1.-smoothstep(18.,38.,span))*lump_height(p,cover,pitch);
}
// Ripples are a finger deep. Let the hollows blur away before they can band.
Lumps lumps_at(vec2 p,vec2 cover,vec2 dx,vec2 dy,float blur){
	Lumps l=Lumps(0.,vec2(0.),1.,max(cover.x,cover.y));
	if(cover.x>.004){
		vec4 a=textureGrad(hollow_map,p/LUMP_TILE.x,dx*(blur/LUMP_TILE.x),dy*(blur/LUMP_TILE.x));
		l=Lumps(cover.x*LUMP_TILE.x*(a.r-.5),cover.x*(a.gb-.5),max(0.,1.-cover.x*(1.-a.a)),l.cover);
	}
	if(cover.y>.004){
		vec4 b=textureGrad(clod_map,p/LUMP_TILE.y,dx/LUMP_TILE.y,dy/LUMP_TILE.y);
		l.high+=cover.y*LUMP_TILE.y*(b.r-.5);
		l.grade+=cover.y*(b.gb-.5);
		l.sky*=1.-cover.y*(1.-b.a);
	}
	l.high*=LUMP_DEPTH;
	l.grade*=2.*LUMP_GRADE;
	return l;
}
// Look up-sun over the neighbouring lumps, as far as a pixel can tell them apart. The shadow map
// is too coarse for them.
float lump_shadow(vec2 p,vec2 cover,float high,vec3 sun,float pixel){
	float across_ground=length(sun.xz);
	if(sun.y<.02 || across_ground<.05)return 0.;
	vec2 ray=sun.xz/across_ground;
	float rise=sun.y/across_ground;
	float over=0.;
	for(int i=0;i<3;i++){
		float away=.03*pow(2.7,float(i));
		float gain=(lump_height(p+ray*away,cover,max(.4*away,pixel))-high)/away-rise;
		over=max(over,gain);
	}
	return smoothstep(0.,.16,over);
}
