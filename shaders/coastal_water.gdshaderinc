#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"
#include "res://shaders/coastal_wakes.gdshaderinc"
#ifdef STANDING_WATER
global uniform sampler2D island_flow : repeat_disable, filter_linear;
#endif
uniform sampler2D spectrum : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D water_depth : hint_depth_texture, repeat_disable, filter_nearest;
#ifdef WATER_OPTICS
uniform sampler2D sunlight : repeat_enable, filter_linear_mipmap;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
// Five taps over the pixels one ripple smears together. A mip chain of the whole
// screen would cost more than the water itself.
vec3 soft_scene(vec2 uv,float reach){
	vec2 px=reach/vec2(textureSize(scene,0));
	return .28*textureLod(scene,uv,0.).rgb
		+.18*(textureLod(scene,uv+px*vec2(.35,1.),0.).rgb+textureLod(scene,uv-px*vec2(.35,1.),0.).rgb
		+textureLod(scene,uv+px*vec2(1.,-.4),0.).rgb+textureLod(scene,uv-px*vec2(1.,-.4),0.).rgb);
}
#endif
uniform float seconds;
varying vec3 sea_point;
varying vec3 macro_slope;
varying vec4 conditions;    // Crest, breaker, peat in the water, open sea
varying float exposure;     // Share of the swell
varying float cloud_shadow;

// Wind waves too short for the surf: height, then its two slopes. They only
// dress the surface near the camera, so tires still meet the level of the surf.
vec3 wind_waves(vec2 p){
	float t=seconds*(TAU/720.);
	vec4 phase=vec4(.52,-.83,1.46,-1.95)*p.x+vec4(1.31,1.72,2.05,2.60)*p.y-vec4(426.,492.,571.,642.)*t
		+1.7*sin(vec4(.071,-.053,.094,.083)*p.x+vec4(.062,.088,-.047,.071)*p.y);
	vec4 high=vec4(.021,.016,.010,.007);
	vec4 slope=high*cos(phase);
	return vec3(dot(high,sin(phase)),dot(slope,vec4(.52,-.83,1.46,-1.95)),dot(slope,vec4(1.31,1.72,2.05,2.60)));
}

void vertex(){
#ifdef STANDING_WATER
	// Lakes and streams have a mesh of their own, one square per survey cell.
	sea_point=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	Land land=land_at(sea_point.xz);
	macro_slope=vec3(0.,0.,1.);
	conditions=vec4(0.,0.,clamp(land.soft.z+.6*land.soft.w+.4*land.soft.y,0.,1.),0.);
	exposure=0.;
	if(wake_mask!=0){
		vec3 page=wake_address(sea_point.xz);
		if(page.z!=0.)sea_point.y+=swell_height(page,vec2(0.));
	}
#else
	// Rational spacing. Dense within spray range, smooth to the horizon
	// with no mesh rings or separate low-detail water plane.
	vec2 q=VERTEX.xz;
	vec3 eye=CAMERA_POSITION_WORLD;
	float spacing=46.+.94*abs(eye.y)+.24*clamp(shore_at(clamp(eye.xz,-4090.,4090.)).x,0.,512.);
	vec2 p=eye.xz+q*spacing/(1.-.996*abs(q));
	float bed=base(p);
	vec2 shore=shore_at(p);
	exposure=shore.y;
	vec3 wave=sea_at(p,bed,shore,seconds);
	// Stop displacing waves before neighbouring vertices are further
	// apart than a quarter of their wavelength. The fragment normal
	// carries the longer wave trains out to the optical horizon.
	float step_m=1./max(.004,1.-.996*max(abs(q.x),abs(q.y)));
	step_m*=step_m*spacing/WATER_HALF_GRID;
	float shape=1.-smoothstep(1.13,6.1,step_m);
	float detail=1.-smoothstep(.82,2.87,step_m);
	sea_point=vec3(p.x,mix(sea_tide(seconds),wave.x,shape),p.y);
	if(wake_mask!=0 && detail>0.){
		vec3 page=wake_address(p);
		if(page.z!=0.)sea_point.y+=detail*swell_height(page,vec2(0.));
	}
	Land land=land_at(p);
	float sea=max(1.-smoothstep(8.,87.,shore.x),step(4000.,max(abs(p.x),abs(p.y))));
	conditions=vec4(wave.y*detail*min(1.,2.*exposure),wave.z,clamp(land.soft.z+.4*land.soft.w,0.,1.)*smoothstep(-30.,20.,shore.x),sea*mix(.35,1.,smoothstep(0.,.2,exposure)));
	vec2 delta=vec2(.18,0.);
	float east=sea_at(p+delta.xy,bed,shore_at(p+delta.xy),seconds).x;
	float south=sea_at(p+delta.yx,bed,shore_at(p+delta.yx),seconds).x;
	macro_slope=vec3((wave.xx-vec2(east,south))*(detail/.18),detail);
	float windy=exposure*(1.-smoothstep(.55,1.05,step_m))*smoothstep(.25,1.3,wave.x-bed)*conditions.w;
	if(windy>0.){
		vec3 short_sea=wind_waves(p)*windy;
		sea_point.y+=short_sea.x;
		macro_slope.xy-=short_sea.yz;
	}
#endif
	cloud_shadow=shade_at(sea_point);
	VERTEX=sea_point;
}

