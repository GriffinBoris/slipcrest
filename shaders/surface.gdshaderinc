#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/coast.gdshaderinc"
uniform sampler2D height_tex : repeat_enable, filter_linear;
uniform sampler2D flow_tex : repeat_enable, filter_linear;
uniform sampler2D drift_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D relief_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D loam_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D weather : repeat_enable, filter_linear;
uniform sampler2D horizon_tex : repeat_enable, filter_linear;
uniform sampler2DArray cuts : repeat_disable, filter_linear;
uniform sampler2DArray substrate_grid : repeat_disable, filter_linear;
uniform sampler2DArray density_grid : repeat_disable, filter_linear;
uniform sampler2D track_layers : repeat_disable, filter_nearest;
uniform ivec4 track_origin;
uniform float patch_count;
uniform sampler2DArray distant_cuts : repeat_disable, filter_linear;
uniform float distant_count;
uniform vec2 patch_center;
uniform int climate;
uniform vec2 evening;
uniform sampler2D park_height : repeat_disable, filter_linear;
uniform sampler2D park_light : repeat_disable, filter_linear;
uniform sampler2D twilight_tex : repeat_enable, filter_linear;
uniform vec2 phase;
uniform float cell_pitch;
vec3 weather_at(vec2 p){
	// At the seaward blend, a hardware-filtered seed map can move the
	// slope by a centimetre. Interpolate the four displacement controls
	// with full precision here, including the wrapped edge.
	if(p.y < -1320. && p.y > -1960. && textureSize(weather,0).x>1){
		vec2 q=p/64.;
		vec2 f=fract(q);
		ivec2 a=ivec2(floor(q))&ivec2(255);
		ivec2 b=(a+ivec2(1))&ivec2(255);
		return mix(mix(texelFetch(weather,a,0).xyz,texelFetch(weather,ivec2(b.x,a.y),0).xyz,f.x),
		           mix(texelFetch(weather,ivec2(a.x,b.y),0).xyz,texelFetch(weather,b,0).xyz,f.x),f.y);
	}
	return textureLod(weather,(p+32.)/16384.,0.).xyz;
}
float park_mix(vec2 p){
	vec2 d=p-vec2(12288.,0.);
	float edge=max(max(d.x,abs(d.y)),755.+(-d.x-866.)*(267./156.));
	return 1.-smoothstep(755.,1022.,edge);
}
vec2 park_uv(vec2 p){
	return (p-vec2(12288.,0.)+1024.5)/vec2(2048.,7168.);
}
// Second atlas section. Topography is signed relief relative to the erg.
// Blue records bedrock exposure, alpha an inverse trail distance.
vec2 sundial_uv(vec2 p){
	return (p+vec2(2049.,5633.))/vec2(4096.,14336.);
}
bool in_canyon(vec2 p){
	return all(lessThan(abs(p-vec2(0.,512.)),vec2(2044.)));
}
vec2 sundial(vec2 p){
	return in_canyon(p)?textureLod(park_light,sundial_uv(p),0.).ba:vec2(0.);
}
float canyon_height(vec2 p){
	if(!in_canyon(p) || (abs(p.x)<270. && p.y> -280. && p.y<270.))return 0.;
	return textureLod(park_height,sundial_uv(p),0.).r*511.9921875-256.;
}
vec4 geology(vec2 p){
	float weight=park_mix(p);
	float occ=0.;
	float gold=climate==1?1.:0.;
	if(climate==4)gold=evening.x*(1.-evening.y);
	if(p.y < -1536.){
		vec4 reach=textureLod(park_light,coast_uv(p),0.);
		vec2 depths=min(vec2(1.),reach.rg*reach.rg*18.926);
		float cover=mix(depths.r,depths.g,gold);
		if(p.y> -1960.){
			vec2 uv=(p+weather_at(p).xy+2.)/16384.;
			float far_shade=textureLod(horizon_tex,uv,0.).r;
			if(gold>0.)far_shade=mix(far_shade,textureLod(twilight_tex,uv,0.).r,gold);
			cover=mix(cover,far_shade,smoothstep(-1960.,-1536.,p.y));
		}
		return vec4(cover,clamp(-coast_material(reach).x,0.,1.),0.,0.);
	}
	float interior=1.-smoothstep(1710.,2038.,max(abs(p.x),abs(p.y-512.)));
	if(weight<1. && interior<1.){
		vec2 uv=(p+weather_at(p).xy+2.)/16384.;
		occ=textureLod(horizon_tex,uv,0.).r;
		if(gold>0.)occ=mix(occ,textureLod(twilight_tex,uv,0.).r,gold);
	}
	if(interior>0.){
		vec4 strata=textureLod(park_light,sundial_uv(p),0.);
		vec2 depths=min(vec2(1.),strata.rg*strata.rg*18.926);
		return vec4(mix(occ,mix(depths.r,depths.g,gold),interior),strata.b,0.,strata.a);
	}
	vec3 data=vec3(occ,0.,0.);
	if(weight>0.){
		vec4 local=textureLod(park_light,park_uv(p),0.);
		data=mix(data,vec3(mix(local.r,local.g,gold),local.ba),weight);
	}
	return vec4(data,0.);
}
float undisturbed(vec2 p){
	// Generate() keeps all four vertices of every 64 m cell inside
	// this footprint on the original survey, regardless of seed.
	if(max(abs(p.x),abs(p.y-512.))<=1600.)
		return textureLod(height_tex,(p+2.)/16384.,0.).r*511.9921875-128.;
	float weight=park_mix(p);
	float local=0.;
	if(weight>0.){
		local=textureLod(park_height,park_uv(p),0.).r*511.9921875-128.;
		if(weight>=1.)return local;
	}
	vec3 delta=weather_at(p);
	if(p.y < -1320. && p.y > -1960.){
		vec2 q=(p+delta.xy)*.25;
		vec2 f=fract(q);
		ivec2 a=ivec2(floor(q))&ivec2(4095);
		ivec2 b=(a+ivec2(1))&ivec2(4095);
		float h=mix(mix(texelFetch(height_tex,a,0).r,texelFetch(height_tex,ivec2(b.x,a.y),0).r,f.x),
		            mix(texelFetch(height_tex,ivec2(a.x,b.y),0).r,texelFetch(height_tex,b,0).r,f.x),f.y);
		return h*511.9921875-128.+delta.z;
	}
	return mix(textureLod(height_tex,(p+delta.xy+2.)/16384.,0.).r*511.9921875-128.+delta.z,local,weight);
}
float yard(vec2 p){
	vec2 d=p-(p.x<0.?vec2(-214.,-238.):vec2(338.,370.));
	return (p.x<0.?1.:.79)*(1.-smoothstep(p.x<0.?39.:36.,69.,length(d)));
}
#include "res://shaders/basin.gdshaderinc"
float coast_base(vec2 p){
	return p.y<= -3072.?-24.:textureLod(park_height,coast_uv(p),0.).r*255.99609375-96.;
}
float base(vec2 p){
	if(p.y < -1536.){
		if(p.y<= -3072.)return -24.;
		float coast=coast_base(p);
		if(p.y<= -1960.)return coast;
		return mix(coast,undisturbed(p),smoothstep(-1960.,-1536.,p.y));
	}
	float h=undisturbed(p)+canyon_height(p);
	if(haul_roads && abs(p.x-149.)<94. && abs(p.y+123.)<174.)return basin_height(p,h);
	if(abs(p.x)<12. && p.y>30. && p.y<65.){
		float rise=.55*smoothstep(30.,42.,p.y)*(1.-smoothstep(53.,65.,p.y));
		return h+rise*(1.-smoothstep(4.,12.,abs(p.x)));
	}
	if(p.x<-536.||p.x>426.||p.y< -326.||p.y>810.||(p.x>=-120.&&p.x<=249.))return h;
	vec2 site=p.x<0.?vec2(-214.,-238.):vec2(338.,370.);
	float d=distance(site,p);
	if(d<88.)return mix(undisturbed(site),h,smoothstep(43.,88.,d));
	vec2 off=p-vec2(-484.,390.);
	if(abs(off.x)<52. && off.y> -30. && off.y<420.){
		float lane=(1.-smoothstep(11.,52.,abs(off.x)))*smoothstep(-30.,12.,off.y)*(1.-smoothstep(365.,420.,off.y));
		float section=clamp(floor((off.y-18.)/57.),0.,5.);
		float y=off.y-18.-section*57.;
		float lip=smoothstep(0.,16.,y)*(1.-smoothstep(16.,27.,y));
		float land=smoothstep(27.,38.,y)*(1.-smoothstep(38.,56.,y));
		return mix(h,undisturbed(vec2(-484.,390.))+(lip+.67*land)*(2.9+.34*section),lane);
	}
	return h;
}
// Texture arrays are recycled on the CPU. Only read an explicitly mapped
// world tile. Clamping an invalid layer or wrapping a coordinate would
// project a previous skid down a row of unrelated sand.
float track_layer(ivec2 at,int count,int row){
	if(any(lessThan(at,ivec2(0))) || any(greaterThanEqual(at,ivec2(count))))return -1.;
	return texelFetch(track_layers,at+ivec2(0,row),0).r-1.;
}
vec3 patch_uv(vec2 p){
	vec2 at=p/(cell_pitch*128.);
	float layer=track_layer(ivec2(floor(at))-track_origin.xy,int(patch_count),0);
	return vec3((fract(at)*128.+.5)/129.,layer);
}
float pressure_at(vec2 p){
	vec3 uv=patch_uv(p);
	return uv.z<0.?0.:textureLod(density_grid,uv,0.).r;
}
float coverage(vec2 p){
	// Fade into the coarser layer before the edge of the high resolution window.
	vec2 d=abs(p-patch_center);
	float border=max(d.x,d.y)/(cell_pitch*128.*patch_count);
	return 1.-smoothstep(.357,.451,border);
}
float distant_coverage(vec2 p){
	vec2 d=abs(p-patch_center);
	return 1.-smoothstep(.365,.455,max(d.x,d.y)/(cell_pitch*256.*distant_count));
}
float offset(vec2 p){
	float weight=coverage(p);
	float near_cut=0.;
	if(weight>0.){
		vec3 uv=patch_uv(p);
		if(uv.z>=0.)near_cut=textureLod(cuts,uv,0.).r;
		if(weight>=1.)return near_cut;
	}
	float outer=distant_coverage(p);
	if(outer<=0.)return 0.;
	// Align to the centre of each 4x4 block of original samples.
	vec2 at=(p-1.5*cell_pitch)/(cell_pitch*256.);
	float layer=track_layer(ivec2(floor(at))-track_origin.zw,int(distant_count),int(patch_count));
	float far_cut=0.;
	if(layer>=0.){
		vec3 uv=vec3((fract(at)*64.+.5)/65.,layer);
		far_cut=textureLod(distant_cuts,uv,0.).r*outer;
	}
	return mix(far_cut,near_cut,weight);
}

