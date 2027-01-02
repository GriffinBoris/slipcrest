#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"
#include "res://shaders/coastal_wakes.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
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
#ifdef BREAKER
#include "res://shaders/breaker.gdshaderinc"
#else
uniform float seconds;
#endif
varying vec3 sea_point;
// Slope of the short wind sea, then how much of the relief the mesh still holds.
varying vec3 wind_slope;
// Peat in the water and open sea.
varying vec2 conditions;
// How fast the way to the shore grows with x and z.
varying vec2 seaward;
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

#ifdef BREAKER
varying vec3 facing;
varying vec4 fold;    // Share of the picture, white water, how thin the water is, shade in the hollow
varying vec3 torn;    // How near the end of the lip, then how far the grain has slid down the front
varying float end;     // How near the lip comes to its end along the crest
varying vec4 strand;  // Metres along the crest and round the hollow, how much of it is no longer sea, and the bed

void vertex(){
	float j=VERTEX.y;
	Throw w=throw_at(VERTEX.x,VERTEX.z);
	float shown=w.shown*smoothstep(.66,.74,w.crest.over)*(1.-smoothstep(1.65,1.8,w.crest.over));
	// The outline of a kept crest ends in the sea beside it.
	sea_point=vec3(w.at.x,sea_tide(seconds),w.at.y);
	seaward=w.out_;
	exposure=cloud_shadow=0.;
	facing=vec3(0.,1.,0.);
	fold=strand=vec4(0.);
	torn=vec3(0.);
	end=0.;
	// Most crests are not breaking. They cost no more than the look at them.
	if(w.kept){
		float high=w.high;
		vec2 lips=shoulder(w,VERTEX.x,VERTEX.z);
		w.fall=lips.x;
		end=lips.y;
		vec3 here=outline(w,clamp(j,5.,27.));
		if(j<5.)here=vec3(-(2.+5./high)*pow(max(0.,1.-j/5.),1.4),0.,0.);
		else if(j>27.)here=vec3(w.end+(.4+15./high)*(j-27.)/3.,0.,0.);
		float top=sea_at(w.at,w.bed,w.shore,seconds,0.).level;
		vec2 p=w.at-w.out_*here.x*high,d=vec2(4.,0.);
		Shore under=shore_at(p);
		float bed=min(base(p),under.sill+.6);
		Swell sea=sea_at(p,bed,under,seconds,0.);
		sea_point=vec3(p.x,mix(sea.level,top-high*(1.-here.y),here.z),p.y);
		seaward=vec2(inland_at(p-d.xy)-inland_at(p+d.xy),inland_at(p-d.yx)-inland_at(p+d.yx))*.125;
		vec2 slope=sea.slope.x*seaward+sea.slope.y*ALONG;
		vec2 along=outline(w,clamp(j+.4,5.,27.)).xy-outline(w,clamp(j-.4,5.,27.)).xy;
		// A stretch of the crest without length faces the way the sea around it does.
		vec3 open=unit(vec3(-slope.x,1.,-slope.y),facing);
		facing=unit(mix(open,unit(vec3(w.out_.x*along.y,along.x,w.out_.y*along.y),open),here.z),open);
		float lip=here.z*step(5.5,j)*step(j,17.5),edge=smoothstep(0.,1.5,j)*smoothstep(30.,28.5,j);
		torn=vec3(lip*(j<13.?(j-5.)/8.:1.-(j-13.)/5.),-w.out_*high*(j<=5.?0.:1.-here.y));
		// White at the end of the lip and where it lands.
		float aside=(here.x-REACH)/.35,landed=smoothstep(.85,1.,w.fall)*(1.-w.down)*exp(-aside*aside);
		strand=vec4((piece.x*32./33.+VERTEX.x)*3.,(j-5.)*high*.11,here.z,bed);
		fold=vec4(shown*edge,max(sea.spill,landed),lip*mix(.45,1.,torn.x),here.z*smoothstep(12.5,17.,j)*smoothstep(27.,20.,j));
		exposure=under.share;
		cloud_shadow=shade_at(sea_point);
	}
	conditions=vec2(0.,1.);
	wind_slope=vec3(0.,0.,1.);
	VERTEX=sea_point;
}
#else
void vertex(){
#ifdef STANDING_WATER
	// Lakes and streams have a mesh of their own, one square per survey cell. It is
	// too wide for a wake, so only the light shows the relief of one.
	sea_point=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	Land land=land_at(sea_point.xz);
	wind_slope=vec3(NORMAL.xz/max(.3,NORMAL.y),1.);
	conditions=vec2(clamp(land.soft.z+.6*land.soft.w+.4*land.soft.y,0.,1.),0.);
	seaward=vec2(0.);
	exposure=0.;
	cloud_shadow=shade_at(sea_point);
#else
	// Dense within spray range. Then every cell is wider than the last by the same
	// share, so a wave far out still finds enough points to stand on, and the last
	// few run to the horizon. No mesh rings and no separate low-detail water plane.
	vec2 q=abs(VERTEX.xz);
	vec3 eye=CAMERA_POSITION_WORLD;
	float spacing=54.+1.06*abs(eye.y)+.27*clamp(inland_at(clamp(eye.xz,-4090.,4090.)),0.,512.);
	vec2 rim=pow(q,vec2(109.));
	vec2 p=eye.xz+sign(VERTEX.xz)*(.2*spacing*sinh(5.*q)+11000.*rim*q);
	vec2 cell=(spacing*cosh(5.*q)+1210000.*rim)/WATER_HALF_GRID;
	float step_m=max(cell.x,cell.y);
	sea_point=vec3(p.x,sea_tide(seconds),p.y);
	conditions=seaward=vec2(0.);
	wind_slope=vec3(0.);
	exposure=cloud_shadow=0.;
	// Most of the grid lies beside the view, behind it or under the hills. Only what a
	// cell or a high wave could bring into the picture needs a sea.
	vec3 aside=(VIEW_MATRIX*vec4(sea_point,1.)).xyz;
	float room=16.+3.*step_m,narrow=abs(PROJECTION_MATRIX[0][0]);
	if(aside.z<room && abs(aside.x)*narrow+aside.z<room*(1.+narrow) && (base(p)<9. || inland_at(p)<120.)){
		float bed=base(p);
		Shore shore=shore_at(p);
		exposure=shore.share;
		vec2 d=vec2(4.,0.);
		seaward=vec2(inland_at(p-d.xy)-inland_at(p+d.xy),inland_at(p-d.yx)-inland_at(p+d.yx))*.125;
		// Stop displacing waves where neighbouring vertices are too far apart to hold
		// them, which close to the shore is sooner. The fragment evaluates the same waves
		// again, out to the horizon.
		float pace=pace_at(-shore.inland);
		vec2 turned=abs(pace*seaward+.02*ALONG)*cell;
		float shape=(1.-smoothstep(1.1,2.1,max(turned.x,turned.y)))*step(bed,9.);
		float detail=1.-smoothstep(.82,2.87,step_m);
		Swell wave=Swell(sea_tide(seconds),vec2(0.),0.,0.,0.,Crest(0.,0.,0.,0.),Roll(0.,1.,0.,0.));
		if(shape>0.)wave=sea_at(p,bed,shore,seconds,dot(abs(seaward),cell));
		sea_point=vec3(p.x,mix(sea_tide(seconds),wave.level,shape)-sunk(wave,seconds),p.y);
		if(wake_mask!=0 && detail>0.){
			vec3 page=wake_address(p);
			if(page.z!=0.)sea_point.y+=detail*swell_heave(page);
		}
		Land land=land_at(p);
		float sea=max(1.-smoothstep(8.,87.,shore.inland),step(4000.,max(abs(p.x),abs(p.y))));
		conditions=vec2(clamp(land.soft.z+.4*land.soft.w,0.,1.)*smoothstep(-30.,20.,shore.inland),sea*mix(.35,1.,smoothstep(0.,.2,exposure)));
		wind_slope=vec3(0.,0.,detail);
		float windy=exposure*(1.-smoothstep(.55,1.05,step_m))*smoothstep(.25,1.3,wave.level-bed)*conditions.y;
		if(windy>0.){
			vec3 short_sea=wind_waves(p)*windy;
			sea_point.y+=short_sea.x;
			wind_slope.xy=-short_sea.yz;
		}
		cloud_shadow=shade_at(sea_point);
	}
#endif
	VERTEX=sea_point;
}
#endif