vec3 view_hit(vec2 uv,mat4 inverse){
	float d=textureLod(water_depth,uv,0.).r;
	vec4 h=inverse*vec4(uv*2.-1.,d,1.);
	return h.xyz/max(.00001,h.w);
}

#ifdef WATER_OPTICS
float screen_margin(vec2 uv){
	vec2 d=min(uv,1.-uv);
	return smoothstep(.003,.046,min(d.x,d.y));
}
#endif

void fragment(){
	vec3 up=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
	vec3 delta=VERTEX-view_hit(SCREEN_UV,INV_PROJECTION_MATRIX);
	float thickness=length(delta);
	float depth=max(0.,dot(delta,up));
	float span=length(VERTEX);
	float marsh=conditions.z;
	float sea=conditions.w;
	vec2 p=sea_point.xz;
	vec2 stream=vec2(0.);
#ifdef STANDING_WATER
	// Two copies of the ripples slide downstream in turn, so that they never tear.
	stream=(textureLod(island_flow,coarse_uv(p),0.).rg*255.-128.)/16.;
#endif
	// Superpose two oblique trains of short waves. Mip-filter the
	// normals, then broaden the distant specular lobe as they disappear.
	float phase=seconds/720.;
	vec2 q=p/24.;
	mat2 turn=mat2(vec2(.79,-.613),vec2(.613,.79));
	vec2 angle=turn*q;
	vec4 swell=texture(spectrum,(turn*angle)*.098+vec2(2.,-9.)*phase);
	vec4 long_sea=texture(spectrum,p/831.+phase*vec2(.0,-6.));
	// Drift the wavelets a hand's width with the swell. Any more folds their
	// crests into swirls and the surface reads as marble.
	vec2 bend=(swell.rg-.5)*.012;
	vec4 broad=texture(spectrum,q-vec2(-9.,51.)*phase+bend);
#ifdef STANDING_WATER
	if(dot(stream,stream)>.01){
		vec2 turns=fract(seconds*.25+vec2(0.,.5));
		broad=mix(texture(spectrum,(p-stream*4.*(turns.x-.5))/9.),texture(spectrum,(p-stream*4.*(turns.y-.5))/9.+.37),abs(2.*turns.x-1.));
	}
#endif
	vec4 fine=texture(spectrum,angle*2.93-vec2(31.,91.)*phase);
	vec2 ripple=(broad.rg-.5)+.62*transpose(turn)*(fine.rg-.5);
	float calm=mix(.055+.16*min(1.,length(stream)),.43,sea*(.16+.84*exposure));
	vec2 chop=macro_slope.xy+calm*ripple;
	// Evaluate the swell in metres beyond the dense part of the grid.
	// Phases and derivatives are independent of the view and triangle size.
	float handoff=(1.-macro_slope.z)*sea;
	vec2 px=abs(dFdx(p)),py=abs(dFdy(p));
	float whitecap=0.;
	float offshore=smoothstep(83.,223.,span);
	if(handoff>.001){
		// The open sea runs with the trade wind. Nearer in, the survey bends it.
		vec2 o=vec2(dot(p,vec2(-.3153,.949)),dot(p,TRADE_WIND));
		vec3 ka=vec3(-.034,.090,-.248),kb=vec3(.127,.233,.388);
		vec3 kx=-.3153*ka+TRADE_WIND.x*kb,kz=.949*ka+TRADE_WIND.y*kb;
		vec3 front=ka*o.x+kb*o.y-vec3(130.,181.,244.)*(phase*TAU)+vec3(0.,2.1,1.7);
		vec3 strain=max(px.x*abs(kx)+px.y*abs(kz),
		                py.x*abs(kx)+py.y*abs(kz));
		vec3 resolved=1.-smoothstep(vec3(.72),vec3(2.7),strain);
		vec3 grad=cos(front)*vec3(.51+.33*sin(front.x),.275,.14)*resolved;

		vec2 train=vec2(dot(grad,kx),dot(grad,kz));
		vec2 breakers=.25*(long_sea.rg-.5)+.21*transpose(turn)*(swell.rg-.5);
		// Distribute a wind sea over the long swell. Beyond the shoaling
		// waves the opposing wave trains have lost phase coherence.
		float mixed=smoothstep(54.,222.,span);
		chop+=handoff*exposure*mix(.096*(swell.rg-.5)-train,1.2*breakers,mixed);
		if(offshore>0.){
			vec2 deviation=(long_sea.rg-.5)*.019;
			vec2 fetch=(p+vec2(.29*p.y,-.19*p.x))/vec2(1797.,525.);
			vec3 sea_state=textureLod(spectrum,fetch-phase*vec2(1.,11.)+deviation,
				clamp(log2(max(.001,max(px.x,py.x)*.6+max(px.y,py.y)*1.8)),0.,10.)).rgb-.5;
			chop+=handoff*offshore*exposure*sea_state.rg*vec2(.041,.134);
			float compression=.73*sea_state.g+.52*(long_sea.g-.5)+.41*sea_state.b+.2*(swell.b-.5);
			float local=smoothstep(.233,.43,compression);
			float resolve=1.-smoothstep(3.,29.,max(px.y,py.y));
			whitecap=handoff*exposure*offshore*mix(.005,.216*local,resolve);
		}

	}
	float churn=0.,suspension=0.;
	if(wake_mask!=0 && span<80.){
		vec3 page=wake_address(p);
		if(page.z!=0.){
			// Travel follows the original wheel contact. Only the fine
			// wind-borne surface streaks follow the background chop.
			vec2 eddy=.48*ripple+.28*(swell.gb-.5);
			vec3 response=read_wake(page,eddy);
			float local=abs(page.z)*(1.-smoothstep(46.,80.,span));
			vec2 step_m=vec2(.18,0.);
			vec2 dx=vec2(swell_height(page,-step_m.xy)-swell_height(page,step_m.xy),
				swell_height(page,-step_m.yx)-swell_height(page,step_m.yx));
			chop+=dx*((1.-smoothstep(20.,63.,span))/.36);
			churn=local*(1.-exp(-1.05*response.g));
			suspension=local*(1.-exp(-1.23*response.b))*smoothstep(.012,.21,depth);
		}
	}
	vec3 n=normalize(vec3(chop.x,1.,chop.y));
	NORMAL=mat3(VIEW_MATRIX)*n;
	float incidence=clamp(dot(NORMAL,VIEW),0.,1.);
	float fresnel=.0204+.9796*pow(1.-incidence,5.);
	float cells=texture(spectrum,angle*.53+vec2(7.,-17.)*phase).b;
	float bubbles=broad.a+.41*fine.a;
	// White water is born at steep crests and collision with rock.
	// Short-lived bubbles are carried back out on the returning sheet.
	// Distance comes from the survey even beyond the dense wave mesh.
	float wind=.64*(cells-.5)+.54*(swell.b-.5)+.43*(long_sea.b-.5);
	float froth=conditions.y*smoothstep(.011,.88,conditions.x+wind);
	float lace=smoothstep(.43,.74,bubbles+.36*broad.b+.31*cells);
	float streak=smoothstep(.27,.78,.89*broad.b+.35*cells+.53*bubbles+wind*.45);
	// The film thins to nothing up a slope, and foam gathers in lace along it.
	float ragged=depth+.075*sea*(cells-.5)+.045*sea*(bubbles-.62);
	float edge=(1.-smoothstep(.02,.30,ragged))*smoothstep(-.012,.055,ragged)*sea;
	float foam=froth*(.12+.94*lace)+edge*streak*(.86);
	// Close up the same bubbles are a net. It is dense along the lip of the sheet
	// and in broken water, and opens into clear windows behind them.
	float close=1.-smoothstep(24.,85.,span);
	float net=0.,raft=0.;
	if(close>0.){
		net=.95*broad.a+.75*fine.a+.30*(cells-.5);
		float lip=smoothstep(-.004,.012,ragged)*(1.-smoothstep(.018,.075,ragged))*sea;
		raft=clamp(1.05*froth+.72*edge*(.45+.75*streak)+.62*lip,0.,1.);
		foam=mix(foam,.95*smoothstep(0.,.48,raft*1.16-(1.-net)),close);
	}
	// Swell slops up standing rock and falls back as a ring of broken water. The
	// view ray stops short wherever something stands in the sea.
	float lap=.5+.5*sin(130.*TAU*phase+.31*p.x-.24*p.y+5.*(long_sea.b-.5));
	float against=(1.-smoothstep(.10,.55+.95*lap,thickness+.5*(cells-.5)))*sea*(1.-smoothstep(60.,150.,span));
	foam+=against*(.16+.74*lace)*(.45+.55*lap)*smoothstep(.01,.10,ragged);
	foam=clamp(foam,0.,.97)*(1.-smoothstep(208.,740.,span));
	float bar=0.;
	if(offshore>0. && span<2400. && sea>.04){
		// Surf far away: breakers over the bars, spread out to what a pixel holds.
		vec2 shore=shore_at(p);
		float deep=sea_point.y-base(p);
		float energy=sea*min(1.,2.*exposure)*offshore*(1.-smoothstep(1460.,2400.,span))*(1.-smoothstep(-1.,12.,shore.x));
		bar=energy*(1.-smoothstep(1.,12.,deep));
		float bend=max(0.,shore.x+92.);
		float pulse=.127*(shore.x+.00251*bend*bend)-130.*phase*TAU;
		float swell_level=.5+.5*sin(pulse+4.1*(long_sea.b-.5));
		float unresolved=smoothstep(3.,18.,max(px.y,py.y));
		float spill=mix(.047+.46*smoothstep(.36,.92,swell_level),.196,unresolved);
		float shallows=(1.-smoothstep(1.45,3.6,deep))*smoothstep(.02,.63,deep);
		foam+=energy*spill*shallows*(.87+.54*(long_sea.b-.5));
	}
	foam=clamp(foam+whitecap,0.,.97);
	float washout=smoothstep(.24,.96,.63*lace+.27*broad.b+.44*cells+.32*fine.a);
	foam=mix(foam,.94,churn*(.21+.74*washout));
	float path=min(thickness,min(depth/max(.33,incidence),12.));
	float silt=smoothstep(.19,.84,marsh);
	vec3 light_water=vec3(.021,.137,.131);
	vec3 deep_water=vec3(.004,.031,.054);
	vec3 sea_color=mix(light_water,deep_water,smoothstep(.47,7.,depth));
	sea_color+=vec3(.003,.035,.027)*max(0.,conditions.x)*sea;
	sea_color+=vec3(.004,.119,.115)*bar;
	vec3 bog_color=mix(vec3(.145,.078,.033),vec3(.037,.042,.018),smoothstep(.03,.51,depth));
	vec3 tint=mix(sea_color,bog_color,silt);
	vec3 plume=mix(vec3(.195,.118,.056),vec3(.092,.053,.021),silt);
	tint=mix(tint,plume,suspension*(.64+.31*broad.b));
	vec3 shade=1.-cloud_shadow*vec3(.63,.54,.38);
	vec3 white=vec3(.77,.826,.811)*(.89+.11*fine.b);
	// Crisp facets glint near the shore. Farther out the unresolved waves
	// spread the same sunlight over a broad, rough lane.
	ROUGHNESS=mix(mix(.062,.27,smoothstep(18.,420.,span)),.72,foam);
	SPECULAR=mix(.36,.17,foam);
	float alpha=smoothstep(.0,mix(.034,.115,sea),mix(depth,max(0.,ragged),sea));
	// Sea haze: let the sky through before the mesh ends at the horizon.
	alpha*=1.-smoothstep(700.,8600.,span);
#ifdef WATER_OPTICS
	// Refract toward the bottom. Reject the foreground and use the
	// undistorted background if the ray exits this camera's frame.
	vec3 absorption=mix(vec3(1.08,.43,.29),vec3(3.2,4.54,6.51),silt);
	vec3 transmission=exp(-path*(absorption+vec3(2.7,3.8,4.6)*suspension));
	vec3 through=vec3(0.);
	if(path<11.){
		vec3 ray=refract(-VIEW,NORMAL,.7502);
		float along=min(depth/max(.42,-dot(ray,up)),3.7);
		vec4 projected=PROJECTION_MATRIX*vec4(VERTEX+ray*along,1.);
		vec2 tap=.5+.5*projected.xy/max(.01,projected.w);
		float bottom=dot(up,VERTEX-view_hit(tap,INV_PROJECTION_MATRIX));
		float confidence=screen_margin(tap)*smoothstep(.002,.083,bottom)
		              *(1.-smoothstep(.3,1.15,abs(depth-bottom)));
		through=mix(textureLod(scene,SCREEN_UV,0.).rgb,textureLod(scene,tap,0.).rgb,confidence);
		// Gather the focused sunlight at the visible point on the bed.
		// A low sun, foam, suspended sediment and diffuse skies damp it.
		if(span<53. && sea>.01 && depth<3. && depth>.018){
			vec3 floor_p=sea_point+mat3(INV_VIEW_MATRIX)*mix(-delta,ray*along,confidence);
			vec2 st=(floor_p.xz+depth*key_ray.xz*.68)/6.;
			vec2 warp=.057*(broad.rg-.5)+.088*(swell.rg-.5);
			float footprint=max(length(px),length(py));
			float lod=clamp(log2(max(.001,footprint)*74.),0.,8.);
			vec2 a=textureLod(sunlight,st+warp+phase*vec2(11.,-45.),lod).rg;
			vec2 b=textureLod(sunlight,turn*st*.76-warp+phase*vec2(-7.,-34.),lod).rg;
			vec2 focus=mix(a,b,.48)*4.-1.;
			float power=mix(focus.r,focus.g,smoothstep(.41,1.55,depth));
			float strength=.81*sea*(1.-silt)*(1.-cloud_shadow)*(1.-suspension)
				*smoothstep(.045,.65,depth)*(1.-smoothstep(1.8,3.,depth))
				*(1.-smoothstep(26.,53.,span))*smoothstep(.11,.58,key_ray.y);
			through*=1.+strength*power;
			// The net floats, so its shadow falls beside it.
			if(raft*close>.05 && key_ray.y>.1){
				vec2 over=(floor_p.xz+depth*key_ray.xz/key_ray.y)/24.;
				float shade_net=.95*textureLod(spectrum,over-vec2(-9.,51.)*phase+bend,lod).a
					+.75*textureLod(spectrum,turn*over*2.93-vec2(31.,91.)*phase,lod+1.).a+.30*(cells-.5);
				through*=1.-.55*close*(1.-cloud_shadow)*smoothstep(0.,.48,raft*1.16-(1.-shade_net));
			}
		}
	}
	ALBEDO=mix(tint*(1.-transmission)*(1.-fresnel),white,foam)*shade;
	EMISSION=through*transmission*(1.-foam)*(1.-fresnel);
	// Replace just the incoming sky light. With this path the Fresnel
	// term and the direct sun still come from the same wet surface.
	vec3 reflected=reflect(-VIEW,NORMAL);
	float weight=(1.-smoothstep(41.,142.,span))*smoothstep(.016,.145,fresnel)*(1.-foam);
	RADIANCE=vec4(0.);
	if(weight>.02 && dot(up,reflected)>.004){
		// A light ray only needs a projection and one depth fetch per
		// step. Correct the last step at the measured depth. Compare the
		// height against the actual surface to reject submerged geometry.
		vec4 base=PROJECTION_MATRIX*vec4(VERTEX,1.);
		vec4 advance=PROJECTION_MATRIX*vec4(reflected,0.);
		// Trees are far enough away that a ray which slips between their leaves
		// still lands beside them on the screen. Read the picture there, over
		// the area one ripple smears across, so a crown reflects as a whole
		// instead of flickering between leaf and sky.
		float blur=2.+7.*smoothstep(4.,60.,span);
		float framed=0.;
		if(advance.w>.02){
			vec2 tap=.5+.5*advance.xy/advance.w;
			float level=smoothstep(.004,.063,dot(up,reflected));
			framed=screen_margin(tap);
			RADIANCE=vec4(soft_scene(tap,blur),weight*framed*level);
		}
		float travel=.27+.052*span;
		float previous=0.;
		for(int i=0;i<9;i++){
			vec4 proj=base+travel*advance;
			if(proj.w<.001)break;
			vec2 tap=.5+.5*proj.xy/proj.w;
			float confidence=weight*screen_margin(tap)*smoothstep(.004,.063,dot(up,reflected));
			if(confidence<.002)break;
			vec3 actual=view_hit(tap,INV_PROJECTION_MATRIX);
			float gap=actual.z+proj.w;
			if(gap>=0.){
				float stop=travel-clamp(gap/max(.12,advance.w),0.,travel-previous);
				proj=base+stop*advance;
				tap=.5+.5*proj.xy/proj.w;
				actual=view_hit(tap,INV_PROJECTION_MATRIX);
				float error=abs(actual.z+proj.w);
				float width=.12+.24*stop;
				confidence*=smoothstep(.008,.17,dot(up,actual-VERTEX))
					*(1.-smoothstep(.46*width,width,error));
				confidence*=mix(1.,framed,smoothstep(5.,26.,stop));
				float sure=confidence/max(.001,weight);
				vec3 near=textureLod(scene,tap,0.).rgb;
				RADIANCE=vec4(mix(RADIANCE.rgb,near,max(sure,step(RADIANCE.a,.0))),max(RADIANCE.a,confidence));
				break;
			}
			previous=travel;
			travel=travel*1.89+.22;
		}
	}
	ALPHA=alpha;
#else
	ALBEDO=mix(tint,white,foam)*shade;
	ALPHA=alpha*clamp(.09+.91*(1.-exp(-path*(mix(.86,5.,silt)+suspension*4.)))+.76*fresnel+foam,0.,1.);
#endif
}