// An integer hash stays stable across the many kilometres of moving clipmap.
float grain(vec2 i){
	uvec2 v=uvec2(ivec2(i));
	uint n=(v.x*2891336453u)^(v.y*747796405u);
	n=((n>>16u)^n)*2246822519u;
	n=((n>>13u)^n)*3266489917u;
	return float((n>>16u)^n)*2.3283064e-10;
}
float noise(vec2 p){
	vec2 i=floor(p);
	vec2 f=smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(grain(i),grain(i+vec2(1.,0.)),f.x),
	           mix(grain(i+vec2(0.,1.)),grain(i+vec2(1.)),f.x),f.y);
}
const vec2 across=vec2(.934,.357);
const vec2 downwind=vec2(-.357,.934);
vec2 wind(vec2 p){
	return vec2(dot(p,across),dot(p,downwind))+phase;
}

// Match Sand.sheet in the contact solver. The high-frequency optical grain
// sits on this softer layer, which actually moves the hubs and suspension.
float playa(vec2 p){
	if(p.x>11360.)return 1.-smoothstep(33.,109.,max(abs(p.x-11469.),abs(p.y)-620.));
	vec2 q=(p+vec2(910.,545.))*vec2(.69,1.);
	q.y+=q.x*.13;
	return 1.-smoothstep(67.,145.,length(q));
}
// Match Sand.wind_bed down to the half texel. R stores elevation in
// 1.25 mm increments. GB are the derivatives of that surface, A is
// shelter measured by following the terrain in eight directions.
float relief_gain(vec2 p){
	if(p.y < -1960.){
		vec2 zone=coast_material(textureLod(park_light,coast_uv(p),0.));
		return (1.-.98*smoothstep(.03,.82,abs(zone.x)))*smoothstep(-12.,46.,zone.y);
	}
	vec2 q=mod(p+8192.,16384.)-8192.;
	float edge=max(abs(q.x),abs(q.y-174.)-420.);
	vec2 d0=abs(q-vec2(1130.,928.));
	vec2 d1=abs(q-vec2(-828.,-1104.));
	vec2 d2=abs(q-vec2(-1990.,2106.));
	vec2 d3=abs(q-vec2(-5216.,7240.));
	vec2 d4=abs(q-vec2(44.,1148.));
	float pad=min(min(max(d0.x,d0.y),max(d1.x,d1.y)),
	              min(max(d2.x,d2.y),min(max(d3.x,d3.y),max(d4.x,d4.y))));
	pad=min(pad,max(abs(q.x),abs(q.y)));
	return smoothstep(2.8,8.5,pad)*mix(.18,1.,smoothstep(2.6,6.7,edge))*(1.-park_mix(p))*(1.-playa(p));
}
// Same two world-wrapped noise bands as Sand.flow_at. RG bends the
// wind, B accumulates mobile sand and A exposes the older banks.
vec4 flow_at(vec2 p){
	vec2 uv=(p+vec2(2.3,-1.7)*phase)/16384.;
	vec2 a=vec2(41.*uv.x+17.*uv.y,41.*uv.y-17.*uv.x);
	vec2 b=vec2(13.*uv.x-8.*uv.y,13.*uv.y+8.*uv.x);
	vec4 gust=textureLod(flow_tex,a+.5/256.,0.);
	vec4 front=textureLod(flow_tex,b+.5/256.,0.);
	vec2 q=mod(p+8192.,16384.)-8192.;
	float edge=max(abs(q.x),abs(q.y-174.)-420.);
	return (gust*1.42+front*1.04-1.23)*smoothstep(5.,17.,edge)*(1.-park_mix(p));
}
vec4 relief_sample(vec2 p,float lod){
	float gain=relief_gain(p)*(1.-.94*yard(p));
	if(gain<=0. || (p.y< -1960. && gain<.0201))return vec4(0.);
	vec4 flow=flow_at(p);
	vec2 d=vec2(2.2*flow.r+.44*flow.b,2.65*flow.g-.38*flow.a);
	vec2 at=(p+phase+d)/16384.;
	vec2 other=(p+phase+vec2(-d.y,d.x))/16384.;
	vec2 a=vec2(dot(at,vec2(479.,181.)),dot(at,vec2(-181.,479.)));
	vec2 b=vec2(dot(other,vec2(191.,147.)),dot(other,vec2(-151.,219.)));
	float deposit=clamp(1.+.69*flow.b-.47*flow.a,.21,1.36);
	float bank=clamp(.64+.59*flow.a-.18*flow.b,.14,1.18);
	vec4 hi=textureLod(relief_tex,a+.5/1024.,max(0.,lod));
	vec4 lo=textureLod(relief_tex,b+vec2(177.5,359.5)/1024.,max(0.,lod-.99));
	float swell=0.;
	vec2 slope=vec2(0.);
	if(haul_roads){
		// Keep the crosswind and slower warp in sync with Sand._wind_bed.
		vec2 broad=(p+phase+vec2(d.y,-d.x)*2.45+5.12*flow.ba)/16384.;
		vec2 uv=vec2(dot(broad,vec2(211.,-117.)),dot(broad,vec2(117.,211.)));
		vec4 shelf=textureLod(drift_tex,uv+vec2(37.5,291.5)/512.,max(0.,lod-2.07));
		float pocket=smoothstep(.075,.93,shelf.a+.23*flow.b-.18*flow.a);
		deposit*=.16+.89*pocket;
		bank*=.31+.49*pocket+.19*clamp(.5+flow.r,0.,1.);
		float load=.87+.19*flow.b-.16*flow.a;
		swell=(shelf.r*255.-128.)*load;
		vec2 gradient=(shelf.gb*255.-128.)/396.;
		slope=load*(vec2(211.,-117.)*gradient.x+vec2(117.,211.)*gradient.y)/241.27;
	}
	float h=(deposit*(hi.r*255.-128.)+bank*(lo.r*255.-128.)+swell)*.00125;
	vec2 da=(hi.gb*255.-128.)/224.;
	vec2 db=(lo.gb*255.-128.)/224.;
	vec2 sx=vec2(479.,181.)*da.x+vec2(-181.,479.)*da.y;
	vec2 sy=vec2(191.,147.)*db.x+vec2(-151.,219.)*db.y;
	slope+=(sx*deposit+bank*sy)/512.;
	return vec4(h,slope,deposit*hi.a+.33*bank*lo.a)*gain;
}
// Match Coast.Soil. Hummocks, drains and roots on the woodland floor, then the
// worn step where the turf ends above the water table. The trees are fixed to
// this ground, so the wind phase does not move it. X is height, YZ its
// gradient and W the height before the step, which decides where water stands.
// A caller south of the woods line can pass the soil type and height it has read.
vec4 loam_at(vec2 p,float lod,float peat,float level){
	float cover=smoothstep(.10,.62,peat);
	if(cover==0.)return vec4(0.);
	const mat2 near=mat2(vec2(.92,.38),vec2(-.38,.92));
	const mat2 wide=mat2(vec2(.36,-.31),vec2(.31,.36));
	vec4 a=textureLod(loam_tex,near*p/16.+.5/512.,max(0.,lod))*255.-128.;
	vec4 b=textureLod(loam_tex,wide*p/16.+vec2(190.5,310.5)/512.,max(0.,lod-1.07))*255.-128.;
	float h=(.62*a.r+.80*b.r)*.00125;
	vec2 slope=(.62*(a.gb*near)+.80*(b.gb*wide))/224.;
	float t=level+1.1*h-.38;
	float edge=clamp((t+.022)/.044,0.,1.);
	float worn=t>0.?1.-smoothstep(.25,1.1,t):1.-smoothstep(.10,.50,-t);
	float step_height=.065*worn*(edge*edge*(6.-4.*edge)-1.);
	slope*=1.+1.1*.065*worn*12.*edge*(1.-edge)/.044;
	return cover*vec4(h+step_height,slope,h);
}
vec4 loam_sample(vec2 p,float lod){
	if(p.y> -1960.)return vec4(0.);
	return loam_at(p,lod,coast_material(textureLod(park_light,coast_uv(p),0.)).x,coast_base(p));
}
// Match Coast.Standing. Water lies level in the hollows of the low ground. A
// rut has to be cut deeper before it reaches the same water table.
float standing(float soil,float cut,float level,float grade){
	float table=mix(.075,.022,1.-smoothstep(-.030,-.012,soil));
	table=mix(table,.32,smoothstep(.50,1.75,level));
	return -soil-cut-table-.2*smoothstep(.06,.15,grade)-.1*(1.-smoothstep(-.02,.05,level));
}
float grounded_sheet(vec2 p,float span){
	float lod=log2(max(1.,span*.38));
	return (relief_sample(p,lod).x+loam_sample(p,lod).x)*(1.-smoothstep(44.,132.,span));
}
vec2 sheet(vec2 p){
	vec4 flow=flow_at(p);
	vec2 t=(p+phase+vec2(3.7*flow.g,-3.2*flow.r))*(TAU/16384.);
	float fold=sin(812.*t.x+351.*t.y+1.53*sin(222.*t.y-173.*t.x));
	float pocket=cos(533.*t.y-229.*t.x+1.21*fold);
	float softness=clamp(.58+.23*fold+.29*pocket+.27*flow.b-.16*flow.a,.10,.99);
	float swell=sin(1753.*t.y-732.*t.x+1.61*fold+.76*pocket+3.1*flow.b);
	float curl=cos(2743.*t.x+2292.*t.y+1.47*swell+2.2*flow.a);
	float chop=sin(6113.*t.y-1032.*t.x+1.87*curl+fold);
	float cover=haul_roads?.45+.47*smoothstep(-.42,.55,flow.b-.68*flow.a):1.;
	return vec2(cover*(.038*swell+.017*curl+.008*chop)*(.33+.79*softness)*(1.-.86*playa(p))*(1.-.94*yard(p)),mix(softness,.08,yard(p)));
}

// Alternative to the fixed noon and dusk horizons when the direction
// sweeps through both hemispheres. March the actual seeded height data
// out to the next ridge. The shadow cascades handle local features.
float solar_horizon(vec2 p, float h){
	if(key_ray.y>.61)return 0.;
	vec3 step_ray=key_ray/max(.21,length(key_ray.xz));
	float occlusion=0.;
	float distance_m=4.;
	for(int i=0;i<12;i++){
		float sample_y=base(p+step_ray.xz*distance_m);
		float delta=sample_y-h-step_ray.y*distance_m;
		occlusion=max(occlusion,(delta-.13)/(.78+distance_m*.022));
		distance_m*=1.52;
	}
	return clamp(occlusion,0.,1.)*(1.-smoothstep(.44,.61,key_ray.y));
}