vec3 view_hit(vec2 uv,mat4 inverse){
	float d=textureLod(water_depth,uv,0.).r;
	vec4 h=inverse*vec4(uv*2.-1.,d,1.);
	return h.xyz/max(.00001,h.w);
}

#ifdef STANDING_WATER
// What a ray that leaves the water meets on the far bank, from the survey: the hills with their
// woods, as a colour and the share of the sky they hide. The picture on the screen only holds
// what the eye sees as well, and the lowest step of quality does without it. Still water would
// send the ray off at the height `still`. A ripple that lifts it further glints with sky, and
// by these glints one knows water from wet ground.
vec4 bank_at(vec3 p,vec3 ray,float still){
	float run=max(.001,length(ray.xz)),away=14.;
	vec2 way=ray.xz/run;
	vec4 seen=vec4(0.);
	float sum=0.;
	// What stands highest counts for most, without a jump from one place to the next.
	for(int i=0;i<3;i++){
		vec2 uv=coarse_uv(clamp(p.xz+way*away,-4080.,4080.));
		float leafy=smoothstep(.2,.8,textureLod(island_state,uv,0.).b);
		float high=(bed(uv*8192.-4098.)+10.*leafy-p.y)/away,w=exp(min(9.*high,40.));
		vec3 colour=mix(linear_light(textureLod(island_tint,uv,0.).rgb),vec3(.030,.046,.017),.85*leafy);
		seen+=w*vec4(colour,high);
		sum+=w;
		away*=3.6;
	}
	seen/=sum;
	return vec4(seen.rgb,.9*smoothstep(-.12,.20,seen.a-ray.y/run)*(1.-smoothstep(0.,.07,ray.y-still)));
}
#endif

