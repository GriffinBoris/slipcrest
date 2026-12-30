// The small relief of open ground, grown by tools/lumps.py. Loose sand carries
// weathered hollows with the ripples wind grew on them. Mud, firm flats and
// freshly broken banks carry clods. Both move real vertices, turn the light
// and cast their own short shadows.
uniform sampler2D hollow_map : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D clod_map : repeat_enable, filter_linear_mipmap_anisotropic;
const vec2 LUMP_TILE=vec2(7.6,2.7);   // Metres per tile of the hollows and the clods.
const float LUMP_DEPTH=.024;          // Height range as a share of the tile.
const float LUMP_GRADE=1.1;

struct Lumps {
	float high;
	vec2 grade;
	float sky;
	float cover;
};
// How strongly each field shows on ground no tire has touched. Open is zero on
// a prepared road. Prepared yards, salt and washed beach stay smooth.
vec2 lump_cover(vec2 p,vec2 zone,float open){
	open*=(1.-playa(p))*(1.-.94*yard(p));
	if(open<=0.)return vec2(0.);
	float worked=mix(.36,1.22,smoothstep(.30,.72,noise(p*.043+5.)));
	float broken=.85*smoothstep(.56,.80,noise(p*.071-9.));
	if(p.y< -1960.){
		float dry=smoothstep(5.,30.,zone.y)*(1.-smoothstep(.05,.42,abs(zone.x)));
		return open*vec2(worked*dry,mix(broken*dry,.8,smoothstep(.10,.55,zone.x)));
	}
	return open*vec2(worked,broken);
}
float lump_height(vec2 p,vec2 cover,float pitch){
	float h=0.;
	if(cover.x>.004)h+=cover.x*LUMP_TILE.x*(textureLod(hollow_map,p/LUMP_TILE.x,log2(max(1.,pitch*1024./LUMP_TILE.x))).r-.5);
	if(cover.y>.004)h+=cover.y*LUMP_TILE.y*(textureLod(clod_map,p/LUMP_TILE.y,log2(max(1.,pitch*1024./LUMP_TILE.y))).r-.5);
	return h*LUMP_DEPTH;
}
// Loose sand slides smooth again on a steep face.
float lump_hold(vec2 slope){return 1.-smoothstep(.24,.60,length(slope));}
// Dry sand runs back into a soft pile. Peat and mud hold together and break
// into clods. X of the coastal material is the woodland floor.
float crumble(float grove){
	return mix(.28,1.,smoothstep(.05,.40,grove));
}
// What the mesh, the stones and the grass rise by. Cover is the untouched
// ground, and the bank a tire has thrown up breaks into clods of its own.
float lump_lift(vec2 p,vec2 cover,float cut,float grove,float span,float pitch){
	if(span>38.)return 0.;
	cover=max(cover,vec2(0.,smoothstep(.001,.027,cut)*crumble(grove)));
	return (1.-smoothstep(18.,38.,span))*lump_height(p,cover,pitch);
}
// The same rise for a stone or a blade, which has no slope of its own yet.
float lump_rise(vec2 p,float open,float cut,float span){
	if(span>38.)return 0.;
	vec2 zone=p.y< -1960.?coast_material(textureLod(region_layers,coast_uv(p),0.)):vec2(0.);
	vec2 e=vec2(1.54,0.);
	vec2 slope=vec2(base(p-e.xy)-base(p+e.xy),base(p-e.yx)-base(p+e.yx))/(2.*e.x);
	float clean=(1.-smoothstep(.001,.017,abs(cut)))*(1.-pressure_at(p));
	return lump_lift(p,lump_cover(p,zone,open)*lump_hold(slope)*clean,cut,zone.x,span,cell_pitch*max(.25,span*.02/cell_pitch));
}
Lumps lumps_at(vec2 p,vec2 cover,vec2 dx,vec2 dy){
	Lumps l=Lumps(0.,vec2(0.),1.,max(cover.x,cover.y));
	if(cover.x>.004){
		vec4 a=textureGrad(hollow_map,p/LUMP_TILE.x,dx/LUMP_TILE.x,dy/LUMP_TILE.x);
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
// Look up-sun over the neighbouring lumps. The shadow map is too coarse for them.
float lump_shadow(vec2 p,vec2 cover,float high,vec3 sun){
	float across_ground=length(sun.xz);
	if(sun.y<.02 || across_ground<.05)return 0.;
	vec2 ray=sun.xz/across_ground;
	float rise=sun.y/across_ground;
	float over=0.;
	for(int i=0;i<3;i++){
		float away=.03*pow(2.7,float(i));
		float gain=(lump_height(p+ray*away,cover,.4*away)-high)/away-rise;
		over=max(over,gain);
	}
	return smoothstep(0.,.16,over);
}