#ifdef WATER_OPTICS
float screen_margin(vec2 uv){
	vec2 d=min(uv,1.-uv);
	return smoothstep(.003,.046,min(d.x,d.y));
}
#endif

void fragment(){
#ifdef BREAKER
	if(fold.x<.004)discard;
#endif
	vec3 up=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
	vec3 delta=VERTEX-view_hit(SCREEN_UV,INV_PROJECTION_MATRIX);
	float thickness=length(delta);
	float depth=max(0.,dot(delta,up));
	float span=length(VERTEX);
	float marsh=clamp(conditions.x,0.,1.),sea=clamp(conditions.y,0.,1.),open=clamp(exposure,0.,1.),clouded=clamp(cloud_shadow,0.,1.);
	vec2 p=sea_point.xz;
#ifdef BREAKER
	p+=torn.yz;
#endif
	vec2 px=abs(dFdx(p)),py=abs(dFdy(p));
	float grain=max(px.y,py.y);
	// The waves that carry the mesh, for this pixel.
	Swell wave=Swell(0.,vec2(0.),0.,0.,0.,Crest(0.,0.,0.,0.),Roll(0.,1.,0.,0.));
	float shelf_y=-60.,inland=-2048.;
	vec2 stream=vec2(0.);
#ifdef STANDING_WATER
	// Two copies of the ripples slide downstream in turn, so that they never tear.
	stream=(textureLod(island_flow,coarse_uv(p),0.).rg*255.-128.)/16.;
#elif defined(BREAKER)
	wave.level=sea_point.y-sea_tide(seconds);
	wave.broken=wave.spill=fold.y;
#else
	if(sea>.01 && span<2400.){
		shelf_y=textureLod(island_height,fine_uv(p),0.).r*511.9921875-64.;
		Shore shore=shore_at(p);
		inland=shore.inland;
		wave=sea_at(p,shelf_y,shore,seconds,grain);
		wave.level-=sea_tide(seconds);
		wave.slope=wave.slope.x*seaward+wave.slope.y*ALONG;
	}
#endif
	// Whoever looks up at a wave has no bed behind it, and behind a stream that comes down a
	// hill the bed lies higher than the water. Its own depth counts then.
	float uphill=smoothstep(-.12,0.,-dot(VIEW,up));
#ifdef STANDING_WATER
	if(uphill>0.)depth=mix(depth,min(thickness,max(0.,sea_point.y-bed(p))),uphill);
	float column=depth;
#else
#ifdef BREAKER
	shelf_y=strand.w;
#endif
	float column=max(0.,sea_point.y-shelf_y);
	depth=mix(depth,min(thickness,column),uphill);
#ifdef BREAKER
	// The picture of the bed is no measure for what hangs over it.
	column=mix(column,mix(mix(8.,2.8,clamp(.4*wave.level,0.,1.)),1.1,fold.z),strand.z);
	depth=mix(depth,column,strand.z);
	thickness=mix(thickness,12.,strand.z);
#endif
#endif
	// Foam is thin and a swell is long, so its slope shows much farther out.
	float seen=1.-smoothstep(1.2,5.,grain),held=1.-smoothstep(.6,2.,grain*wave.roll.pace);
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
	float calm=mix(.055+.16*min(1.,length(stream)),.43,sea*(.16+.84*open));
	vec2 chop=wind_slope.xy+calm*ripple-wave.slope*held;
	chop+=rain_rings(p,grain);
	// Beyond the dense part of the grid the wind sea is a texture.
	float handoff=(1.-wind_slope.z)*sea;
	float whitecap=0.;
	float offshore=smoothstep(83.,223.,span);
	if(handoff>.001){
		vec2 breakers=.25*(long_sea.rg-.5)+.21*transpose(turn)*(swell.rg-.5);
		// Distribute a wind sea over the long swell. Beyond the shoaling
		// waves the opposing wave trains have lost phase coherence.
		float mixed=smoothstep(54.,222.,span);
		chop+=handoff*open*mix(.096*(swell.rg-.5),1.2*breakers,mixed);
		if(offshore>0.){
			vec2 deviation=(long_sea.rg-.5)*.019;
			vec2 fetch=(p+vec2(.29*p.y,-.19*p.x))/vec2(1797.,525.);
			vec3 sea_state=textureLod(spectrum,fetch-phase*vec2(1.,11.)+deviation,
				clamp(log2(max(.001,max(px.x,py.x)*.6+max(px.y,py.y)*1.8)),0.,10.)).rgb-.5;
			chop+=handoff*offshore*open*sea_state.rg*vec2(.041,.134);
			float compression=.73*sea_state.g+.52*(long_sea.g-.5)+.41*sea_state.b+.2*(swell.b-.5);
			float local=smoothstep(.233,.43,compression);
			float resolve=1.-smoothstep(3.,29.,grain);
			whitecap=handoff*open*offshore*mix(.005,.216*local,resolve);
		}

	}
	float churn=0.,suspension=0.,heave=0.;
#ifndef BREAKER
	if(wake_mask!=0 && span<120.){
		vec3 page=wake_address(p);
		if(page.z!=0.){
			// The waves keep the path of the wheel. Foam and silt stray from it
			// with the chop, so they never end in a straight line.
			vec3 response=read_wake(page,.48*ripple+.28*(swell.gb-.5));
			float local=1.-smoothstep(70.,120.,span);
			vec3 relief=wake_relief(page,.17+.004*span);
			heave=relief.x*local;
			churn=local*response.g;
			// Light wanders through bubbles, so a slope of foam is never as dark as one of water.
			chop+=relief.yz*local*mix(1.,.4,min(1.,churn));
			suspension=local*(1.-exp(-1.23*response.b))*smoothstep(.012,.21,depth);
		}
	}
#endif
#ifdef BREAKER
	// Round the lip it passes from one side to the other.
	vec3 n=unit(facing+vec3(chop.x,0.,chop.y),vec3(0.,1.,0.));
#else
	vec3 n=unit(vec3(chop.x,1.,chop.y),vec3(0.,1.,0.));
#endif
	NORMAL=face_sky(mat3(VIEW_MATRIX)*n,VIEW,up);
	float incidence=clamp(dot(NORMAL,VIEW),0.,1.);
	float fresnel=.0204+.9796*pow(max(0.,1.-incidence),5.);
	float cells=texture(spectrum,angle*.53+vec2(7.,-17.)*phase).b;
	float bubbles=broad.a+.41*fine.a;
	// White water is born at steep crests and collision with rock.
	// Short-lived bubbles are carried back out on the returning sheet.
	// Distance comes from the survey even beyond the dense wave mesh.
	float wind=.64*(cells-.5)+.54*(swell.b-.5)+.43*(long_sea.b-.5);
#ifdef STANDING_WATER
	// Every ripple that leans back throws up a piece of sky. Close by one sees them all, further
	// out only their share, which is larger wherever a breath of wind ruffles the water. Without
	// it a far pool repeats its bank so well that one takes it for dry ground.
	float ruffled=clamp(.05+smoothstep(3.,26.,span)*(.32+.6*(broad.b-.5))+.45*wind,.04,.7);
#endif
	// Where a crest is too thin to see, its foam is an even veil over the bar.
	float breaker=clamp(mix(.17*wave.broken,1.25*wave.spill*(1.+.7*wind),seen),0.,1.)*sea;
	// Broken water tumbles. Its lumps roll along with the wave and shade each other. What a
	// tire has churned up lies in the same lumps.
	float lump=0.,tumbled=max(breaker,.5*smoothstep(.7,2.4,churn));
	if(tumbled>.02){
		vec2 turns=fract(seconds*.4+vec2(0.,.5));
		vec4 big=vec4(0.),small=vec4(0.);
		for(int i=0;i<2;i++){
			vec2 rolling=p+seaward*(14.*(turns[i]-.5))+5.3*float(i);
			float part=1.-abs(2.*turns[i]-1.);
			vec4 coarse=texture(spectrum,rolling/7.);
			big+=part*coarse;
			small+=part*texture(spectrum,turn*rolling/2.3+.4*(coarse.rg-.5));
		}
		lump=(big.b+.6*small.b-.8)*2.;
		vec2 tilt=1.6*min(1.,tumbled)*((big.rg-.5)+.8*transpose(turn)*(small.rg-.5));
		n=unit(n+vec3(tilt.x,0.,tilt.y),n);
		NORMAL=face_sky(mat3(VIEW_MATRIX)*n,VIEW,up);
	}
	float lace=smoothstep(.43,.74,bubbles+.36*broad.b+.31*cells);
	float streak=smoothstep(.27,.78,.89*broad.b+.35*cells+.53*bubbles+wind*.45);
	// The film thins to nothing up a slope, and foam gathers in lace along it.
	float ragged=depth+.075*sea*(cells-.5)+.045*sea*(bubbles-.62);
	float edge=(1.-smoothstep(.02,.30,ragged))*smoothstep(-.012,.055,ragged)*sea;
	float foam=breaker*(.12+.94*lace)+edge*streak*.86;
	// Close up the same bubbles are a net. It is dense along the lip of the sheet
	// and in broken water, and opens into clear windows behind them.
	float close=1.-smoothstep(24.,85.,span);
	float net=0.,raft=0.;
	if(close>0.){
		net=.95*broad.a+.75*fine.a+.30*(cells-.5);
		float lip=smoothstep(-.004,.012,ragged)*(1.-smoothstep(.018,.075,ragged))*sea;
		raft=min(1.35,1.05*breaker+.72*edge*(.45+.75*streak)+.62*lip);
		raft+=froth(churn)*max(0.,1.-raft);
		foam=mix(foam,.95*smoothstep(0.,.48,raft*1.16-(1.-net)),close);
	}
	// Swell slops up standing rock and falls back as a ring of broken water. The
	// view ray stops short wherever something stands in the sea.
	float lap=.5+.5*sin(80.*TAU*phase+.31*p.x-.24*p.y+5.*(long_sea.b-.5));
	float against=(1.-smoothstep(.10,.55+.95*lap,thickness+.5*(cells-.5)))*sea*(1.-smoothstep(60.,150.,span));
	foam+=against*(.16+.74*lace)*(.45+.55*lap)*smoothstep(.01,.10,ragged);
	foam=clamp(foam,0.,.97)*(1.-smoothstep(208.,740.,span));
	float far=smoothstep(83.,740.,span)*(1.-smoothstep(1460.,2400.,span));
	foam=max(foam,far*breaker*(.62+.5*(long_sea.b-.5)));
	float bar=far*sea*min(1.,2.*open)*(1.-smoothstep(-1.,12.,inland))*(1.-smoothstep(1.,12.,-shelf_y));
	foam=clamp(foam+whitecap,0.,.97);
#ifdef BREAKER
	// Water drawn up the hollow carries foam along in lines. Once over the top it
	// tears into a white curtain.
	vec4 drawn=texture(spectrum,vec2(strand.x*.21,strand.y*.045-seconds*.11)),line=texture(spectrum,vec2(strand.x*.83+.1*drawn.r,strand.y*.10-seconds*.23));
	float veins=.55*drawn.a+.45*line.a+.35*(line.b-.5);
	float curtain=torn.x>0.?1.15*torn.x+.35*smoothstep(0.,.8,strand.z):0.;
	foam=max(foam,mix(.55*fold.w*smoothstep(.62,.80,veins),smoothstep(1.05,1.45,curtain+veins+.4*smoothstep(.9,1.,strand.z)*fold.y),step(.001,torn.x)));
#endif
	float washout=smoothstep(.24,.96,.63*lace+.27*broad.b+.44*cells+.32*fine.a);
	foam=mix(foam,.94,min(1.,churn)*(.21+.74*washout)*(1.-close));
	// Seen through a steep face the bed is much farther away than the water is deep.
	float path=min(thickness,min(depth/max(.05,min(max(.33,incidence),-dot(refract(-VIEW,NORMAL,.7502),up))),12.));
#ifndef STANDING_WATER
	path=mix(path,min(thickness,12.),uphill);
#endif
#ifdef BREAKER
	path=mix(path,12.,strand.z);
#endif
	float silt=smoothstep(.19,.84,marsh);
	vec3 light_water=vec3(.021,.137,.131);
	vec3 deep_water=vec3(.004,.031,.054);
	vec3 sea_color=mix(light_water,deep_water,smoothstep(.47,7.,column));
	sea_color+=vec3(.003,.035,.027)*(max(0.,wave.level)+5.*max(0.,heave))*sea;
	sea_color+=vec3(.004,.119,.115)*bar;
	vec3 bog_color=mix(vec3(.145,.078,.033),vec3(.037,.042,.018),smoothstep(.03,.51,depth));
	// The wall of a wave is drawn out in streaks of thicker and thinner water.
	float steep=smoothstep(.08,.5,1.-n.y)*sea;
	float streaks=.5*(broad.b-.5)+.45*(swell.b-.5)+.6*(fine.b-.5);
#ifdef BREAKER
	streaks=mix(streaks,1.5*(drawn.b-.5)+.9*(line.b-.5)+.9*(broad.b-.5)+.7*(swell.b-.5),strand.z);
	steep=max(steep,strand.z);
#endif
	streaks=clamp(1.+steep*streaks,.35,1.7);
	sea_color*=streaks;
	vec3 tint=mix(sea_color,bog_color,silt);
	vec3 plume=mix(vec3(.195,.118,.056),vec3(.092,.053,.021),silt);
	tint=mix(tint,plume,suspension*(.64+.31*broad.b));
	vec3 shade=1.-clouded*vec3(.63,.54,.38);
	vec3 white=mix(vec3(.77,.826,.811),vec3(.70,.80,.83),min(1.,2.*breaker))*(.89+.11*fine.b)*mix(vec3(1.),vec3(.80,.70,.56),silt);
	white*=heaped((churn+breaker)*close,net)*mix(vec3(1.),mix(vec3(.46,.57,.63),vec3(1.04),smoothstep(-.7,.45,lump)),min(1.,tumbled));
	// Crisp facets glint near the shore. Farther out the unresolved waves
	// spread the same sunlight over a broad, rough lane.
	// Any smoother, and the glint of the sun on a wave top is more than a picture can hold.
	ROUGHNESS=mix(mix(.085,.27,smoothstep(18.,420.,span)),.72,foam);
	SPECULAR=mix(.36,.17,foam);
	// Light comes through the wall of a wave, and most of it through the top.
	float thin=.6*clamp(.4*wave.level,0.,1.)*steep*streaks;
	float alpha=smoothstep(.0,mix(.034,.115,sea),mix(depth,max(0.,ragged),sea));
	// Sea haze: let the sky through before the mesh ends at the horizon.
	alpha*=1.-smoothstep(700.,8600.,span);
#ifdef BREAKER
	alpha=mix(alpha,1.,clamp(strand.z,0.,1.))*clamp(fold.x,0.,1.)*smoothstep(1.,.93,torn.x+mix(.35,1.3,end)*(veins-.5)+.2*end);
	// The hollow mirrors its own dark roof, not the sky.
	AO=1.-.4*clamp(fold.w,0.,1.);
	AO_LIGHT_AFFECT=.6;
	SPECULAR*=1.-.9*clamp(fold.w,0.,1.);
	thin=max(thin,fold.z*streaks);
#endif
#ifndef STANDING_WATER
	// Broken water is white on its far side as well.
	BACKLIGHT=vec3(.05,.34,.27)*(1.-foam)*thin+vec3(.27,.30,.31)*foam*min(1.,1.5*breaker);
#endif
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
			float strength=.81*sea*(1.-silt)*(1.-clouded)*(1.-suspension)
				*smoothstep(.045,.65,depth)*(1.-smoothstep(1.8,3.,depth))
				*(1.-smoothstep(26.,53.,span))*smoothstep(.11,.58,key_ray.y);
			through*=1.+strength*power;
			// The net floats, so its shadow falls beside it.
			if(raft*close>.05 && key_ray.y>.1){
				vec2 over=(floor_p.xz+depth*key_ray.xz/key_ray.y)/24.;
				float shade_net=.95*textureLod(spectrum,over-vec2(-9.,51.)*phase+bend,lod).a
					+.75*textureLod(spectrum,turn*over*2.93-vec2(31.,91.)*phase,lod+1.).a+.30*(cells-.5);
				through*=1.-.55*close*(1.-clouded)*smoothstep(0.,.48,raft*1.16-(1.-shade_net));
			}
		}
	}
	ALBEDO=mix(tint*(1.-transmission)*(1.-fresnel),white,foam)*shade;
	EMISSION=through*transmission*(1.-foam)*(1.-fresnel);
	// Replace just the incoming sky light. With this path the Fresnel
	// term and the direct sun still come from the same wet surface.
	vec3 reflected=reflect(-VIEW,NORMAL);
	float weight=(1.-smoothstep(41.,142.,span))*smoothstep(.016,.145,fresnel)*(1.-foam);
#ifdef STANDING_WATER
	weight*=1.-ruffled;
#endif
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
		int steps=9;
#ifdef BREAKER
		// The wall of a wave mirrors the sky and what lies far behind it.
		if(strand.z>.1)steps=0;
#endif
		for(int i=0;i<steps;i++){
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
#ifdef STANDING_WATER
	// The bank lies in the same light as the water, so it goes where that light falls.
	// A ripple that dips the ray to the horizon glints as well, for the picture on the screen ends there.
	vec3 ray=mat3(INV_VIEW_MATRIX)*reflected;
	float still=(mat3(INV_VIEW_MATRIX)*VIEW).y,room=max(0.,1.-ruffled-RADIANCE.a)*smoothstep(-.10,-.03,ray.y-still);
	vec4 bank=room*fresnel>.01?bank_at(sea_point,ray,still):vec4(0.);
	bank.a*=room;
	ALBEDO+=bank.rgb*(bank.a*fresnel*(1.-foam))*shade;
	RADIANCE=vec4(RADIANCE.rgb*RADIANCE.a/max(.001,RADIANCE.a+bank.a),RADIANCE.a+bank.a);
#endif
	ALPHA=alpha;
#else
	ALBEDO=mix(tint,white,foam)*shade;
#ifdef STANDING_WATER
	vec4 bank=fresnel>.01?bank_at(sea_point,mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL),(mat3(INV_VIEW_MATRIX)*VIEW).y):vec4(0.);
	bank.a*=1.-ruffled;
	ALBEDO=mix(ALBEDO,bank.rgb*shade,bank.a*fresnel*(1.-foam));
	RADIANCE=vec4(0.,0.,0.,bank.a);
#endif
	ALPHA=alpha*clamp(.09+.91*(1.-exp(-path*(mix(.86,5.,silt)+suspension*4.)))+.76*fresnel+foam,0.,1.);
#endif
}
